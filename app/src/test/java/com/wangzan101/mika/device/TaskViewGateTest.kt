package com.wangzan101.mika.device

import java.io.BufferedInputStream
import kotlinx.serialization.json.*
import org.junit.Assert.*
import org.junit.Test

class TaskViewGateTest {
    @Test
    fun readOnlySourceRejectsControlAndRevokeIsSafeBeforeJoin() {
        val gate = TaskViewGate(false) { 0L }
        gate.revoke()
        fun message(action: String) = buildJsonObject {
            put("action", action)
            put("key", "a".repeat(32))
            if (action == "pull") putJsonObject("command") { put("op", "take") }
        }
        assertFalse(gate.handle(message("join")).getValue("interactive").jsonPrimitive.boolean)
        gate.confirm(false)
        assertTrue(runCatching { gate.handle(message("pull")) }.isFailure)
        assertEquals("watch", gate.state().mode)
    }

    @Test
    fun firstFrameNeedsConsentAndControlIsSeparate() {
        var now = 0L
        val gate = TaskViewGate { now }
        fun send(action: String = "pull", who: String = "a", command: JsonObject? = null) =
            gate.handle(
                buildJsonObject {
                    put("action", action)
                    put("key", who.repeat(32))
                    command?.let { put("command", it) }
                }
            )
        send("join")
        gate.publish("never")
        assertNull(send()["image"])
        assertTrue(runCatching { send("join", "b") }.isFailure)
        gate.confirm(false)
        gate.publish("frame")
        assertEquals("frame", send().getValue("image").jsonPrimitive.content)
        val tap = buildJsonObject {
            put("op", "tap")
            put("frame", 1)
            put("x", 0.2)
            put("y", 0.5)
            put("nonce", "d".repeat(32))
        }
        assertTrue(runCatching { send(command = tap) }.isFailure)
        send(command = buildJsonObject { put("op", "take") })
        gate.confirm(true)
        send(command = tap)
        assertEquals(tap, gate.command())
        assertNull(gate.command())
        assertTrue(runCatching { send(command = tap) }.isFailure)
        gate.confirm(false)
        assertTrue(runCatching { send(command = tap) }.isFailure)
        now = 16000
        assertFalse(gate.active())
        assertTrue(runCatching { send() }.isFailure)
    }

    @Test
    fun rejectsCrossSiteAndOversizedRequests() {
        fun read(extra: String) =
            TaskViewServer.readRequest(
                BufferedInputStream(
                    ("POST /task-view HTTP/1.1\r\nContent-Type: application/json\r\n" +
                            extra +
                            "Content-Length: 2\r\n\r\n{}")
                        .byteInputStream()
                )
            )
        assertEquals(0, read("").size)
        assertTrue(runCatching { read("Origin: https://example.org\r\n") }.isFailure)
        assertTrue(runCatching { read("Content-Length: 4097\r\n") }.isFailure)
    }
}
