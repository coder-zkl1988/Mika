package com.wangzan101.mika.device

import com.wangzan101.mika.core.remote.HttpRequest
import com.wangzan101.mika.core.remote.HttpResponse
import kotlinx.serialization.json.*
import org.junit.Assert.*
import org.junit.Test

class DeviceTasksTest {
    private val requests = mutableListOf<HttpRequest>()
    private val api = DeviceTasks { requests.add(it); HttpResponse.json(200, "{}") }
    private fun send(path: String, write: Boolean = false, query: String = "", owner: String = "pair") = api.execute(buildJsonObject {
        put("id", "00000000-0000-4000-a000-000000000000"); put("path", path); put("query", query)
        if (write) putJsonObject("body") { put("goal", "test") }
    }, owner)["status"]!!.jsonPrimitive.int

    @Test fun rejectsOtherApisAndWrongMethods() {
        for (path in listOf("history", "device", "tasks/../device", "tasks/abc/cancel", "mcp", "tasks/abc/export"))
            assertTrue(send(path) >= 400)
        assertTrue(send("tasks/abc/files/x", true) >= 400)
        for (op in listOf("claim", "answer", "release")) assertEquals(403, send("tasks/a/interaction/$op", true))
        assertTrue(send("tasks", query = "limit=2&owner=foreign") >= 400)
        assertTrue(send("tasks", owner = "") >= 400)
        assertTrue(requests.isEmpty())
    }
    @Test fun appliesAuthorizedNamespaceAndTaskMethods() {
        assertEquals(200, send("tasks", query = "limit=20"))
        assertEquals("desktop:pair", requests.single().accessOwner)
        assertEquals("/api/v1/tasks", requests.single().path)
        assertEquals("GET", requests.single().method)
        for (path in listOf("tasks", "tasks/a/answer", "tasks/a/steer", "tasks/a/cancel", "uploads", "uploads/key", "uploads/key/discard")) {
            assertEquals(200, send(path, true, owner = "second"))
            assertEquals("POST", requests.last().method)
            assertEquals("desktop:second", requests.last().accessOwner)
        }
        assertEquals(200, send("tasks/a/files/f", query = "offset=0"))
        assertEquals(200, send("tasks/a/export", query = "offset=128"))
    }
}
