package com.toast.gesture

import kotlin.math.exp

/**
 * Pure drag maths shared by the gesture handler and both animators. No
 * Android types so it can be unit-tested on the JVM.
 */
object ToastPhysics {
    /** Maximum downward travel of the rubber band, in dp. */
    const val RUBBER_BAND_LIMIT_DP = 24f

    /** Upward drag (dp) past which a release dismisses. */
    const val DISMISS_DISTANCE_DP = 15f

    /** Minimum upward travel (dp) before a fast flick can dismiss. */
    const val FLICK_MIN_DISTANCE_DP = 4f

    /** Upward release velocity (dp/s) that dismisses even a short flick. */
    const val FLICK_VELOCITY_DP_PER_S = 400f

    /** Finger travel (dp) under which a release is a tap. */
    const val TAP_SLOP_DP = 8f

    /**
     * Resistance when dragging away from the dismiss direction: the pill
     * follows with diminishing returns and never travels more than [limitPx].
     */
    fun rubberBand(distancePx: Float, limitPx: Float): Float {
        if (distancePx <= 0f || limitPx <= 0f) return 0f
        return limitPx * (1f - exp(-distancePx / (limitPx * 2.5f)))
    }

    /**
     * Release decision: far enough up, or flicked up fast enough.
     * [dyDp] is finger travel since ACTION_DOWN (negative = up) and
     * [velocityYDpPerS] the release velocity (negative = up).
     */
    fun shouldDismiss(dyDp: Float, velocityYDpPerS: Float): Boolean {
        if (dyDp < -DISMISS_DISTANCE_DP) return true
        return dyDp < -FLICK_MIN_DISTANCE_DP && velocityYDpPerS < -FLICK_VELOCITY_DP_PER_S
    }

    /** Longest press (ms) still treated as a tap; a hold to read is not a tap. */
    const val MAX_TAP_DURATION_MS = 500L

    fun isTap(dxDp: Float, dyDp: Float, durationMs: Long = 0L): Boolean =
        kotlin.math.abs(dxDp) < TAP_SLOP_DP &&
            kotlin.math.abs(dyDp) < TAP_SLOP_DP &&
            durationMs <= MAX_TAP_DURATION_MS
}
