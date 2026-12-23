package com.wangzan101.mika.device

import com.wangzan101.mika.core.remote.HttpRequest
import com.wangzan101.mika.core.remote.HttpResponse
import java.net.InetAddress
import kotlinx.serialization.json.*

/** An approved desktop can only access its own tasks and their attachments. No generic HTTP tunnel. */
internal class DeviceTasks(private val dispatch: (HttpRequest) -> HttpResponse) {
    private val item = "[A-Za-z0-9_-]{1,160}"
    private val read = Regex("tasks(?:/$item(?:/files/$item|/export)?)?")
    private val write = Regex("(?:tasks(?:/$item/(?:answer|steer|cancel)|/$item/interaction/(?:claim|answer|release))?|uploads(?:/$item(?:/discard)?)?)")

    fun execute(frame: JsonObject, owner: String): JsonObject {
        val id = frame.field("id")
        fun reply(status: Int, body: JsonElement = JsonNull) = buildJsonObject {
            put("type", "desk.result"); put("id", id); put("status", status); put("body", body)
        }
        val path = frame.field("path")
        val data = frame["body"] as? JsonObject
        val query = frame.field("query")
        if (!Regex("[a-f0-9-]{36}").matches(id) || owner.isBlank()) return reply(403)
        if (data != null) {
            if (!write.matches(path) || query.isNotEmpty()) return reply(403)
        } else {
            if (!read.matches(path)) return reply(403)
            if (query.isNotEmpty() && !(if (path == "tasks") Regex("limit=[0-9]{1,2}(&before=[a-zA-Z0-9_=-]{1,512})?")
                    else Regex("offset=[0-9]{1,16}")).matches(query)) return reply(400)
            if (path.endsWith("/export") && query.isEmpty()) return reply(400)
        }
        val request = HttpRequest(if (data == null) "GET" else "POST", "/api/v1/$path",
            mapOf("content-type" to "application/json", "x-mika-client" to "WanDot Desktop"),
            data?.toString()?.toByteArray() ?: byteArrayOf(), InetAddress.getLoopbackAddress(), query,
            source = "paired-desktop", accessOwner = "desktop:$owner")
        return try {
            val response = dispatch(request)
            if (response.body.size > 960 * 1024) reply(413)
            else reply(response.status, Json.parseToJsonElement(response.body.decodeToString()))
        } catch (_: Exception) { reply(503) }
    }
}
