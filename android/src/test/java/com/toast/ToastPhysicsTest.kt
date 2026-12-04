package com.toast

import com.toast.gesture.ToastPhysics
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class ToastPhysicsTest {
    @Test
    fun rubberBandResistsAndIsBounded() {
        assertEquals(0f, ToastPhysics.rubberBand(0f, 24f), 0f)
        assertEquals(0f, ToastPhysics.rubberBand(-10f, 24f), 0f)
        val small = ToastPhysics.rubberBand(10f, 24f)
        assertTrue(small > 0f && small < 10f)
        assertTrue(ToastPhysics.rubberBand(10_000f, 24f) <= 24f)
    }

    @Test
    fun longUpwardDragDismisses() {
        assertTrue(ToastPhysics.shouldDismiss(dyDp = -20f, velocityYDpPerS = 0f))
    }

    @Test
    fun shortFastFlickDismisses() {
        assertTrue(ToastPhysics.shouldDismiss(dyDp = -8f, velocityYDpPerS = -1200f))
    }

    @Test
    fun slowShortDragOrDownwardFlingDoesNotDismiss() {
        assertFalse(ToastPhysics.shouldDismiss(dyDp = -8f, velocityYDpPerS = -100f))
        assertFalse(ToastPhysics.shouldDismiss(dyDp = -2f, velocityYDpPerS = -3000f))
        assertFalse(ToastPhysics.shouldDismiss(dyDp = 40f, velocityYDpPerS = -3000f))
    }

    @Test
    fun tapSlop() {
        assertTrue(ToastPhysics.isTap(3f, -4f))
        assertFalse(ToastPhysics.isTap(0f, 20f))
    }

    @Test
    fun hapticKindFollowsVariantSymbol() {
        assertEquals(ToastFeedback.SUCCESS, ToastFeedback.from("checkmark.circle.fill"))
        assertEquals(ToastFeedback.ERROR, ToastFeedback.from("xmark.circle.fill"))
        assertEquals(ToastFeedback.WARNING, ToastFeedback.from("exclamationmark.triangle.fill"))
        assertNull(ToastFeedback.from("info.circle.fill"))
        assertNull(ToastFeedback.from("arrow.triangle.2.circlepath"))
    }
}
