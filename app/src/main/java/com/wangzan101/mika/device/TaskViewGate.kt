package com.wangzan101.mika.device

import com.wangzan101.mika.core.model.takeWhole
import java.util.UUID
import kotlinx.serialization.json.*

/** One short-lived viewer. A code is a comparison value, never a bearer credential. */
internal class TaskViewGate(private val interactive: Boolean = true, private val time: () -> Long) {
    private val expires = time() + 900_000L
    private var last = time()
    private var viewer: String? = null
    private var closed = false
    private var requested = false
    private var code = ""
    private var mode = "waiting"
    private var frame = 0L
    private var sentAt = 0L
    private var picture: String? = null
    private var pending: Pair<Long, JsonObject>? = null
    private val seen = ArrayDeque<String>()

    @Synchronized
    fun active() = !closed && time() < expires && (viewer == null || time() - last < 15000)

    @Synchronized
    fun close() {
        closed = true
        picture = null
        pending = null
        viewer = null
        mode = "ended"
    }

    @Synchronized
    fun revoke() {
        if (active() && viewer != null && mode != "waiting") confirm(false)
    }

    @Synchronized fun state() = Status(code, mode, requested)

    data class Status(
        val code: String = "",
        val mode: String = "waiting",
        val requested: Boolean = false,
    )

    @Synchronized
    fun confirm(control: Boolean) {
        check(active() && viewer != null && (!control || (mode == "watch" && requested)))
        mode = if (control) "control" else "watch"
        requested = false
        pending = null
    }

    @Synchronized
    fun publish(encoded: String?) {
        if (active() && mode != "waiting") {
            picture = encoded
            if (encoded != null) {
                frame++
                sentAt = time()
            } else pending = null
        }
    }

    @Synchronized
    fun command(): JsonObject? {
        val pair = pending ?: return null
        pending = null
        return pair.second.takeIf {
            active() && time() - pair.first < 2000 && mode == "control" && picture != null
        }
    }

    @Synchronized
    fun handle(message: JsonObject): JsonObject {
        check(active())
        val key = message["key"]?.jsonPrimitive?.content.orEmpty()
        require(key.matches(Regex("[a-f0-9]{32}")))
        val action = message["action"]?.jsonPrimitive?.content
        if (action == "join" && viewer == null) {
            viewer = key
            code = UUID.randomUUID().toString().takeWhole(8).uppercase()
        }
        require(viewer == key && action in listOf("join", "pull", "close"))
        last = time()
        if (action == "close") {
            close()
            return buildJsonObject { put("mode", "ended") }
        }
        val cmd = message["command"]?.jsonObject
        if (cmd != null) {
            require(action == "pull")
            when (cmd["op"]?.jsonPrimitive?.content) {
                "take" -> {
                    require(interactive && mode == "watch")
                    requested = true
                }
                "release" -> {
                    require(mode != "waiting")
                    confirm(false)
                }
                else -> {
                    require(
                        mode == "control" &&
                            pending == null &&
                            picture != null &&
                            time() - sentAt < 4000
                    )
                    val nonce = validate(cmd, frame)
                    require(nonce !in seen)
                    seen.addLast(nonce)
                    if (seen.size > 64) seen.removeFirst()
                    pending = time() to cmd
                }
            }
        }
        return buildJsonObject {
            put("mode", mode)
            put("code", code)
            put("requested", requested)
            put("interactive", interactive)
            put("frame", frame)
            if (mode != "waiting" && time() - sentAt < 4000) picture?.let { put("image", it) }
        }
    }

    companion object {
        fun validate(cmd: JsonObject, current: Long): String {
            val id = cmd.getValue("nonce").jsonPrimitive.content
            require(id.matches(Regex("[a-f0-9]{32}")))
            val displayed = cmd.getValue("frame").jsonPrimitive.long
            require(displayed > 0 && current - displayed in 0L..4L)
            val fields =
                when (cmd.getValue("op").jsonPrimitive.content) {
                    "tap" -> listOf("x", "y")
                    "swipe" -> listOf("x", "y", "x2", "y2")
                    "back" -> emptyList()
                    else -> error("unknown input")
                }
            require(cmd.keys == setOf("op", "nonce", "frame") + fields)
            fields.forEach {
                val v = cmd.getValue(it).jsonPrimitive
                require(!v.isString && v.float in 0f..1f)
            }
            return id
        }
    }
}
