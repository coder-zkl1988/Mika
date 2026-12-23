package com.wangzan101.mika.device

import org.junit.Assert.*
import org.junit.Test

class DesktopTaskGrantTest {
    @Test fun onlySameAuthenticatedPinnedResumeCanRestore() {
        val pin = "1".repeat(64)
        val owner = "2".repeat(64)
        val saved = DesktopTaskGrant.key("tenant", "login", pin, owner)
        assertNotNull(saved)
        assertTrue(DesktopTaskGrant.restore(saved, saved, true, true, true))
        for (current in listOf(null, DesktopTaskGrant.key("other", "login", pin, owner),
            DesktopTaskGrant.key("tenant", "new", pin, owner), DesktopTaskGrant.key("tenant", "login", owner, owner),
            DesktopTaskGrant.key("tenant", "login", pin, pin))) {
            assertFalse(DesktopTaskGrant.restore(saved, current, true, true, true))
        }
        assertFalse(DesktopTaskGrant.restore(null, null, true, true, true))
        assertFalse(DesktopTaskGrant.restore(saved, saved, false, true, true))
        assertFalse(DesktopTaskGrant.restore(saved, saved, true, false, true))
        assertFalse(DesktopTaskGrant.restore(saved, saved, true, true, false))
    }
}
