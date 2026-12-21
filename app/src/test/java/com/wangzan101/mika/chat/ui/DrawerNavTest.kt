package com.wangzan101.mika.chat.ui

import androidx.compose.ui.unit.dp
import org.junit.Assert.assertEquals
import org.junit.Test

class DrawerNavTest {
    private val keys = listOf("saved", "plans", "files", "browser", "mini", "calls", "teach")

    @Test
    fun compactWidthLeavesDismissalSpaceAndCapsLargeWindows() {
        assertEquals(0.dp, compactDrawerWidth(48.dp))
        assertEquals(176.dp, compactDrawerWidth(240.dp))
        assertEquals(248.dp, compactDrawerWidth(320.dp))
        assertEquals(266.4f, compactDrawerWidth(360.dp).value, 0.01f)
        assertEquals(296.dp, compactDrawerWidth(400.dp))
        assertEquals(304.dp, compactDrawerWidth(600.dp))
    }

    @Test
    fun firstOpenUsesDefaultOrder() {
        assertEquals(DefaultNavOrder, normalizeNavOrder(null, keys))
    }

    @Test
    fun migrationRemovesRetiredShortcutsAndPreservesCustomOrder() {
        val saved = listOf("connect", "calls", "channels", NAV_DIVIDER, "saved", "browser")
        assertEquals(listOf("calls", NAV_DIVIDER, "saved", "browser", "plans", "files", "mini", "teach"), normalizeNavOrder(saved, keys))
        val moved = unpinNav(DefaultNavOrder, "browser")
        assertEquals(moved, normalizeNavOrder(moved, keys))
    }

    @Test
    fun movingAcrossDividerPinsAndUnpins() {
        assertEquals(listOf("browser", "calls", "saved", "plans", "files", NAV_DIVIDER, "mini", "teach"), moveNav(DefaultNavOrder, "calls", 1))
    }

    /** 无障碍:放到侧栏是侧栏里最后一个,移走是「更多」里第一个。 */
    @Test
    fun pinAndUnpinLandNextToDivider() {
        assertEquals(listOf("browser", "saved", "plans", "files", "teach", NAV_DIVIDER, "mini", "calls"), pinNav(DefaultNavOrder, "teach"))
        assertEquals(listOf("browser", "plans", "files", NAV_DIVIDER, "saved", "mini", "calls", "teach"), unpinNav(DefaultNavOrder, "saved"))
    }
}
