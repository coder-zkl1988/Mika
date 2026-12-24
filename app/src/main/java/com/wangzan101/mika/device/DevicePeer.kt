package com.wangzan101.mika.device

import android.annotation.SuppressLint
import android.content.Context
import android.webkit.JavascriptInterface
import android.webkit.WebResourceRequest
import android.webkit.WebView
import android.webkit.WebViewClient
import kotlinx.coroutines.*
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.serialization.json.*

/** A local-only data channel. Native code owns the pairing ticket and validates every command. */
internal class DevicePeer(private val context: Context, private val scope: CoroutineScope) {
    val direct = MutableStateFlow(false)
    private var current: WebView? = null
    private var pending: CompletableDeferred<String?>? = null

    @SuppressLint("SetJavaScriptEnabled", "JavascriptInterface")
    suspend fun answer(sdp: String, handle: suspend (JsonObject) -> JsonObject): String? {
        close()
        if (sdp.length !in 1..30000) return null
        val result = CompletableDeferred<String?>()
        pending = result
        try {
            val web = WebView(context)
            current = web
            web.settings.javaScriptEnabled = true
            web.settings.allowFileAccess = false
            web.settings.allowContentAccess = false
            web.webViewClient = object : WebViewClient() {
                override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest) = true
            }
            web.addJavascriptInterface(object {
                @JavascriptInterface fun postMessage(message: String) {
                    scope.launch {
                        if (web !== current || message.length > 220000) return@launch
                        val event = runCatching { Json.parseToJsonElement(message).jsonObject }.getOrNull() ?: return@launch
                        val value = event.field("value")
                        when (event.field("kind")) {
                            "ready" -> web.evaluateJavascript("void answerPeer(" + JsonPrimitive(sdp) + ")", null)
                            "answer" -> result.complete(value)
                            "open" -> direct.value = true
                            "closed", "failed" -> close()
                            "data" -> {
                                val data = runCatching { Json.parseToJsonElement(value).jsonObject }.getOrNull() ?: return@launch
                                if (!direct.value || data.field("type") !in setOf("desk.request", "check", "message", "ack", "disconnect")) return@launch
                                val reply = handle(data)
                                if (current === web) web.evaluateJavascript("sendPeer(" + JsonPrimitive(reply.toString()) + ")", null)
                            }
                        }
                    }
                }
            }, "devicePeer")
            val html = context.assets.open("DevicePeer.html").bufferedReader().use { it.readText() }
            web.loadDataWithBaseURL("https://wandot-peer.invalid/", html, "text/html", "utf-8", null)
            val response = withTimeoutOrNull(6000) { result.await() }
            if (web !== current) return null
            if (response == null) close()
            return response
        } catch (error: CancellationException) { throw error }
        catch (_: Exception) { if (pending === result) close(); return null }
    }
    /** Notify the current authenticated peer without passing question content into the WebView. */
    fun hint(frame: JsonObject) {
        if (direct.value) current?.evaluateJavascript("sendPeer(" + JsonPrimitive(frame.toString()) + ")", null)
    }
    fun close() {
        pending?.complete(null); pending = null
        val web = current
        current = null; direct.value = false
        web?.removeJavascriptInterface("devicePeer"); web?.destroy()
    }
}
