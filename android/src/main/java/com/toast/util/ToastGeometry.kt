package com.toast.util

/**
 * Pure pill geometry (all values in px). No Android types, so it can be
 * unit-tested on the JVM.
 */
object ToastGeometry {
    /** Widest the expanded pill gets on tablets and unfolded foldables. */
    const val MAX_PILL_WIDTH_DP = 460f

    /**
     * Width of the centred pill: the screen minus the corner margin, kept
     * clear of side insets (landscape cutouts, navigation bars) on both sides
     * so it stays centred, and capped at [maxWidthPx].
     */
    fun pillWidth(
        screenWidthPx: Int,
        marginPx: Int,
        insetLeftPx: Int,
        insetRightPx: Int,
        maxWidthPx: Int,
    ): Int {
        val sideClearance = maxOf(marginPx, insetLeftPx + marginPx, insetRightPx + marginPx)
        return (screenWidthPx - sideClearance * 2).coerceAtMost(maxWidthPx).coerceAtLeast(1)
    }

    /**
     * Top padding of the pill's content. The content only has to clear the
     * camera when the cutout actually sits above the pill; a corner camera
     * beside a narrower pill must not push the text to its bottom.
     */
    fun contentTopPadding(
        screenWidthPx: Int,
        pillWidthPx: Int,
        pillTopPx: Int,
        cutoutLeftPx: Int?,
        cutoutRightPx: Int?,
        cutoutBottomPx: Int?,
        gapPx: Int,
        minPaddingPx: Int,
    ): Int {
        if (cutoutLeftPx == null || cutoutRightPx == null || cutoutBottomPx == null) return minPaddingPx
        val pillLeft = (screenWidthPx - pillWidthPx) / 2
        val pillRight = pillLeft + pillWidthPx
        val overlaps = cutoutRightPx > pillLeft && cutoutLeftPx < pillRight
        if (!overlaps) return minPaddingPx
        return (cutoutBottomPx - pillTopPx + gapPx).coerceAtLeast(minPaddingPx)
    }
}
