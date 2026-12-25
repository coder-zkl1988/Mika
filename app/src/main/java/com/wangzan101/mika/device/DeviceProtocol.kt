package com.wangzan101.mika.device

import com.wangzan101.mika.core.model.takeWhole
import java.security.MessageDigest
import kotlinx.serialization.json.*

internal data class DesktopAddress(val host: String, val port: Int, val pin: String) {
    companion object {
        fun parse(value: String): DesktopAddress? {
            val host = value.substringBefore(':')
            val ip = host.split('.').map { it.toIntOrNull()?.takeIf { n -> n in 0..255 && n.toString() == it } ?: return null }
            if (ip.size != 4 || !(ip[0] == 10 || (ip[0] == 192 && ip[1] == 168) || (ip[0] == 172 && ip[1] in 16..31))) return null
            val port = value.substringAfter(':').substringBefore('#').toIntOrNull()?.takeIf { it in 1..65535 } ?: return null
            val pin = value.substringAfter('#')
            if (!pin.matches(Regex("[a-f0-9]{64}"))) return null
            return DesktopAddress(host, port, pin)
        }
    }
}

internal fun JsonObject.field(key: String) = (this[key] as? JsonPrimitive)?.takeIf { it.isString }?.content.orEmpty()
internal fun packet(type: String, vararg fields: Pair<String, String>) = buildJsonObject {
    put("type", type)
    fields.forEach { (name, value) -> put(name, value) }
}
internal fun digest(data: ByteArray) = MessageDigest.getInstance("SHA-256").digest(data).joinToString("") { "%02x".format(it) }
internal data class DeviceText(val id: String, val text: String, val incoming: Boolean)
internal data class DeviceSession(
    val name: String, val pin: String, val ticket: String, val addresses: List<DesktopAddress>,
    val accepted: Boolean = false, val connected: Boolean = false, val messages: List<DeviceText> = emptyList(),
    val outbound: DeviceText? = null, val seen: List<String> = emptyList(),
) {
    val code get() = digest("$pin:$ticket".toByteArray()).takeWhole(8).uppercase()
    fun exchange(frame: JsonObject, lan: Boolean): Pair<DeviceSession?, JsonObject> {
        if (!lan && frame.field("ticket") != ticket) return this to packet("denied")
        val type = frame.field("type")
        if (type == "disconnect") return null to packet("disconnected")
        if (!accepted) return this to packet("waiting")
        val approved = connected || (lan && type == "connected") || (type == "check" && frame["approved"] == JsonPrimitive(true))
        if (!approved) return this to packet("accepted")
        val ack = if (type == "ack") frame.field("id") else frame.field("ack")
        val next = copy(connected = true, outbound = outbound?.takeUnless { it.id == ack })
        if (type == "message") {
            val id = frame.field("id"); val text = frame.field("text")
            if (id.length !in 1..64 || text.isBlank() || text.length > 4096) return next to packet("denied")
            val result = if (id in seen) next else next.copy(messages = (messages + DeviceText(id, text, true)).takeLast(50), seen = (seen + id).takeLast(256))
            return result to packet("ack", "id" to id)
        }
        val pending = next.outbound
        if (pending != null) return next to packet("message", "id" to pending.id, "text" to pending.text)
        return next to packet("active")
    }
    companion object {
        fun offer(frame: JsonObject, local: DesktopAddress?): DeviceSession? {
            val ticket = frame.field("ticket"); val pin = frame.field("pin")
            if (frame.field("type") != "offer" || !ticket.matches(Regex("[0-9a-f]{64}")) || !pin.matches(Regex("[0-9a-f]{64}"))) return null
            if (local != null && local.pin != pin) return null
            val options = (frame["addresses"] as? JsonArray).orEmpty().take(8).mapNotNull {
                DesktopAddress.parse((it as? JsonPrimitive)?.content.orEmpty())?.takeIf { addr -> addr.pin == pin }
            }
            return DeviceSession(frame.field("name").takeWhole(80), pin, ticket, (listOfNotNull(local) + options).distinct())
        }
    }
}
