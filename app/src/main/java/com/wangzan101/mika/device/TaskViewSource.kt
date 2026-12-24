package com.wangzan101.mika.device

import android.app.KeyguardManager
import android.graphics.Bitmap
import android.os.SystemClock
import android.util.Base64
import androidx.compose.runtime.*
import com.wangzan101.mika.IYoungApp
import com.wangzan101.mika.cap.phone.display.PipInput
import com.wangzan101.mika.core.run.ManualControl
import com.wangzan101.mika.enterprise.*
import com.wangzan101.mika.task.TaskRun
import java.io.ByteArrayOutputStream
import kotlinx.coroutines.*
import kotlinx.serialization.json.*

internal class TaskViewSource(private val app: IYoungApp, val run: TaskRun, val cloud: Boolean) {
    private val user = app.harness.state.value.identity
    private val guard = app.getSystemService(KeyguardManager::class.java)
    private val session = ManualControl.Session()
    private val id = run.runId.value
    private val screen = run.displayId.value
    private val web = run.webOpen.value
    private val input = if (web) null else run.pipInput.value
    private val gate = TaskViewGate(canControl) { SystemClock.elapsedRealtime() }
    private var version: Long? = null
    private var closed = false
    private var approval: String? = null
    private var server: TaskViewServer? = null
    private var room: String? = null
    private var secret: String? = null
    private var number = 0L
    private val seen = ArrayDeque<String>()
    private var approvedCode: String? = null
    var address by mutableStateOf("")
        private set

    var state by mutableStateOf(TaskViewGate.Status())
        private set

    var failed by mutableStateOf(false)
        private set

    val canControl
        get() = input != null && !web

    fun allowView() {
        if (valid() && state.mode == "waiting" && state.code.isNotEmpty()) {
            approvedCode = state.code
            approval = "watch"
        }
    }

    fun allowControl() {
        if (valid() && state.requested && canControl) approval = "control"
    }

    fun revoke() {
        release()
        approval = "watch"
        if (!cloud) gate.revoke()
    }

    private fun release() {
        if (version != null) {
            input?.onInteractiveChanged(false)
            version = null
        }
        input?.releaseControl(session)
    }

    fun stop() {
        closed = true
        gate.close()
        release()
    }

    private fun valid() =
        !closed &&
            !guard.isDeviceLocked &&
            app.deviceLink.active.value &&
            app.harness.state.value.identity == user &&
            (!cloud || (user != null && app.deviceLink.remoteAccess.value)) &&
            app.taskState.runs.value.any { it === run } &&
            run.runId.value == id &&
            run.webOpen.value == web &&
            (web || (run.displayId.value == screen && input === run.pipInput.value))

    private fun frame(): Bitmap? = if (web) run.frames.value else run.phoneFrames.value

    private suspend fun encode(): String? {
        val original = frame() ?: return null
        return withContext(Dispatchers.Default) {
            if (original.isRecycled) return@withContext null
            val ratio = minOf(1.0, 1250.0 / maxOf(original.width, original.height))
            val scaled =
                Bitmap.createScaledBitmap(
                    original,
                    maxOf(1, (original.width * ratio).toInt()),
                    maxOf(1, (original.height * ratio).toInt()),
                    true,
                )
            try {
                val stream = ByteArrayOutputStream()
                if (
                    !scaled.compress(Bitmap.CompressFormat.JPEG, 66, stream) ||
                        stream.size() > 440000
                )
                    null
                else Base64.encodeToString(stream.toByteArray(), Base64.NO_WRAP)
            } finally {
                if (scaled !== original) scaled.recycle()
            }
        }
    }

    private suspend fun control(command: JsonObject, port: PipInput) {
        val v = version ?: return
        if (
            !valid() ||
                frame() == null ||
                state.mode != "control" ||
                port.controlVersion != v ||
                port.controlState.value != ManualControl.State.Manual
        )
            return
        val nonce = TaskViewGate.validate(command, number)
        if (nonce in seen) return
        seen.addLast(nonce)
        if (seen.size > 64) seen.removeFirst()
        fun f(k: String) = command.getValue(k).jsonPrimitive.float
        when (command.string("op")) {
            "tap" -> port.tap(v, f("x"), f("y"))
            "back" -> port.back(v)
            "swipe" -> port.swipe(v, listOf(f("x") to f("y"), f("x2") to f("y2")), 320)
        }
    }

    /** Pull-only workspace viewer. Uses the task RPC binding instead of opening an additional server. */
    internal val kind get() = if (web) "browser" else "virtual"
    internal fun workspaceActive() = !cloud && valid() && gate.active() && app.deviceLink.direct.value &&
        app.deviceLink.taskAccess.value && !app.deviceLink.sharing.value

    internal suspend fun workspace(message: JsonObject): JsonObject {
        check(workspaceActive())
        require(message.keys == setOf("action", "key"))
        val response = gate.handle(message)
        if (message.field("action") == "close") { stop(); return response }
        if (approval == "watch") {
            check(approvedCode == gate.state().code)
            gate.confirm(false); approval = null
        }
        state = gate.state()
        if (state.mode == "watch") {
            val encoded = encode()
            check(workspaceActive())
            gate.publish(encoded)
        }
        return buildJsonObject {
            put("mode", state.mode); put("code", state.code); put("kind", kind)
            val fresh = gate.handle(buildJsonObject { put("key", message.field("key")); put("action", "pull") })
            fresh["image"]?.let { put("image", it) }
            fresh["frame"]?.let { put("frame", it) }
        }
    }

    private suspend fun relay(message: JsonObject): JsonObject =
        app.harness.authorized(requireNotNull(user)) { s ->
            require(s.origin.startsWith("https://") || s.origin.startsWith("http://127.0.0.1:"))
            app.harness.api.request(s.origin, "/mobile/task-window", s.access, message)
        }

    private fun packet(action: String, extra: JsonObjectBuilder.() -> Unit = {}) = buildJsonObject {
        put("action", action)
        room?.let { put("room", it) }
        secret?.let { put("key", it) }
        extra()
    }

    suspend fun start() {
        try {
            coroutineScope {
                if (cloud) {
                    val reply =
                        relay(
                            packet("create") {
                                put("source", "android")
                                put("interactive", canControl)
                            }
                        )
                    room = reply.required("room")
                    secret = reply.required("key")
                    address = room!!.take(6)
                } else {
                    withContext(Dispatchers.IO) { server = TaskViewServer(app, gate) }
                    val socket = requireNotNull(server)
                    address = socket.address
                    launch { socket.serve() }
                    launch(Dispatchers.IO) {
                        try {
                            while (isActive && gate.active()) delay(250)
                        } finally {
                            socket.interrupt()
                        }
                    }
                }
                val until = SystemClock.elapsedRealtime() + 900000L
                while (
                    isActive && valid() && gate.active() && SystemClock.elapsedRealtime() < until
                ) {
                    val grant = approval
                    approval = null
                    if (grant == "control") {
                        val port = requireNotNull(input)
                        check(port.controlState.value == ManualControl.State.Automatic)
                        check(withTimeout(5000) { port.beginControl(session) })
                        check(valid() && port.controlState.value == ManualControl.State.Manual)
                        version = port.controlVersion
                        port.onInteractiveChanged(true)
                    }
                    if (
                        version != null &&
                            (input?.controlState?.value != ManualControl.State.Manual ||
                                input.controlVersion != version)
                    )
                        break
                    val encoded = if (approvedCode != null) encode() else null
                    if (!valid()) break
                    val image = encoded.takeIf { frame() != null }
                    if (image != null) number++
                    val command: JsonObject?
                    if (cloud) {
                        val answer =
                            withTimeout(6500) {
                                relay(
                                    packet("exchange") {
                                        if (grant != null) {
                                            put("mode", grant)
                                            put("code", state.code)
                                        }
                                        if (image != null) {
                                            put("image", image)
                                            put("frame", number)
                                        } else put("blank", true)
                                    }
                                )
                            }
                        state =
                            TaskViewGate.Status(
                                answer.string("code").orEmpty(),
                                answer.required("mode"),
                                answer.bool("requested") == true,
                            )
                        if (approvedCode != null) check(state.code == approvedCode)
                        command = answer.obj("command")
                    } else {
                        if (server?.valid() != true) break
                        if (grant != null) gate.confirm(grant == "control")
                        gate.publish(image)
                        state = gate.state()
                        command = gate.command()
                    }
                    if (state.mode != "control" && version != null) release()
                    if (command != null && input != null && image != null) control(command, input)
                    delay(if (cloud) 350 else 170)
                }
                gate.close()
            }
        } catch (e: CancellationException) {
            throw e
        } catch (_: Exception) {
            failed = true
        } finally {
            stop()
            state = TaskViewGate.Status(mode = "ended")
            withContext(NonCancellable) {
                withContext(Dispatchers.IO) { server?.close() }
                if (cloud && room != null && app.harness.state.value.identity == user)
                    runCatching { withTimeout(2500) { relay(packet("close")) } }
            }
        }
    }
}
