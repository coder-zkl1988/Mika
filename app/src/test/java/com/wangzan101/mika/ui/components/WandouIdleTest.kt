package com.wangzan101.mika.ui.components

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class WandouIdleTest {
    @Test fun greenDotDriftsHopsAndReturnsToRest() {
        fun at(phase: Float) = WandouIdle.pose(phase, 0f)
        assertEquals(at(0f), at(100f))
        assertTrue(at(10f).x < 0)
        assertTrue(at(42f).x > 0)
        assertEquals(-10f, at(22.2f).y, .001f)
        assertTrue(at(22.9f).scaleY < 1f)
        assertTrue(at(80f).scaleY < 1f)
        assertTrue(at(87f).scaleY > 1f)
        assertEquals(-2f, WandouIdle.pose(0f, 50f).y, .001f)
    }

    @Test fun allIdleFramesStayBetweenTheTailAndTheMiddleDot() {
        for (millis in 0..WandouIdle.CYCLE step 10) {
            val frame = WandouIdle.pose(100f * millis / WandouIdle.CYCLE,
                100f * (millis % WandouIdle.BREATH) / WandouIdle.BREATH)
            val unit = WandouIdle.PEA_RADIUS / 30f
            val x = WandouIdle.PEA_X + frame.x * unit
            val bottom = WandouIdle.PEA_Y + WandouIdle.PEA_RADIUS + frame.y * unit
            assertTrue(x - WandouIdle.PEA_RADIUS * frame.scaleX > 210f)
            assertTrue(x + WandouIdle.PEA_RADIUS * frame.scaleX < 325f)
            assertTrue(bottom - 2f * WandouIdle.PEA_RADIUS * frame.scaleY > 246f)
            assertTrue(bottom < 355f)
        }
    }
}
