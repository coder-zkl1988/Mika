package com.wangzan101.mika.enterprise

import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.buildJsonObject
import okhttp3.OkHttpClient
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class FeishuReceiptTest {
    @Test
    fun onlyProviderTerminalErrorsRetireReceipts() = runBlocking {
        MockWebServer().use { server ->
            val api = HarnessApi(OkHttpClient())
            val origin = server.url("/").toString().trimEnd('/')
            suspend fun retired(status: Int, response: String): Boolean {
                server.enqueue(MockResponse().setResponseCode(status).setBody(response))
                return try {
                    api.request(
                        origin,
                        "/messaging/feishu/devices/receipt",
                        body = buildJsonObject {},
                    )
                    error("Expected a failed request")
                } catch (e: HarnessFailure) {
                    e.terminalReceipt
                }
            }
            assertFalse(retired(404, "proxy unavailable"))
            assertFalse(retired(409, "{}"))
            assertFalse(retired(403, """{"status_code":28301}"""))
            assertTrue(retired(409, """{"status_code":28305}"""))
            assertTrue(retired(404, """{"status_code":28306}"""))
        }
    }
}
