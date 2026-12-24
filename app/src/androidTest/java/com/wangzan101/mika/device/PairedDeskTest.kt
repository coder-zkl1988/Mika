package com.wangzan101.mika.device

import android.net.Uri
import com.wangzan101.mika.cap.phone.display.PipInput
import com.wangzan101.mika.core.run.ManualControl
import com.wangzan101.mika.cap.sandbox.SandboxDirs
import com.wangzan101.mika.cap.sandbox.WorkspaceKey
import com.wangzan101.mika.core.agent.AttachmentLines
import com.wangzan101.mika.core.agent.TaskState
import com.wangzan101.mika.task.attentionNotification
import com.wangzan101.mika.task.progressNotification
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
            val handoff = InstrumentationRegistry.getArguments().getString("handoff")
            val model = ScriptedModel().apply {
                intent = "ACT"
                feed("ask_user", """{"prompt":"Which format?","options":["Brief","Complete"]}""")

            }
            var thread = "mcp-" + java.util.UUID.randomUUID()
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
                if (handoff in listOf("agent", "view", "control", "stale")) {
                    link.send("agent-ready")
                    withContext(Dispatchers.IO) {
                        model.awaitCall()
                        val task = app.remoteTasks.list(50).single { it.goal == "Read the sample " + address.pin.take(12) }
                        thread = task.conversation
                        if (handoff != "agent") withContext(Dispatchers.Main) {
                            val run = requireNotNull(DeviceTaskState.run(thread))
                            val fixture = android.graphics.Bitmap.createBitmap(96, 128, android.graphics.Bitmap.Config.ARGB_8888)
                            fixture.eraseColor(android.graphics.Color.GREEN)
                            val port = FixtureInput(run.manualControl, this)
                            if (handoff == "view") {
                                run.runState._webOpen.value = true
                                run.runState._frames.value = fixture
                            } else {
                                run.runState._displayId.value = 97
                                run.runState._phoneFrames.value = fixture
                                run.runState._pipInput.value = port
                            }
                            try {
                                val viewer = withTimeout(15000) {
                                    while (link.workspaceView.value?.state?.code.isNullOrBlank()) delay(50)
                                    requireNotNull(link.workspaceView.value)
                                }
                                assertEquals(handoff != "view", viewer.canControl)
                                assertEquals("waiting", viewer.state.mode)
                                viewer.allowView()
                                if (handoff != "view") {
                                    withTimeout(10000) { while (!viewer.state.requested) delay(20) }
                                    assertEquals(ManualControl.State.Manual, port.controlState.value)
                                    assertEquals("watch", viewer.state.mode)
                                    assertTrue(port.actions.isEmpty())
                                    viewer.allowControl()
                                }
                                withTimeout(12000) { while (link.workspaceView.value != null) delay(50) }
                                viewer.stop() // repeated disposal must not resume a revoked task
                                if (handoff == "stale") {
                                    withTimeout(2000) { while (run.manualControl.currentSession?.workspace == true) delay(20) }
                                    assertEquals(ManualControl.State.Manual, port.controlState.value)
                                    assertTrue(port.actions.isEmpty())
                                    run.manualControl.end()
                                } else if (handoff == "control") {
                                    assertEquals(listOf("tap", "swipe", "back"), port.actions)
                                    assertEquals(ManualControl.State.Automatic, port.controlState.value)
                                }
                            } finally {
                                run.runState._webOpen.value = false
                                run.runState._frames.value = null
                                run.runState._displayId.value = -1
                                run.runState._phoneFrames.value = null
                                run.runState._pipInput.value = null
                            }
                        }
                        val reply = model.awaitCall()
                        assertTrue(reply.messages.any { it.parts.toString().contains("Brief") })
                        repeat(2) { model.answer("Desk fixture completed") }
                    }
                    withTimeout(30000) { while (link.session.value?.messages?.lastOrNull()?.text != "desk-test-ok") delay(100) }
                    link.allowTasks(false)
                    return@runBlocking
                }
                val checkSync = InstrumentationRegistry.getArguments().getString("syncFixture") == "true"
                if (checkSync) assertTrue(link.outbox.share("Review phone task", "Phone result"))
                link.send(thread)
                if (handoff == "reclaim") {
                    withTimeout(30000) { while (link.session.value?.messages?.lastOrNull()?.text != "verify-handoff") delay(25) }
                    val run = requireNotNull(DeviceTaskState.run(thread))
                    val state = run.state.value as TaskState.WaitingInput
                    val askId = requireNotNull(run.activeAsk).askId
                    assertTrue(state.desktopClaimed)
                    assertEquals(state, run.runState._tagged.value?.second)
                    assertNull(run.service.attentionNotification(run, state))
                    val progress = run.service.progressNotification(run, state)
                    assertTrue(progress.actions.all { it.remoteInputs.isNullOrEmpty() })
                    assertEquals(2, progress.actions.size)
                    // Invoke the current foreground notification's explicit reclaim, then deliver a stale answer callback.
                    progress.actions.first().actionIntent.send()
                    withTimeout(5000) { while ((run.state.value as? TaskState.WaitingInput)?.desktopClaimed != false) delay(25) }
                    val returned = run.state.value as TaskState.WaitingInput
                    assertEquals(returned, run.runState._tagged.value?.second)
                    assertNotNull(run.service.attentionNotification(run, returned))
                    val rejected = CompletableDeferred<Boolean>()
                    run.answerNotification("Old callback", askId, 0) { rejected.complete(true) }
                    assertTrue(withTimeout(3000) { rejected.await() })
                    assertEquals(askId, run.activeAsk?.askId)
                    link.send("reclaim-verified")
                }
                if (handoff == "release" || handoff == "expiry" || handoff == "reclaim") {
                    withTimeout(40000) { while (link.session.value?.messages?.lastOrNull()?.text != "answer-on-phone") delay(25) }
                    val run = requireNotNull(DeviceTaskState.run(thread))
                    val question = run.state.value as TaskState.WaitingInput
                    assertFalse(question.desktopClaimed)
                    TaskService.answer(app, "Brief", run.key)
                }
                withContext(Dispatchers.IO) {
                    model.awaitCall()
                    model.awaitCall()
                    if (handoff == "answer") {
                        model.feed("ask_user", """{"prompt":"Which format?","options":["Brief","Complete"]}""")
                        model.awaitCall()
                    }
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

/** A non-injecting task display. Uses the run's real manual input lock and counts accepted actions. */
private class FixtureInput(private val control: ManualControl, private val scope: CoroutineScope) : PipInput {
    val actions = mutableListOf<String>()
    override val controlState = control.state
    override val controlVersion get() = control.version
    override suspend fun beginControl(session: ManualControl.Session) = control.begin(session = session)
    override fun endControl() = scope.async { control.end() }
    override fun releaseControl(session: ManualControl.Session) {
        session.cancel()
        scope.launch { control.end(session) }
    }
    private suspend fun record(version: Long, op: String) {
        val session = requireNotNull(kotlin.coroutines.coroutineContext[ManualControl.Session])
        check(control.userInput(session) { check(version == control.version); actions.add(op) } == true)
    }
    override suspend fun tap(version: Long, fx: Float, fy: Float) = record(version, "tap")
    override suspend fun swipe(version: Long, points: List<Pair<Float, Float>>, durationMs: Long) = record(version, "swipe")
    override suspend fun back(version: Long) = record(version, "back")
    override suspend fun injectTouch(version: Long, action: Int, downTime: Long, eventTime: Long,
        pointerIds: IntArray, normXs: FloatArray, normYs: FloatArray) = error("stream input not permitted")
    override suspend fun cancelTouch(version: Long, downTime: Long) = Unit
    override fun onInteractiveChanged(interactive: Boolean) = Unit
}
