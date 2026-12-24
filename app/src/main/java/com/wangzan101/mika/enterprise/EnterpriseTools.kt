package com.wangzan101.mika.enterprise

import android.content.Context
import com.wangzan101.mika.core.model.Pcm16
import java.io.IOException
import kotlin.coroutines.resumeWithException
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.serialization.json.*
import okhttp3.*
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.RequestBody.Companion.toRequestBody

internal val enterpriseRoles = listOf("asr", "tts", "image_gen", "video_gen")

internal fun HarnessState.offers(role: String): Boolean {
    val kind = if (role.endsWith("_gen")) "job" else "tool"
    return identity != null && catalogReady && routes?.candidates(role, kind)?.isNotEmpty() == true
}

internal fun Context.servicePreferences(id: HarnessIdentity) = getSharedPreferences("enterprise-services-${id.owner}", Context.MODE_PRIVATE)

private suspend fun HarnessApi.audio(session: HarnessSession, role: String, bytes: ByteArray): ByteArray =
    suspendCancellableCoroutine { cont ->
        val asr = role == "asr"
        val body = bytes.toRequestBody((if (asr) "application/octet-stream" else "application/json").toMediaType())
        val call = http.newCall(Request.Builder().url(session.origin + HARNESS_ROOT + "/ai-tools/" + role)
            .header("Authorization", "Bearer ${session.access}").post(body).build())
        cont.invokeOnCancellation { call.cancel() }
        call.enqueue(object : Callback {
            override fun onFailure(call: Call, e: IOException) { if (cont.isActive) cont.resumeWithException(e) }
            override fun onResponse(call: Call, response: Response) {
                val result = runCatching {
                    response.use {
                        if (!it.isSuccessful) throw HarnessFailure(if (it.code == 401) HarnessIssue.Expired else HarnessIssue.Denied, it.code)
                        val data = it.body ?: invalid()
                        val source = data.source()
                        if (!asr && data.contentType()?.subtype != "pcm") invalid()
                        if (source.request((if (asr) 1L else 24L) * 1024 * 1024 + 1)) invalid()
                        source.readByteArray().also { raw -> if (raw.isEmpty() || (!asr && raw.size % 2 != 0)) invalid() }
                    }
                }
                if (cont.isActive) cont.resumeWith(result)
            }
        })
    }

internal suspend fun HarnessAccount.transcribe(id: HarnessIdentity, wav: ByteArray): String = authorized(id) {
    if (!state.value.offers("asr")) invalid()
    val raw = api.audio(it, "asr", wav)
    Json.parseToJsonElement(raw.decodeToString()).jsonObject.string("text")?.takeIf { it.length <= 65536 } ?: invalid()
}

internal suspend fun HarnessAccount.speech(id: HarnessIdentity, text: String): ByteArray = authorized(id) {
    if (!state.value.offers("tts") || text.isBlank() || text.length > 5000) invalid()
    val body = buildJsonObject { put("text", text); put("voice_id", "stella"); put("format", "pcm") }
    Pcm16.wav(api.audio(it, "tts", body.toString().encodeToByteArray()), 24000)
}

internal data class MediaReceipt(val role: String, val id: String, val status: String) {
    val terminal get() = status in setOf("done", "failed", "expired", "cancelled")
    fun encode() = "$role:$id:$status"
    companion object {
        fun read(raw: String?): MediaReceipt? {
            val p = raw?.split(':') ?: return null
            if (p.size != 3 || p[0] !in setOf("image_gen", "video_gen") || !p[1].matches(Regex("[a-fA-F0-9-]{36}"))) return null
            return MediaReceipt(p[0], p[1], p[2])
        }
    }
}

internal suspend fun HarnessAccount.media(id: HarnessIdentity, job: MediaReceipt, op: String, prompt: String? = null) = authorized(id) { session ->
    if (!state.value.offers(job.role) || job.role !in setOf("image_gen", "video_gen")) invalid()
    val result = api.request(session.origin, "/media-jobs", session.access, buildJsonObject {
        put("role", job.role); put("requestId", job.id); put("operation", op)
        if (op == "create") put("prompt", prompt ?: invalid())
    })
    if (result.string("requestId") != job.id) invalid()
    val status = result.required("status")
    if (status !in setOf("queued", "running", "done", "failed", "expired", "cancelled", "unknown")) invalid()
    val link = if (op == "download" && status == "done") result.required("url", 4096) else null
    job.copy(status = status) to link
}
