package com.wangzan101.mika.device

import java.util.UUID
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.serialization.json.*

/** Only a phone user's selection enters this grant. Never expose conversation IDs or the archive. */
internal class PhoneOutbox {
    data class Item(val id: String, val goal: String, val answer: String, val time: Long,
                    val received: Boolean = false, val result: String = "") {
        fun wire() = buildJsonObject {
            put("task_id", id); put("conversation", id); put("from_phone", true)
            put("goal", goal); put("started_at_ms", time); put("answer", answer)
            put("status", if (result.isNotEmpty()) "done" else "waiting_for_desktop")
            put("desktop_result", result); put("received", received)
        }
    }
    val items = MutableStateFlow<List<Item>>(emptyList())
    fun clear() { items.value = emptyList() }
    fun remove(id: String) { items.value = items.value.filterNot { it.id == id } }
    fun share(goal: String, answer: String = ""): Boolean {
        if (goal.isBlank() || goal.length > 8000 || answer.length > 8000) return false
        val rows = items.value
        if (rows.any { it.goal == goal && it.answer == answer && it.result.isEmpty() }) return true
        if (rows.size >= 12) return false
        items.value = listOf(Item("phone_" + UUID.randomUUID(), goal, answer, System.currentTimeMillis())) + rows
        return true
    }
    fun include(result: JsonObject): JsonObject {
        val body = result["body"] as? JsonObject ?: return result
        if (body["tasks"] !is JsonArray || items.value.isEmpty()) return result
        return JsonObject(result + ("body" to JsonObject(body + ("from_phone" to JsonArray(items.value.map { it.wire() })))))
    }
    fun respond(frame: JsonObject): JsonObject {
        val id = frame.field("id")
        fun reply(status: Int, value: JsonElement = JsonNull) = buildJsonObject {
            put("type", "desk.result"); put("id", id); put("status", status); put("body", value)
        }
        val path = frame.field("path").split('/')
        if (path.size != 3 || path.first() != "phone" || frame.field("query").isNotEmpty()) return reply(400)
        val body = frame["body"] as? JsonObject ?: return reply(400)
        val row = items.value.firstOrNull { it.id == path[1] } ?: return reply(404)
        val next = when (path.last()) {
            "received" -> row.copy(received = true)
            "result" -> {
                val text = body.field("text").trim()
                if (text.isEmpty() || text.length > 4000) return reply(400)
                if (row.result.isNotEmpty() && row.result != text) return reply(409)
                row.copy(received = true, result = text)
            }
            else -> return reply(403)
        }
        items.value = items.value.map { if (it.id == row.id) next else it }
        return reply(200, next.wire())
    }
}
