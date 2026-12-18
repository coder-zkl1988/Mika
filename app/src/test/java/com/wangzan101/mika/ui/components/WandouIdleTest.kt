package com.wangzan101.mika.ui.components

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class WandouIdleTest {
    @Test fun theDesktopIdleSequenceLooksBlinksHopsAndNaps() {
        fun at(phase: Float) = WandouIdle.pose(phase, 0f)
        assertEquals(at(0f), at(100f))
        assertEquals(1f, at(0f).eyeHeight, .001f)
        assertEquals(.1f, at(4.25f).eyeHeight, .001f)
        assertTrue(at(10f).x < 0 && at(10f).eyeX < 0 && at(10f).rotation < 0)
        assertTrue(at(42f).x > 0 && at(42f).eyeX > 0 && at(42f).rotation > 0)
        assertEquals(-10f, at(22.2f).y, .001f)
        assertTrue(at(22.9f).scaleY < 1f)
        assertTrue(at(59f).eyeY < 0)
        assertEquals(.2f, at(80f).eyeHeight, .001f)
        assertTrue(at(87f).scaleY > 1f && at(87f).eyeHeight == 1f)
        assertEquals(-2f, WandouIdle.pose(0f, 50f).y, .001f)
    }

    @Test fun allIdleFramesStayInsideTheLogoAndClearOfTheLetter() {
        for (millis in 0..WandouIdle.CYCLE step 10) {
            val frame = WandouIdle.pose(100f * millis / WandouIdle.CYCLE,
                100f * (millis % WandouIdle.BREATH) / WandouIdle.BREATH)
            val x = 491f + frame.x * 3.2f
            val bottom = 240f + frame.y * 3.2f
            assertTrue(x - 96f * frame.scaleX > 355f)
            assertTrue(x + 96f * frame.scaleX < 674f)
            assertTrue(bottom - 192f * frame.scaleY >= 0f)
            assertTrue(bottom < 277f)
            assertTrue(frame.eyeHeight in .09f..1.01f)
        }
    }
}
