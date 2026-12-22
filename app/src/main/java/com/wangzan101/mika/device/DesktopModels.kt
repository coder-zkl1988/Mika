package com.wangzan101.mika.device

import java.util.concurrent.TimeUnit
import kotlinx.coroutines.*
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.serialization.json.*
import okhttp3.*
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.RequestBody.Companion.toRequestBody

internal data class DesktopModel(val id: String, val name: String)
internal data class ModelTurn(val role: String, val content: String)

/** Only the LAN client's pinned TLS socket may carry a model grant. Nothing is persisted. */
internal class DesktopModels(private val scope: CoroutineScope) {
    val choices = MutableStateFlow<List<DesktopModel>>(emptyList())
    val turns = MutableStateFlow<List<ModelTurn>>(emptyList())
    val running = MutableStateFlow(false)
    val failed = MutableStateFlow(false)
    private var client: OkHttpClient? = null
    private var target = ""
    private var key = ""
    private var call: Call? = null
    private var job: Job? = null

    fun connected(lan: OkHttpClient, address: DesktopAddress) {
        clear()
        client = lan.newBuilder().readTimeout(300, TimeUnit.SECONDS).build()
        target = "https://" + address.host + ":" + address.port + "/v1/chat/completions"
    }
    fun update(frame: JsonObject) {
        stop()
        key = frame.field("key").takeIf { it.matches(Regex("[a-f0-9]{64}")) }.orEmpty()
        choices.value = if (key.isEmpty()) emptyList() else (frame["models"] as? JsonArray).orEmpty().mapNotNull {
            val row = it as? JsonObject ?: return@mapNotNull null
            DesktopModel(row.field("id"), row.field("name")).takeIf { m -> m.id.isNotBlank() && m.name.isNotBlank() }
        }
        if (choices.value.isEmpty()) reset()
    }
    fun clear() {
        reset(); choices.value = emptyList(); key = ""; client = null; target = ""
    }
    fun reset() { stop(); turns.value = emptyList(); failed.value = false }
    fun stop() { job?.cancel(); call?.cancel(); job = null; call = null; running.value = false }
    fun ask(model: DesktopModel, question: String) {
        val lan = client ?: return
        if (running.value || model !in choices.value || question.isBlank() || question.length > 4000) return
        val messages = (turns.value + ModelTurn("user", question)).takeLast(19)
        val body = buildJsonObject {
            put("model", model.id); put("stream", true)
            putJsonArray("messages") { messages.forEach { line -> add(buildJsonObject {
                put("role", line.role); put("content", line.content)
            }) } }
        }
        val task = lan.newCall(Request.Builder().url(target).header("Authorization", "Bearer " + key)
            .post(body.toString().toRequestBody("application/json".toMediaType())).build())
        call = task; running.value = true; failed.value = false; turns.value = messages
        job = scope.launch {
            try {
                withContext(Dispatchers.IO) {
                    task.execute().use { response ->
                        check(response.isSuccessful)
                        val source = requireNotNull(response.body).source()
                        val output = StringBuilder()
                        while (isActive) {
                            val line = source.readUtf8Line() ?: break
                            if (!line.startsWith("data:")) continue
                            val value = line.removePrefix("data:").trim()
                            if (value == "[DONE]") break
                            val choice = (Json.parseToJsonElement(value).jsonObject["choices"] as? JsonArray)?.firstOrNull() as? JsonObject ?: continue
                            val fragment = (choice["delta"] as? JsonObject)?.field("content").orEmpty()
                            if (fragment.isEmpty()) continue
                            output.append(fragment)
                            withContext(Dispatchers.Main) { if (call === task) turns.value = messages + ModelTurn("assistant", output.toString()) }
                        }
                        check(output.isNotEmpty())
                    }
                }
            } catch (e: CancellationException) { throw e }
            catch (_: Exception) { if (call === task) failed.value = true }
            finally { if (call === task) { call = null; running.value = false } }
        }
    }
}
