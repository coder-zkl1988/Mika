package com.wangzan101.mika.device

import android.net.Uri
import com.wangzan101.mika.cap.sandbox.SandboxDirs
import com.wangzan101.mika.cap.sandbox.WorkspaceKey
import com.wangzan101.mika.core.agent.AttachmentLines
import org.json.JSONObject
import androidx.activity.ComponentActivity
import androidx.test.ext.junit.rules.ActivityScenarioRule
import androidx.test.ext.junit.runners.AndroidJUnit4
import com.wangzan101.mika.task.ScriptedModel
import com.wangzan101.mika.task.testTasks
import com.wangzan101.mika.DeviceTaskState
import com.wangzan101.mika.task.TaskService
import org.junit.Rule
import androidx.test.platform.app.InstrumentationRegistry
import com.wangzan101.mika.IYoungApp
import kotlinx.coroutines.*
import org.junit.Assert.*
import org.junit.Assume.assumeTrue
import org.junit.Test
import org.junit.runner.RunWith

/** Run against a local desktop test window. Use a private fixture task and a scripted model. */
@RunWith(AndroidJUnit4::class)
class PairedDeskTest {
    @get:Rule val foreground = ActivityScenarioRule(ComponentActivity::class.java)
    @Test fun localGrant() {
        val raw = InstrumentationRegistry.getArguments().getString("deskAddress")
        assumeTrue(raw != null)
        val address = requireNotNull(DesktopAddress.parse(requireNotNull(raw)))
        val app = InstrumentationRegistry.getInstrumentation().targetContext.applicationContext as IYoungApp
        runBlocking(Dispatchers.Main) {
            val link = app.deviceLink
            check(!DeviceTaskState.busy.value)
            val env = testTasks
            val primary = env.modelFactory
            val light = env.lightModelFactory
            val vision = env.visionModelFactory
            val model = ScriptedModel().apply {
                intent = "ACT"
                feed("ask_user", """{"prompt":"Which format?","options":["Brief","Complete"]}""")

            }
            val thread = "mcp-" + java.util.UUID.randomUUID()
            val previousRemote = link.remoteAccess.value
            delay(1000)
            assertNull(link.session.value)
            link.allowRemote(false)
            link.enable()
            try {
                env.modelFactory = { _, _ -> model }
                env.visionModelFactory = { _, _ -> null }
                env.lightModelFactory = { _, _ -> null }
                link.connect(if (InstrumentationRegistry.getArguments().getString("deskReverse") == "true")
                    address.copy(host = "127.0.0.1") else address)
                withTimeout(15000) { while (link.session.value == null) {
                    check(link.active.value) { "link disabled" }
                    check(!link.failed.value) { "socket failed" }
                    delay(100)
                } }
                val stage = InstrumentationRegistry.getArguments().getString("trustStage")
                if (stage != "second") link.approve()
                withTimeout(15000) { while (!link.direct.value) delay(100) }
                assertFalse(link.taskAccess.value)
                if (stage != null) {
                    if (stage == "first") {
                        withTimeout(10000) { while (!link.trustRequested.value) delay(50) }
                        link.confirmTrust(true)
                        withTimeout(10000) { while (!link.trusted.value) delay(50) }
                        delay(1000)
                    } else {
                        assertTrue(link.trusted.value)
                        link.send("restore-verified")
                        withTimeout(10000) { while (link.trusted.value) delay(50) }
                    }
                    return@runBlocking
                }
                link.allowTasks(true)
                if (InstrumentationRegistry.getArguments().getString("panelFixture") == "true") {
                    assertTrue(link.outbox.share("核对手机整理的结果", "已整理 3 条记录，请电脑复核。"))
                    withTimeout(90000) { while (link.outbox.items.value.single().result.isEmpty()) delay(100) }
                    val item = link.outbox.items.value.single()
                    assertTrue(item.received)
                    assertEquals("3 条记录已核对完成", item.result)
                    delay(3500)
                    link.outbox.remove(item.id)
                    delay(5000)
                    return@runBlocking
                }
                val checkSync = InstrumentationRegistry.getArguments().getString("syncFixture") == "true"
                if (checkSync) assertTrue(link.outbox.share("Review phone task", "Phone result"))
                link.send(thread)
                withContext(Dispatchers.IO) {
                    model.awaitCall()
                    model.awaitCall()
                    val task = app.remoteTasks.list(50).single { it.conversation == thread }
                    val input = AttachmentLines.parse(task.goal).files.single().first
                    model.feed("share_file", JSONObject().put("path", input).put("name", "desk-result.txt").toString())
                    model.awaitCall()
                    repeat(2) { model.answer("Desk fixture completed") }
                }
                withTimeout(60000) { while (link.session.value?.messages?.lastOrNull()?.text != "desk-test-ok") delay(100) }
                if (InstrumentationRegistry.getArguments().getString("modelFixture") == "true") {
                    val model = link.desktopModels.choices.value.single()
                    assertEquals("fixture", model.id)
                    link.desktopModels.ask(model, "fixture")
                    withTimeout(10000) { while (link.desktopModels.running.value) delay(100) }
                    assertFalse(link.desktopModels.failed.value)
                    assertEquals("fixture reply", link.desktopModels.turns.value.last().content)
                }
                if (checkSync) {
                    val item = link.outbox.items.value.single()
                    assertTrue(item.received)
                    assertEquals("Desktop result", item.result)
                }
                link.allowTasks(false)
                assertTrue(link.outbox.items.value.isEmpty())
                assertFalse(link.taskAccess.value)
                delay(500)
            } finally {
                link.disable()
                link.allowRemote(previousRemote)
                DeviceTaskState.run(thread)?.let { TaskService.cancel(app, it.key) }
                env.modelFactory = primary
                env.visionModelFactory = vision
                env.lightModelFactory = light
                withContext(Dispatchers.IO) {
                    for ((_, files) in app.conversations.records(thread)) for (file in files) {
                        if (file.name == "desk-result.txt") app.contentResolver.delete(Uri.parse(file.uri), null, null)
                    }
                    app.conversations.delete(thread)
                    SandboxDirs(app).workspace(WorkspaceKey.Conversation(thread)).deleteRecursively()
                }
            }
        }
    }
}
