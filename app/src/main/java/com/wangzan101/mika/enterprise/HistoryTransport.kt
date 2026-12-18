package com.wangzan101.mika.enterprise

import java.io.File
import java.io.IOException
import java.io.InputStream
import java.security.MessageDigest
import java.util.UUID
import java.util.concurrent.TimeUnit
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException
import kotlinx.coroutines.delay
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.*
import okhttp3.Call
import okhttp3.Callback
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.Request
import okhttp3.RequestBody.Companion.asRequestBody
import okhttp3.Response

internal const val HISTORY_LIMIT = 200L * 1024 * 1024
private val HEX_ID = Regex("[a-f0-9]{32}")
private val HEX_SHA = Regex("[a-f0-9]{64}")
internal fun historyId() = UUID.randomUUID().toString().replace("-", "")

@Serializable
internal data class HistoryFile(val name: String, val size: Long, val sha256: String) {
    init {
        require(name.isNotBlank() && name.codePointCount(0, name.length) <= 255 && name.trim() !in setOf(".", ".."))
        require(name.none { it.code <= 31 || it.code == 127 || it == '/' || it == '\\' })
        require(sha256.matches(HEX_SHA) && size in 0..HISTORY_LIMIT)
    }
}

@Serializable
internal data class VisibleMessage(val role: String, val text: String, val files: List<HistoryFile> = emptyList()) {
    init {
        require(role == "user" || role == "assistant")
        require(files.size <= 64 && (text.isNotBlank() || files.isNotEmpty()))
    }
}

@Serializable
internal data class HistoryThread(
    val id: String, val revision: Long, val updated: Long, val title: String,
    val messages: List<VisibleMessage>, val deleted: Boolean = false,
) {
    init {
        require(id.matches(HEX_ID) && revision >= 0 && updated >= 0)
        require(messages.size <= 4096 && title.codePointCount(0, title.length) <= 512)
        require(if (deleted) messages.isEmpty() && title.isEmpty() else messages.isNotEmpty() && title.isNotBlank())
    }
    fun matches(other: HistoryThread) = deleted == other.deleted && title == other.title && messages == other.messages
    fun attachments() = messages.flatMap { it.files }.distinctBy { it.sha256 }
}

internal data class HistoryPage(val items: List<HistoryThread>, val next: Long, val more: Boolean)

internal sealed interface HistoryReply {
    class Saved(val item: HistoryThread) : HistoryReply
    class Conflict(val item: HistoryThread) : HistoryReply
    class Missing(val missing: Set<String>) : HistoryReply
}

internal interface HistoryTransport {
    suspend fun page(id: HarnessIdentity, cursor: Long): HistoryPage
    suspend fun push(id: HarnessIdentity, thread: HistoryThread): HistoryReply
    suspend fun upload(id: HarnessIdentity, threadId: String, file: HistoryFile, source: File)
    suspend fun download(id: HarnessIdentity, threadId: String, file: HistoryFile, destination: File)
}

internal fun historyCopy(input: InputStream, target: File, limit: Long = HISTORY_LIMIT): Pair<Long, String> {
    val digest = MessageDigest.getInstance("SHA-256")
    var size = 0L
    target.outputStream().buffered().use { out ->
        val bytes = ByteArray(65536)
        while (true) {
            val n = input.read(bytes)
            if (n < 0) break
            size += n
            if (size > limit) throw IOException("Attachment exceeds limit")
            digest.update(bytes, 0, n)
            out.write(bytes, 0, n)
        }
    }
    return size to digest.digest().joinToString("") { "%02x".format(it) }
}

internal class HistoryHttp(private val account: HarnessAccount) : HistoryTransport {
    private val api = account.api
    private val fileClient = api.http.newBuilder().writeTimeout(120, TimeUnit.SECONDS)
        .readTimeout(120, TimeUnit.SECONDS).callTimeout(20, TimeUnit.MINUTES).build()

    override suspend fun page(id: HarnessIdentity, cursor: Long): HistoryPage = account.authorized(id) { session ->
        val response = api.request(session.origin, "/chat-history?after=$cursor", session.access)
        var sequence = cursor
        val items = (response["items"] as? JsonArray ?: invalid()).map {
            val item = Json.decodeFromJsonElement(HistoryThread.serializer(), it)
            if (item.revision <= sequence) invalid()
            sequence = item.revision
            item
        }
        val more = response.bool("more") ?: invalid()
        if (items.size > 50 || (items.isEmpty() && more) || response.number("next") != sequence) invalid()
        HistoryPage(items, sequence, more)
    }

    override suspend fun push(id: HarnessIdentity, thread: HistoryThread): HistoryReply = account.authorized(id) { session ->
        val body = buildJsonObject {
            put("id", thread.id)
            put("base", thread.revision)
            put("deleted", thread.deleted)
            put("title", thread.title)
            putJsonArray("messages") {
                thread.messages.forEach { add(Json.encodeToJsonElement(VisibleMessage.serializer(), it)) }
            }
        }
        if (body.toString().toByteArray().size > 2 * 1024 * 1024) throw HarnessFailure(HarnessIssue.Incompatible)
        val answer = api.request(session.origin, "/chat-history", session.access, body)
        val status = answer.string("status")
        if (status == "missing") {
            val hashes = (answer["missing"] as? JsonArray ?: invalid()).map { it.jsonPrimitive.content }.toSet()
            if (hashes.isEmpty() || !thread.attachments().map { it.sha256 }.containsAll(hashes)) invalid()
            return@authorized HistoryReply.Missing(hashes)
        }
        val item = Json.decodeFromJsonElement(HistoryThread.serializer(), answer["item"] ?: invalid())
        if (item.id != thread.id || item.revision < 1) invalid()
        when (status) {
            "saved" -> if (item.matches(thread)) HistoryReply.Saved(item) else invalid()
            "conflict" -> HistoryReply.Conflict(item)
            else -> invalid()
        }
    }

    override suspend fun upload(id: HarnessIdentity, threadId: String, file: HistoryFile, source: File) =
        reconnect { transfer(id, threadId, file, source, true) }

    override suspend fun download(id: HarnessIdentity, threadId: String, file: HistoryFile, destination: File) =
        reconnect { transfer(id, threadId, file, destination, false) }

    private suspend fun reconnect(run: suspend () -> Unit) {
        try {
            run()
        } catch (e: IOException) {
            delay(350)
            run()
        }
    }

    private suspend fun transfer(id: HarnessIdentity, thread: String, ref: HistoryFile, local: File, upload: Boolean) {
        require(thread.matches(HEX_ID))
        account.authorized(id) { session ->
            val builder = Request.Builder()
                .url("${session.origin}$HARNESS_ROOT/chat-history/files/$thread/${ref.sha256}")
                .header("Authorization", "Bearer ${session.access}")
            if (upload) builder.post(local.asRequestBody("application/octet-stream".toMediaType()))
            suspendCancellableCoroutine<Unit> { cont ->
                val call = fileClient.newCall(builder.build())
                cont.invokeOnCancellation { call.cancel() }
                call.enqueue(object : Callback {
                    override fun onFailure(call: Call, e: IOException) {
                        if (cont.isActive) cont.resumeWithException(e)
                    }
                    override fun onResponse(call: Call, response: Response) {
                        val result = runCatching {
                            response.use {
                                if (!it.isSuccessful) throw HarnessFailure(HarnessIssue.Server, it.code)
                                val body = it.body ?: invalid()
                                if (upload) {
                                    val source = body.source()
                                    if (source.request(4097L)) invalid()
                                    val result = Json.parseToJsonElement(source.readUtf8()) as? JsonObject ?: invalid()
                                    if (result.string("sha256") != ref.sha256 || result.number("size") != ref.size) invalid()
                                } else {
                                    val (size, hash) = historyCopy(body.byteStream(), local, ref.size)
                                    if (size != ref.size || hash != ref.sha256) throw IOException("Attachment verification failed")
                                }
                            }
                        }
                        if (cont.isActive) result.fold({ cont.resume(Unit) }, cont::resumeWithException)
                    }
                })
            }
        }
    }
}
