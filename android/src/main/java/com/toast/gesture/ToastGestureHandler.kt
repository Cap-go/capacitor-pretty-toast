package com.toast.gesture

import android.view.MotionEvent
import android.view.VelocityTracker
import android.widget.LinearLayout
import com.toast.anim.ToastAnimator
import com.toast.util.Density

/**
 * Installs an OnTouchListener on the pill that routes drag updates to
 * the active [ToastAnimator] and decides between dismiss / tap / snap-back
 * on release (see [ToastPhysics] for the thresholds):
 * - Upward drag past 15dp, or a fast upward flick → dismiss.
 * - Finger movement under 8dp in both axes, released within 500 ms → tap
 *   (`performClick`, which also makes the pill activatable from TalkBack).
 *   A longer hold is the user reading the toast, not a tap.
 * - Anything else → snap-back.
 *
 * [onTouchStart] / [onTouchEnd] bracket the gesture so the overlay can
 * pause its auto-dismiss timer while the user is holding the toast.
 */
class ToastGestureHandler(
    private val animator: ToastAnimator,
    private val density: Density,
    private val enableSwipeDismiss: Boolean,
    private val onDismissRequested: () -> Unit,
    private val onTouchStart: () -> Unit = {},
    private val onTouchEnd: () -> Unit = {},
) {
    private var touchStartX = 0f
    private var touchStartY = 0f
    private var pillTranslationYOnDown = 0f
    private var velocityTracker: VelocityTracker? = null

    fun install(pill: LinearLayout) {
        pill.setOnTouchListener { view, event ->
            when (event.actionMasked) {
                MotionEvent.ACTION_DOWN -> {
                    touchStartX = event.rawX
                    touchStartY = event.rawY
                    pillTranslationYOnDown = pill.translationY
                    velocityTracker?.recycle()
                    velocityTracker = VelocityTracker.obtain().also { addScreenSample(it, event) }
                    onTouchStart()
                    true
                }
                MotionEvent.ACTION_MOVE -> {
                    velocityTracker?.let { addScreenSample(it, event) }
                    if (enableSwipeDismiss) {
                        val dy = event.rawY - touchStartY
                        animator.applyDrag(dy, pillTranslationYOnDown)
                    }
                    true
                }
                MotionEvent.ACTION_UP -> {
                    val tracker = velocityTracker
                    tracker?.let { addScreenSample(it, event) }
                    tracker?.computeCurrentVelocity(1000)
                    val velocityY = tracker?.yVelocity ?: 0f
                    recycleTracker()
                    onTouchEnd()

                    val dyDp = (event.rawY - touchStartY) / density.scale
                    val dxDp = (event.rawX - touchStartX) / density.scale
                    val velocityYDp = velocityY / density.scale
                    val pressDurationMs = event.eventTime - event.downTime

                    if (enableSwipeDismiss && ToastPhysics.shouldDismiss(dyDp, velocityYDp)) {
                        onDismissRequested()
                    } else if (ToastPhysics.isTap(dxDp, dyDp, pressDurationMs)) {
                        view.performClick()
                        animator.snapBack()
                    } else {
                        animator.snapBack()
                    }
                    true
                }
                MotionEvent.ACTION_CANCEL -> {
                    recycleTracker()
                    onTouchEnd()
                    animator.snapBack()
                    true
                }
                else -> false
            }
        }
    }

    /**
     * Feeds the tracker screen coordinates. The event's own x/y are relative to
     * the pill, which moves with the finger while dragging, so view-local
     * samples would cancel most of the motion and a quick flick would read as
     * near-zero velocity.
     */
    private fun addScreenSample(tracker: VelocityTracker, event: MotionEvent) {
        val screenEvent = MotionEvent.obtain(event)
        screenEvent.offsetLocation(event.rawX - event.x, event.rawY - event.y)
        tracker.addMovement(screenEvent)
        screenEvent.recycle()
    }

    private fun recycleTracker() {
        velocityTracker?.recycle()
        velocityTracker = null
    }
}
