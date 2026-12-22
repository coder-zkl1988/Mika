package com.wangzan101.mika.cap.phone.a11y

import android.hardware.display.DisplayManager
import androidx.test.platform.app.InstrumentationRegistry
import com.wangzan101.mika.cap.phone.PhoneServices
import com.wangzan101.mika.cap.phone.display.AgentDisplay
import com.wangzan101.mika.core.action.ActionExecutor
import com.wangzan101.mika.core.action.ActionOutcome
import com.wangzan101.mika.core.action.ActionRecorder
import com.wangzan101.mika.core.action.Origin
import com.wangzan101.mika.core.assembly.toolDispatcher
import com.wangzan101.mika.core.device.access.AppAccessPolicy
import com.wangzan101.mika.core.model.Part
import com.wangzan101.mika.core.run.record.RunSink
import com.wangzan101.mika.core.safety.guard.OperationGuards
import com.wangzan101.mika.core.screen.uistate.AppAccessScreenPort
import kotlinx.coroutines.flow.filterNotNull
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import kotlinx.serialization.json.JsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Test

/** Uses the test APK's INFO activity only. Requires the phone helper and accessibility already enabled. */
class LocalProfileLaunchTest {
    @Test fun launchWithExplicitLocalUser() = runBlocking {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val target = DeviceSupport.TEST_PACKAGE
        val shared = PhoneServices.of(context).sharedShell
        val binding = shared.acquire()
        try {
            val shell = DeviceSupport.awaitShell(binding)
            val service = withTimeout(15000) { ScreenAccessibility.instance.filterNotNull().first() }
            val display = AgentDisplay(shell, 720, 1600, 320, context.getSystemService(DisplayManager::class.java))
            try {
                val lazy = LazyPhoneScreen(720, 1600, listApps = { listOf(target to "Probe") },
                    appCopies = { error("Local app must not query secondary profiles") }) {
                    AndroidScreen(service, shell, DeviceSupport.ready(display))
                }
                val screen = AppAccessScreenPort(lazy, AppAccessPolicy.ALLOW, packages = { listOf(target) })
                val executor = ActionExecutor(toolDispatcher(screen), OperationGuards(), null, gate = {},
                    recorder = ActionRecorder(RunSink.NONE))
                val args = """{"package":"$target","user":${AppCopyReader.myUser},"cold":false,"wait":1}"""
                val outcome = executor.run(Part.ToolCall("l", "phone_launch_app", args), Origin.Model(1))
                check(outcome is ActionOutcome.Ran) { outcome.javaClass.simpleName }
                assertEquals(outcome.content["error"].toString(), JsonPrimitive(true), outcome.content["ok"])
                assertEquals(display.displayId, shell.displayOfPackage(target))
            } finally { display.release() }
        } finally { shared.release() }
    }
}
