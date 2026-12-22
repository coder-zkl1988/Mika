package com.wangzan101.mika.device

import android.os.SystemClock
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import java.security.MessageDigest
import java.security.cert.X509Certificate
import java.util.concurrent.TimeUnit
import javax.net.ssl.SSLContext
import javax.net.ssl.X509TrustManager
import kotlinx.coroutines.*
import kotlinx.serialization.json.*
import okhttp3.*
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.RequestBody.Companion.toRequestBody
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class TaskViewServerTest {
    @Test
    fun tlsAndExplicitConsent() = runBlocking {
        val gate = TaskViewGate { SystemClock.elapsedRealtime() }
        val server =
            TaskViewServer(InstrumentationRegistry.getInstrumentation().targetContext, gate)
        val job = launch(Dispatchers.IO) { server.serve() }
        val endpoint = server.address.substringBefore('#')
        val pin = server.address.substringAfter('#')
        val trust =
            object : X509TrustManager {
                override fun getAcceptedIssuers(): Array<X509Certificate> = emptyArray()

                override fun checkClientTrusted(chain: Array<X509Certificate>, authType: String) {
                    error("no client certificates")
                }

                override fun checkServerTrusted(chain: Array<X509Certificate>, authType: String) {
                    val actual =
                        MessageDigest.getInstance("SHA-256")
                            .digest(chain.first().encoded)
                            .joinToString("") { "%02x".format(it) }
                    check(actual == pin)
                }
            }
        val tls = SSLContext.getInstance("TLS").apply { init(null, arrayOf(trust), null) }
        val client =
            OkHttpClient.Builder()
                .sslSocketFactory(tls.socketFactory, trust)
                .hostnameVerifier { host, _ -> host == endpoint.substringBefore(':') }
                .proxy(java.net.Proxy.NO_PROXY)
                .followRedirects(false)
                .callTimeout(6, TimeUnit.SECONDS)
                .build()
        fun call(op: String): JsonObject {
            val body =
                buildJsonObject {
                        put("action", op)
                        put("key", "f".repeat(32))
                    }
                    .toString()
                    .toRequestBody("application/json".toMediaType())
            return client
                .newCall(Request.Builder().url("https://$endpoint/task-view").post(body).build())
                .execute()
                .use {
                    assertEquals(200, it.code)
                    Json.parseToJsonElement(it.body!!.string()).jsonObject
                }
        }
        try {
            val result = call("join")
            assertEquals(gate.state().code, result.getValue("code").jsonPrimitive.content)
            assertNull(call("pull")["image"])
            gate.confirm(false)
            gate.publish("fixture-frame")
            assertEquals("fixture-frame", call("pull").getValue("image").jsonPrimitive.content)
            assertEquals("ended", call("close").getValue("mode").jsonPrimitive.content)
        } finally {
            job.cancelAndJoin()
            server.close()
        }
    }
}
