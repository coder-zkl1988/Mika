package com.wangzan101.mika.device

import kotlinx.serialization.json.*
import org.junit.Assert.*
import org.junit.Test

class PhoneOutboxTest {
    @Test fun onlySelectedTaskCanReceiveOneResult() {
        val outbox = PhoneOutbox()
        assertTrue(outbox.share("goal", "answer"))
        assertTrue(outbox.share("goal", "answer"))
        val id = outbox.items.value.single().id
        fun post(task: String, op: String, text: String = "") = outbox.respond(buildJsonObject {
            put("id", java.util.UUID.randomUUID().toString()); put("path", "phone/$task/$op")
            putJsonObject("body") { put("text", text) }
        })["status"]?.jsonPrimitive?.int
        assertEquals(404, post("other", "received"))
        assertEquals(403, post(id, "execute"))
        assertEquals(200, post(id, "received"))
        assertEquals(200, post(id, "result", "ok"))
        assertEquals(200, post(id, "result", "ok"))
        assertEquals(409, post(id, "result", "no"))
        outbox.clear()
        assertEquals(404, post(id, "result", "late"))
    }
}
