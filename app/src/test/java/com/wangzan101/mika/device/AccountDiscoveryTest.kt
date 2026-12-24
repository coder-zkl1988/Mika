package com.wangzan101.mika.device

import kotlinx.serialization.json.*
import org.junit.Assert.*
import org.junit.Test

class AccountDiscoveryTest {
    @Test fun acceptIsBoundToTheExactPeerAndDeadline() {
        val pin = "a".repeat(64)
        val ticket = "b".repeat(64)
        val invite = buildJsonObject {
            put("ttl", 60)
            putJsonObject("invitation") { put("id", "c".repeat(64)); put("pin", pin); put("ticket", ticket); put("name", "Mac") }
        }
        val row = DesktopInvitation.read(invite, 15)!!
        val offer = packet("offer", "pin" to pin, "ticket" to ticket)
        assertTrue(row.matches(offer, 60014))
        assertFalse(row.matches(offer, 60015))
        assertFalse(row.matches(packet("offer", "pin" to ticket, "ticket" to ticket), 16))
        assertFalse(row.matches(packet("offer", "pin" to pin, "ticket" to pin), 16))
        assertEquals(DeviceSession.offer(offer, null)?.code, row.code)
        assertNull(DesktopInvitation.read(JsonObject(invite + ("ttl" to JsonPrimitive(61))), 15))
        assertNull(DesktopInvitation.read(buildJsonObject {}, 15))
    }
}
