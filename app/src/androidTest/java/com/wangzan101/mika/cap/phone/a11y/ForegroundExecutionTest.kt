package com.wangzan101.mika.cap.phone.a11y

import android.app.UiAutomation
import android.provider.Settings
import androidx.test.platform.app.InstrumentationRegistry
import com.wangzan101.mika.IYoungApp
import com.wangzan101.mika.core.screen.uistate.ActionResult
import kotlinx.coroutines.*
import kotlinx.coroutines.flow.filterNotNull
import kotlinx.coroutines.flow.first
import org.junit.Assert.*
import org.junit.Test

class ForegroundExecutionTest {
    @Test fun readsActsAndVerifiesWithoutAHelper() = runBlocking<Unit> {
        val ins = InstrumentationRegistry.getInstrumentation()
        ins.getUiAutomation(UiAutomation.FLAG_DONT_SUPPRESS_ACCESSIBILITY_SERVICES)
        val context = ins.targetContext.applicationContext as IYoungApp
        val packageName = "com.wangzan101.mika.foregroundfixture"
        org.junit.Assume.assumeTrue("Run tools/foreground-fixture/check.sh on an isolated emulator",
            context.packageManager.getLaunchIntentForPackage(packageName) != null)
        assertEquals(0, Settings.Global.getInt(context.contentResolver, "adb_wifi_enabled", 0))
        val services = context.phone
        assertNull(services.hub.shell.value)
        DeviceSupport.service()
        val consent = services.foreground
        assertTrue(consent.claim("one"))
        assertFalse(consent.claim("second"))
        var stopped = false
        val screen = ForegroundScreen(context, context.appAccess, consent, "one", "local sample",
            { launchableApps(context.packageManager, context.packageName) }, { stopped = true })
        try {
            val acceptance = launch {
                val invitation = withTimeout(10000L) { consent.request.filterNotNull().first() }
                assertEquals(packageName, invitation.target)
                invitation.reply.complete(true)
            }
            assertTrue(screen.openApp(packageName, false) is ActionResult.Ok)
            acceptance.join()
            assertNull(screen.screenshotPng())
            delay(750)
            val first = withTimeout(5000) {
                var current = screen.snapshot()
                while (current.elements.none { it.name.contains("Begin sample", ignoreCase = true) }) {
                    delay(100); current = screen.snapshot()
                }
                current
            }
            assertEquals(packageName, first.packageName)
            val button = first.elements.first { it.role.contains("Button") && it.name.contains("Begin sample", ignoreCase = true) }
            assertTrue(screen.tapRef(button.ref, "old") is ActionResult.Failed)
            val tap = screen.tapRef(button.ref, first.snapshotId)
            assertTrue("tap result: $tap stopped=$stopped block=${screen.lastBlock}", tap is ActionResult.Ok)
            val second = screen.snapshot()
            assertTrue(second.elements.any { it.name.contains("Sample ready", ignoreCase = true) })
            val edit = second.elements.first { it.role.contains("EditText") }
            val typedResult = screen.typeText(edit.ref, second.snapshotId, "豌豆前台测试")
            assertTrue("type result: $typedResult stopped=$stopped block=${screen.lastBlock}", typedResult is ActionResult.Ok)
            delay(400)
            val typed = screen.snapshot()
            assertTrue(typed.elements.any { it.name.contains("豌豆前台测试") })
            val rows = typed.elements.map { it.name }.filter { it.startsWith("Example row") }
            assertTrue(rows.isNotEmpty())
            val scroll = screen.scroll(null, typed.snapshotId, true)
            assertTrue("scroll result: $scroll stopped=$stopped block=${screen.lastBlock}", scroll is ActionResult.Ok)
            delay(700)
            val after = screen.snapshot().elements.map { it.name }.filter { it.startsWith("Example row") }
            assertTrue(after.isNotEmpty() && rows != after)
            assertTrue(screen.openApp("com.android.settings", false) is ActionResult.Failed)
            assertNull(services.hub.shell.value)
            assertFalse(stopped)
            consent.release("one")
            assertTrue(screen.back() is ActionResult.Failed)
            assertTrue(stopped)
        } finally { withContext(Dispatchers.Main) { screen.close() } }
    }
}
