package com.toast

import com.toast.gesture.ToastPhysics
import com.toast.ui.IconMapper
import com.toast.util.ToastGeometry
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class ToastLayoutTest {
    @Test
    fun pillFillsPhoneWidthMinusMargins() {
        assertEquals(1040, ToastGeometry.pillWidth(1080, 20, 0, 0, 1380))
    }

    @Test
    fun pillWidthIsCappedOnWideScreens() {
        assertEquals(1380, ToastGeometry.pillWidth(2076, 30, 0, 0, 1380))
    }

    @Test
    fun pillStaysClearOfSideInsetsSymmetrically() {
        // Landscape phone with a 120px cutout on the left.
        assertEquals(2400 - (120 + 30) * 2, ToastGeometry.pillWidth(2400, 30, 120, 0, 5000))
    }

    @Test
    fun contentClearsACameraAboveThePill() {
        val pad = ToastGeometry.contentTopPadding(1080, 1040, 20, 500, 580, 110, 18, 42)
        assertEquals(110 - 20 + 18, pad)
    }

    @Test
    fun cornerCameraBesideTheNarrowPillDoesNotPushContentDown() {
        // Unfolded foldable: camera near the top-right, pill capped and centred.
        val pad = ToastGeometry.contentTopPadding(2076, 1380, 30, 1800, 1950, 160, 18, 42)
        assertEquals(42, pad)
    }

    @Test
    fun noCutoutUsesTheMinimumPadding() {
        assertEquals(42, ToastGeometry.contentTopPadding(1080, 1040, 20, null, null, null, 18, 42))
    }

    @Test
    fun longHoldIsNotATap() {
        assertTrue(ToastPhysics.isTap(1f, 1f, 120L))
        assertFalse(ToastPhysics.isTap(1f, 1f, 2000L))
    }

    @Test
    fun iconsMatchWholeSymbolParts() {
        assertEquals(IconMapper.Icon.SEND, IconMapper.resolve("paperplane.circle.fill"))
        assertEquals(IconMapper.Icon.SYNC, IconMapper.resolve("arrow.triangle.2.circlepath"))
        assertEquals(IconMapper.Icon.ARROW_DOWN, IconMapper.resolve("arrow.down.circle"))
        assertEquals(IconMapper.Icon.ARROW_UP, IconMapper.resolve("arrow.up"))
        assertEquals(IconMapper.Icon.CHECK, IconMapper.resolve("checkmark.circle.fill"))
        assertEquals(IconMapper.Icon.WARNING, IconMapper.resolve("exclamationmark.triangle.fill"))
        assertEquals(IconMapper.Icon.MAIL, IconMapper.resolve("envelope.badge.fill"))
        assertEquals(IconMapper.Icon.BELL, IconMapper.resolve("bell.badge.fill"))
        assertEquals(IconMapper.Icon.INFO, IconMapper.resolve("info.circle.fill"))
        // Unknown symbols fall back to the bell.
        assertEquals(IconMapper.Icon.BELL, IconMapper.resolve("sparkles"))
    }
}
