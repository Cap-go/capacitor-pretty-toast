package com.toast

import android.app.Activity
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Rect
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.util.Base64
import android.util.LruCache
import android.view.HapticFeedbackConstants
import android.view.MotionEvent
import android.view.TouchDelegate
import android.view.View
import android.view.ViewGroup
import java.lang.ref.WeakReference
import java.net.URL
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import com.toast.anim.CutoutMorphAnimator
import com.toast.anim.SlideAnimator
import com.toast.anim.ToastAnimator
import com.toast.backdrop.BackdropSampler
import com.toast.backdrop.OutlineController
import com.toast.cutout.CutoutDetector
import com.toast.gesture.ToastGestureHandler
import com.toast.ui.IconMapper
import com.toast.ui.ToastViewFactory
import com.toast.util.Density
import com.toast.util.StatusBarController
import com.toast.util.ToastGeometry
import com.toast.util.ToastConstants.DISMISS_CALLBACK_BUFFER_MS

/**
 * Thin orchestrator over the toast subsystems:
 *   - [CutoutDetector] reads device geometry into a snapshot
 *   - [ToastViewFactory] builds the view hierarchy from that snapshot
 *   - A [ToastAnimator] (cutout-morph or slide) drives show/dismiss/drag
 *   - [ToastGestureHandler] wires touches into the animator
 *
 * Owns only lifecycle/state: show flags, auto-dismiss timer, and the
 * useDynamicIsland-changed recreate rule.
 */
class ToastOverlay(activity: Activity) {

    // Hold the hosting Activity weakly so that if it's destroyed (rotation,
    // finish, process trim) while the overlay still has state lying around,
    // we don't keep it alive — we just bail out of any operation that needs it.
    private val activityRef = WeakReference(activity)
    private val activity: Activity?
        get() = activityRef.get()

    private var views: ToastViewFactory.Built? = null
    // Re-measures the toast when the window changes size (fold, unfold,
    // rotation, multi-window). The activity handles those config changes
    // itself, so the overlay is not rebuilt and would keep stale geometry.
    private var layoutListener: View.OnLayoutChangeListener? = null
    // Bumped by destroy() so a geometry refresh posted before it is dropped instead of touching a later toast.
    private var geometryGeneration = 0
    // True between ACTION_DOWN and ACTION_UP/CANCEL on the action button, even when a drag past the
    // touch slop has cleared isPressed while the TouchDelegate still forwards the stream.
    private var actionTouchActive = false
    /** Keeps the action button's expanded touch target in step with its layout. */
    private var actionHitAreaListener: View.OnLayoutChangeListener? = null
    private var animator: ToastAnimator? = null
    private var cutoutAnimator: CutoutMorphAnimator? = null
    private var isCutoutMorph = false
    private var backdropSampler: BackdropSampler? = null
    private var outline: OutlineController? = null

    private val handler = Handler(Looper.getMainLooper())
    private var dismissRunnable: Runnable? = null
    // Auto-dismiss countdown. Paused while the pill is held and while the
    // activity is paused, then resumed with whatever time was left.
    private var autoDismissRemainingMs: Long? = null
    private var autoDismissDeadlineMs: Long = 0L
    private val autoDismissPauseReasons = mutableSetOf<String>()
    // Last announcement / haptic, so update() only repeats them on a real change
    // (e.g. a loading toast resolving to success).
    private var lastAnnouncement = ""
    private var lastFeedback: ToastFeedback? = null
    // Pending status-bar restore. Scheduled after the collapse animation so
    // the bar doesn't flicker between queued toasts. Cancelled by the next
    // show() if one arrives before it fires.
    private var statusBarRestoreRunnable: Runnable? = null
    private var isShowing = false
    private var isDismissing = false
    private var useDynamicIslandProp = true

    /** Invoked after the collapse; `true` when the toast timed out. */
    var onDismiss: ((Boolean) -> Unit)? = null
    var onPress: (() -> Unit)? = null
    var onActionPress: (() -> Unit)? = null

    // A `var`, not a `val`: show() calls destroy() on this same instance (not
    // a fresh one) whenever useDynamicIsland changes, which shuts this down.
    // loadIcon() rebuilds it on demand so a later custom-icon toast on the
    // same overlay doesn't hit a RejectedExecutionException on a dead pool.
    private var imageLoader: ExecutorService = newImageLoader()

    private fun newImageLoader(): ExecutorService = Executors.newSingleThreadExecutor { r ->
        Thread(r, "ToastIconLoader").apply { isDaemon = true }
    }
    // Bitmaps keyed by URI so a repeat show of the same custom icon paints
    // synchronously — no flash of the default drawable, no re-fetch.
    private val iconCache = LruCache<String, Bitmap>(8)
    // Tracks the most recently requested URI. Async loads that come back
    // after a newer request fires are dropped (late response, stale data).
    private var currentImageUri: String = ""

    fun show(
        icon: String,
        iconUri: String,
        title: String,
        message: String,
        duration: Int,
        autoDismiss: Boolean,
        enableSwipeDismiss: Boolean,
        useDynamicIsland: Boolean,
        accentColor: Int?,
        strokeColor: Int?,
        disableBackdropSampling: Boolean,
        actionLabel: String,
        accessibilityAnnouncement: String,
        haptics: Boolean = true,
    ) {
        if (useDynamicIsland != this.useDynamicIslandProp) {
            this.useDynamicIslandProp = useDynamicIsland
            destroy()
        }
        this.useDynamicIslandProp = useDynamicIsland

        if (isDismissing) {
            handler.postDelayed({
                show(icon, iconUri, title, message, duration, autoDismiss, enableSwipeDismiss, useDynamicIsland, accentColor, strokeColor, disableBackdropSampling, actionLabel, accessibilityAnnouncement, haptics)
            }, 50)
            return
        }

        cancelAutoDismiss()
        isDismissing = false

        val built = ensureOverlay() ?: return
        val currentAnimator = animator ?: return

        val tint = updateContent(built, icon, iconUri, title, message, accentColor)
        bindAction(built, actionLabel, tint)
        outline?.setOverride(strokeColor)
        installGestures(built, currentAnimator, enableSwipeDismiss)

        if (!isShowing) {
            isShowing = true
            // A press on the previous toast whose release never arrived must not
            // keep this new toast's countdown paused.
            clearGesturePauses()
            built.container.visibility = View.VISIBLE

            built.pill.animate().cancel()
            built.content.animate().cancel()
            built.pill.translationY = 0f
            built.pill.scaleX = 1f
            built.pill.scaleY = 1f
            built.pill.alpha = 1f
            built.content.alpha = 1f

            currentAnimator.show()
            if (!disableBackdropSampling) {
                startBackdropSampling()
            } else {
                stopBackdropSampling()
            }

            lastAnnouncement = ""
            lastFeedback = null
            announceIfChanged(built, accessibilityAnnouncement)
            playFeedbackIfChanged(built, icon, haptics)
        }

        armAutoDismiss(autoDismiss, duration)
    }

    /**
     * Mutates the currently presented toast in place. Updates content on the
     * live view hierarchy and restarts the auto-dismiss timer — does NOT
     * re-run the expand animation.
     */
    fun update(
        icon: String,
        iconUri: String,
        title: String,
        message: String,
        duration: Int,
        autoDismiss: Boolean,
        accentColor: Int?,
        strokeColor: Int?,
        disableBackdropSampling: Boolean,
        actionLabel: String,
        accessibilityAnnouncement: String = "",
        haptics: Boolean = true,
    ) {
        val built = views ?: return
        if (!isShowing || isDismissing) return

        val tint = updateContent(built, icon, iconUri, title, message, accentColor)
        bindAction(built, actionLabel, tint)
        outline?.setOverride(strokeColor)

        if (disableBackdropSampling) {
            stopBackdropSampling()
        } else if (backdropSampler == null) {
            startBackdropSampling()
        }

        armAutoDismiss(autoDismiss, duration)

        // Loading → "Saved": TalkBack users and the hand should both notice.
        announceIfChanged(built, accessibilityAnnouncement)
        playFeedbackIfChanged(built, icon, haptics)
    }

    fun dismiss() = dismiss(automatic = false)

    /** Pauses the auto-dismiss countdown (e.g. `"background"` while the activity is paused). */
    fun pauseAutoDismiss(reason: String) {
        autoDismissPauseReasons.add(reason)
        val runnable = dismissRunnable ?: return
        handler.removeCallbacks(runnable)
        dismissRunnable = null
        autoDismissRemainingMs = (autoDismissDeadlineMs - SystemClock.uptimeMillis()).coerceAtLeast(0L)
    }

    fun resumeAutoDismiss(reason: String) {
        autoDismissPauseReasons.remove(reason)
        if (autoDismissPauseReasons.isNotEmpty() || dismissRunnable != null) return
        val remaining = autoDismissRemainingMs ?: return
        if (!isShowing || isDismissing) return
        // Leave a beat after letting go instead of vanishing under the finger.
        scheduleAutoDismiss(remaining.coerceAtLeast(MIN_RESUMED_DISMISS_MS))
    }

    private fun armAutoDismiss(autoDismiss: Boolean, duration: Int) {
        cancelAutoDismiss()
        if (!autoDismiss || duration <= 0) return
        autoDismissRemainingMs = duration.toLong()
        if (autoDismissPauseReasons.isEmpty()) {
            scheduleAutoDismiss(duration.toLong())
        }
    }

    private fun scheduleAutoDismiss(delayMs: Long) {
        dismissRunnable?.let { handler.removeCallbacks(it) }
        autoDismissRemainingMs = delayMs
        autoDismissDeadlineMs = SystemClock.uptimeMillis() + delayMs
        val runnable = Runnable {
            dismissRunnable = null
            dismiss(automatic = true)
        }
        dismissRunnable = runnable
        handler.postDelayed(runnable, delayMs)
    }

    private fun announceIfChanged(built: ToastViewFactory.Built, announcement: String) {
        if (announcement == lastAnnouncement) return
        // Remember an empty announcement too, so restoring the previous text
        // afterwards counts as a change and is announced again.
        lastAnnouncement = announcement
        if (announcement.isEmpty()) return
        @Suppress("DEPRECATION")
        built.pill.announceForAccessibility(announcement)
    }

    /**
     * Success → CONFIRM, error/warning → REJECT (Android 11+, which is where
     * those semantic constants exist). Honors the user's system haptics
     * setting; info/loading toasts never vibrate.
     */
    private fun playFeedbackIfChanged(built: ToastViewFactory.Built, icon: String, enabled: Boolean) {
        val kind = ToastFeedback.from(icon)
        val previous = lastFeedback
        lastFeedback = kind
        if (!enabled || kind == null || kind == previous) return
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return
        val constant = when (kind) {
            ToastFeedback.SUCCESS -> HapticFeedbackConstants.CONFIRM
            ToastFeedback.WARNING, ToastFeedback.ERROR -> HapticFeedbackConstants.REJECT
        }
        built.pill.performHapticFeedback(constant)
    }

    private fun dismiss(automatic: Boolean) {
        if (!isShowing || isDismissing) return
        isDismissing = true
        cancelAutoDismiss()
        clearGesturePauses()

        // Stop sampling + freeze any in-flight stroke crossfade before we
        // hand off to the animator. Runs on every dismiss path — including
        // the `animator == null` early return below — so we never leave a
        // tick runnable or a ValueAnimator running against a view that's
        // about to go away.
        stopBackdropSampling()
        outline?.cancel()

        val currentAnimator = animator ?: run {
            isShowing = false
            isDismissing = false
            onDismiss?.invoke(automatic)
            return
        }

        currentAnimator.dismiss {
            isShowing = false
            isDismissing = false
            views?.container?.visibility = View.GONE
            if (isCutoutMorph) {
                scheduleStatusBarRestore()
                // Match iOS's 50ms buffer between morph end and onDismiss callback.
                handler.postDelayed({ onDismiss?.invoke(automatic) }, DISMISS_CALLBACK_BUFFER_MS)
            } else {
                onDismiss?.invoke(automatic)
            }
        }
    }

    fun destroy() {
        geometryGeneration++
        cancelAutoDismiss()
        clearGesturePauses()
        cancelStatusBarRestore()
        stopBackdropSampling()
        outline?.cancel()
        outline = null
        handler.removeCallbacksAndMessages(null)
        cutoutAnimator?.cancelPendingCallbacks()

        val decorView = activity?.window?.decorView as? ViewGroup
        layoutListener?.let { decorView?.removeOnLayoutChangeListener(it) }
        layoutListener = null
        actionHitAreaListener?.let { views?.actionButton?.removeOnLayoutChangeListener(it) }
        actionHitAreaListener = null
        views?.container?.let { decorView?.removeView(it) }

        imageLoader.shutdownNow()
        iconCache.evictAll()

        views = null
        animator = null
        cutoutAnimator = null
        isShowing = false
        isDismissing = false
    }

    private fun ensureOverlay(): ToastViewFactory.Built? {
        views?.let { return it }

        val activity = this.activity ?: return null
        val decorView = activity.window?.decorView as? ViewGroup ?: return null
        val density = Density.from(activity.resources)

        val info = CutoutDetector.detect(activity, decorView, useDynamicIsland = useDynamicIslandProp)
        val shouldUseMorph = useDynamicIslandProp
        isCutoutMorph = shouldUseMorph

        val factory = ToastViewFactory(activity, density)
        val built = factory.build(info)
        decorView.addView(built.container)

        animator = if (shouldUseMorph) {
            CutoutMorphAnimator(
                pill = built.pill,
                content = built.content,
                info = info,
                expandedCornerRadius = built.expandedCornerRadius,
                density = density,
                onBeforeShow = {
                    cancelStatusBarRestore()
                    this.activity?.let { StatusBarController.hide(it) }
                },
            ).also { cutoutAnimator = it }
        } else {
            SlideAnimator(built.pill, density)
        }

        outline = OutlineController(
            pillBackground = built.pillBackground,
            strokeWidthPx = built.strokeWidthPx,
        )

        views = built
        watchWindowSize(decorView)
        return built
    }

    private fun watchWindowSize(decorView: ViewGroup) {
        layoutListener?.let { decorView.removeOnLayoutChangeListener(it) }
        var lastRotation = decorView.display?.rotation
        val listener = View.OnLayoutChangeListener { view, left, top, right, bottom, oldLeft, oldTop, oldRight, oldBottom ->
            val resized = right - left != oldRight - oldLeft || bottom - top != oldBottom - oldTop
            // A 180 degree rotation keeps the size but moves a side cutout to the other edge.
            val rotation = view.display?.rotation
            val rotated = rotation != lastRotation
            lastRotation = rotation
            // Post: the new insets and cutout are dispatched with this layout pass.
            if (resized || rotated) {
                val generation = geometryGeneration
                view.post { if (generation == geometryGeneration) refreshGeometry() }
            }
        }
        decorView.addOnLayoutChangeListener(listener)
        layoutListener = listener
    }

    /** Re-reads the cutout and screen size and re-lays the pill out for them. */
    private fun refreshGeometry() {
        val built = views ?: return
        val activity = this.activity ?: return
        val decorView = activity.window?.decorView as? ViewGroup ?: return
        val density = Density.from(activity.resources)
        val info = CutoutDetector.detect(activity, decorView, useDynamicIsland = useDynamicIslandProp)

        val settle = isShowing && !isDismissing
        // An entrance or snap-back corner animation would overwrite the resting
        // corners on its next frame. Dismissal keeps its own so it can finish.
        if (settle) cutoutAnimator?.cancelPendingCallbacks()

        ToastViewFactory(activity, density).applyGeometry(built, info)
        cutoutAnimator?.updateGeometry(info, built.expandedCornerRadius)

        if (settle) {
            // Settle a visible toast at its new resting size.
            built.pill.animate().cancel()
            built.content.animate().cancel()
            built.pill.scaleX = 1f
            built.pill.scaleY = 1f
            built.pill.translationX = 0f
            built.pill.translationY = 0f
            built.pill.alpha = 1f
            built.content.alpha = 1f
            if (built.actionButton.visibility == View.VISIBLE) expandActionHitArea(built)
        }
    }

    // MARK: - Backdrop sampling
    //
    // Mirrors iOS's PassThroughWindow sampler: while the toast is on-screen,
    // average the luminance of the top strip of the app's content view and
    // flip the outline between the toast's accent colour and a faint neutral
    // white. `OutlineController` handles the 300 ms ARGB crossfade between
    // the two stroke colours so the change is a soft transition, not a pop.

    private fun startBackdropSampling() {
        val activity = this.activity ?: return
        val density = Density.from(activity.resources)
        stopBackdropSampling()
        val sampler = BackdropSampler(
            activity = activity,
            density = density,
            onTintChanged = { tint -> outline?.setTint(tint, animated = true) },
        )
        backdropSampler = sampler
        sampler.start()
        // Seed the stroke with the sampler's first reading (which it computed
        // synchronously in start()) so we don't flash the default grey tint.
        outline?.setTint(sampler.tint, animated = false)
    }

    private fun stopBackdropSampling() {
        backdropSampler?.stop()
        backdropSampler = null
    }

    private fun updateContent(
        built: ToastViewFactory.Built,
        icon: String,
        iconUri: String,
        title: String,
        message: String,
        accentOverride: Int?,
    ): Int {
        val (drawableRes, defaultTint) = IconMapper.map(icon)
        val tint = accentOverride ?: defaultTint
        // Accent always flows to the outline stroke, regardless of which
        // icon path we take.
        outline?.setAccent(tint)

        currentImageUri = iconUri
        if (iconUri.isNotEmpty()) {
            val cached = iconCache[iconUri]
            if (cached != null) {
                // Repeat show — apply synchronously so there's no flash of the
                // default drawable while we "re-load" something we already have.
                built.icon.setImageBitmap(cached)
                built.icon.colorFilter = null
            } else {
                // Clear the view so the previous toast's icon (or any default)
                // doesn't hang around while we fetch. The ImageView keeps its
                // frame, so layout doesn't jump.
                built.icon.setImageDrawable(null)
                built.icon.colorFilter = null
                loadIcon(built, iconUri)
            }
        } else {
            built.icon.setImageResource(drawableRes)
            built.icon.setColorFilter(tint)
        }

        built.title.text = title
        if (message.isNotEmpty()) {
            built.message.text = message
            built.message.visibility = View.VISIBLE
        } else {
            built.message.visibility = View.GONE
        }

        return tint
    }

    private fun bindAction(
        built: ToastViewFactory.Built,
        label: String,
        actionColor: Int,
    ) {
        if (label.isEmpty()) {
            built.actionButton.visibility = View.GONE
            built.actionButton.setOnClickListener(null)
            built.content.touchDelegate = null
            return
        }
        built.actionButton.visibility = View.VISIBLE
        built.actionButton.text = label
        built.actionButton.setTextColor(actionColor)
        built.actionButton.setOnClickListener { onActionPress?.invoke() }
        expandActionHitArea(built)
    }

    /**
     * The chip is drawn ~28dp tall to fit the pill; a TouchDelegate on its
     * parent grows the touchable area to the 48dp Material minimum without
     * changing the layout.
     */
    /**
     * Grows the action button's touch target to 48dp with a [TouchDelegate] on
     * its parent. The rectangle is recomputed from the button's bounds after
     * every layout pass that moves or resizes it (first show, label change,
     * fold, unfold, rotation), so it never lags behind a resize.
     */
    private fun expandActionHitArea(built: ToastViewFactory.Built) {
        val button = built.actionButton
        if (actionHitAreaListener == null) {
            val listener = View.OnLayoutChangeListener { _, _, _, _, _, _, _, _, _ ->
                applyActionTouchDelegate(button, built.content)
            }
            button.addOnLayoutChangeListener(listener)
            actionHitAreaListener = listener
        }
        // Already laid out at its final bounds: apply now. Otherwise the
        // listener applies it once the pending layout pass has run.
        if (button.isLaidOut && !button.isLayoutRequested) applyActionTouchDelegate(button, built.content)
    }

    private fun applyActionTouchDelegate(button: View, parent: View) {
        if (button.visibility != View.VISIBLE) {
            parent.touchDelegate = null
            return
        }
        // Replacing the delegate mid-press would drop the press (and leave auto-dismiss paused):
        // wait until the finger lifts, then apply the new rectangle.
        if (actionTouchActive && parent.touchDelegate != null) {
            button.postDelayed({ if (button.isAttachedToWindow) applyActionTouchDelegate(button, parent) }, PRESS_RETRY_MS)
            return
        }
        val minTarget = Density.from(button.resources).dpInt(48f)
        val r = ToastGeometry.expandedHitRect(button.left, button.top, button.right, button.bottom, minTarget)
        parent.touchDelegate = TouchDelegate(Rect(r[0], r[1], r[2], r[3]), button)
    }

    /**
     * Accepts http(s)://, file://, and absolute filesystem paths. Bundled
     * RN asset URIs in prod (resource names) are not supported here — users
     * passing `require('./icon.png')` will get the dev-mode http URL in dev
     * and will need a file URI in prod. Decoded bitmaps are cached in
     * [iconCache] so repeat shows apply synchronously.
     */
    private fun loadIcon(built: ToastViewFactory.Built, uri: String) {
        val targetW = built.icon.layoutParams.width.takeIf { it > 0 } ?: DEFAULT_ICON_TARGET_PX
        val targetH = built.icon.layoutParams.height.takeIf { it > 0 } ?: DEFAULT_ICON_TARGET_PX
        if (imageLoader.isShutdown) {
            imageLoader = newImageLoader()
        }
        imageLoader.execute {
            val bitmap = try {
                when {
                    uri.startsWith("http://") || uri.startsWith("https://") -> {
                        val bytes = URL(uri).openStream().use { it.readBytes() }
                        decodeSampled(bytes, targetW, targetH)
                    }
                    uri.startsWith("data:") -> decodeSampled(decodeDataUri(uri), targetW, targetH)
                    uri.startsWith("file://") -> decodeSampled(uri.removePrefix("file://"), targetW, targetH)
                    uri.startsWith("/") -> decodeSampled(uri, targetW, targetH)
                    else -> null
                }
            } catch (_: Throwable) {
                null
            } ?: return@execute

            iconCache.put(uri, bitmap)
            handler.post {
                // Only apply if this URI is still the one we want to render.
                // A later show() with a different URI cancels this load.
                if (currentImageUri == uri) {
                    built.icon.setImageBitmap(bitmap)
                    built.icon.colorFilter = null
                }
            }
        }
    }

    private fun decodeSampled(bytes: ByteArray, targetW: Int, targetH: Int): Bitmap? {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
        val opts = BitmapFactory.Options().apply {
            inSampleSize = calcInSampleSize(bounds.outWidth, bounds.outHeight, targetW, targetH)
        }
        return BitmapFactory.decodeByteArray(bytes, 0, bytes.size, opts)
    }

    private fun decodeDataUri(uri: String): ByteArray {
        val commaIndex = uri.indexOf(',')
        if (commaIndex == -1) return ByteArray(0)

        val metadata = uri.substring(0, commaIndex)
        val payload = uri.substring(commaIndex + 1)

        return if (metadata.contains(";base64")) {
            Base64.decode(payload, Base64.DEFAULT)
        } else {
            val decodedPayload = java.net.URLDecoder.decode(payload, Charsets.UTF_8)
            decodedPayload.toByteArray()
        }
    }

    private fun decodeSampled(path: String, targetW: Int, targetH: Int): Bitmap? {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(path, bounds)
        val opts = BitmapFactory.Options().apply {
            inSampleSize = calcInSampleSize(bounds.outWidth, bounds.outHeight, targetW, targetH)
        }
        return BitmapFactory.decodeFile(path, opts)
    }

    private fun calcInSampleSize(srcW: Int, srcH: Int, dstW: Int, dstH: Int): Int {
        if (srcW <= 0 || srcH <= 0 || dstW <= 0 || dstH <= 0) return 1
        var sample = 1
        while (srcW / (sample * 2) >= dstW && srcH / (sample * 2) >= dstH) {
            sample *= 2
        }
        return sample
    }

    private fun installGestures(
        built: ToastViewFactory.Built,
        animator: ToastAnimator,
        enableSwipeDismiss: Boolean,
    ) {
        val resources = activity?.resources ?: return
        val density = Density.from(resources)
        ToastGestureHandler(
            animator = animator,
            density = density,
            enableSwipeDismiss = enableSwipeDismiss,
            onDismissRequested = { dismiss() },
            onTouchStart = { pauseAutoDismiss(TOUCH_PAUSE_REASON) },
            onTouchEnd = { resumeAutoDismiss(TOUCH_PAUSE_REASON) },
        ).install(built.pill)
        // The action chip consumes its own touches, so the pill never sees them:
        // hold the countdown while it is pressed too. Returning false keeps the
        // chip's own click and ripple handling.
        built.actionButton.setOnTouchListener { _, event ->
            when (event.actionMasked) {
                MotionEvent.ACTION_DOWN -> {
                    actionTouchActive = true
                    pauseAutoDismiss(ACTION_PAUSE_REASON)
                }
                MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                    actionTouchActive = false
                    resumeAutoDismiss(ACTION_PAUSE_REASON)
                }
            }
            false
        }
        // A real click listener (fired by the gesture handler's tap and by
        // TalkBack's double-tap) so the pill is announced as actionable.
        built.pill.setOnClickListener { onPress?.invoke() }
    }

    /** Drops per-toast touch/action pauses; the activity-level background pause stays. */
    private fun clearGesturePauses() {
        autoDismissPauseReasons.remove(TOUCH_PAUSE_REASON)
        autoDismissPauseReasons.remove(ACTION_PAUSE_REASON)
        actionTouchActive = false
    }

    private fun cancelAutoDismiss() {
        dismissRunnable?.let { handler.removeCallbacks(it) }
        dismissRunnable = null
        autoDismissRemainingMs = null
    }

    // The animator completion already fires after the collapse animation ends;
    // the extra delay here is a grace window so a queued toast's show() can
    // cancel the restore before the status bar visibly flashes.
    private fun scheduleStatusBarRestore() {
        cancelStatusBarRestore()
        val runnable = Runnable {
            activity?.let { StatusBarController.show(it) }
        }
        statusBarRestoreRunnable = runnable
        handler.postDelayed(runnable, STATUS_BAR_RESTORE_GRACE_MS)
    }

    private fun cancelStatusBarRestore() {
        statusBarRestoreRunnable?.let { handler.removeCallbacks(it) }
        statusBarRestoreRunnable = null
    }

    companion object {
        private const val STATUS_BAR_RESTORE_GRACE_MS = 250L
        private const val TOUCH_PAUSE_REASON = "touch"
        private const val ACTION_PAUSE_REASON = "action"
        private const val MIN_RESUMED_DISMISS_MS = 1000L
        // Fallback decode target if the ImageView layout params are WRAP/MATCH.
        private const val DEFAULT_ICON_TARGET_PX = 128
        private const val PRESS_RETRY_MS = 100L
    }
}

/** Which notification haptic a toast plays, derived from its symbol like [IconMapper]. */
internal enum class ToastFeedback {
    SUCCESS,
    WARNING,
    ERROR,
    ;

    companion object {
        fun from(symbol: String): ToastFeedback? = when {
            symbol.contains("checkmark") -> SUCCESS
            symbol.contains("xmark") -> ERROR
            symbol.contains("exclamation") -> WARNING
            else -> null
        }
    }
}
