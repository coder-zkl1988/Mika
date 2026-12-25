package com.wangzan101.mika.enterprise

import com.wangzan101.mika.core.model.takeWhole
import com.wangzan101.mika.BuildConfig
import com.wangzan101.mika.core.model.ListedModel
import com.wangzan101.mika.core.model.ModelEndpoint
import com.wangzan101.mika.core.model.ModelProtocol
import com.wangzan101.mika.core.model.oauth.Pkce
import java.io.IOException
import java.security.MessageDigest
import kotlinx.coroutines.delay
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlin.coroutines.resumeWithException
import okhttp3.Call
import okhttp3.Callback
import okhttp3.Response
import java.util.Base64
import java.util.concurrent.TimeUnit
import okhttp3.ConnectionPool
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.*
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody

// Published deployment address and DSH provider identifiers remain wire-compatible with Desktop.
private const val TEST_ORIGIN = "https://harness.sy.soyoung.com"
private const val PRODUCTION_ORIGIN = "https://harness.soyoung.com"
internal fun harnessOrigin(buildType: String) = if (buildType == "release") PRODUCTION_ORIGIN else TEST_ORIGIN

/** The test gateway sometimes advertises its old hostname. Never open it or forward extra parameters. */
internal fun loginPage(origin: String, id: String, advertised: String): String {
    if (!id.matches(Regex("[a-zA-Z0-9_-]{1,36}"))) invalid()
    val path = "/desktop-login?auth_id=$id"
    val expected = origin + path
    if (advertised != expected && !(origin == TEST_ORIGIN && advertised == "https://harness-test.sy.soyoung.com$path")) invalid()
    return expected
}
internal const val HARNESS_NAME = "SoYoung Harness"
internal const val HARNESS_ROOT = "/api/v1/dsh"
internal const val HARNESS_SIGN_IN = "soyoung-enterprise"

internal fun fingerprint(text: String): String = Base64.getUrlEncoder().withoutPadding()
    .encodeToString(MessageDigest.getInstance("SHA-256").digest(text.toByteArray()))

/** Never include access or refresh credentials in UI state, provider files, or error messages. */
@Serializable
internal class HarnessSession(
    val origin: String, val tenant: String, val user: String, val tenantName: String, val displayName: String,
    val access: String, val refresh: String, val validUntil: Long, val refreshUntil: Long, val sessionId: String,
) {
    val owner: String get() = fingerprint("$origin\n$tenant\n$user")
    val providerId: String get() = "$HARNESS_SIGN_IN:$owner"
}

internal enum class HarnessIssue { Address, Disabled, Incompatible, Cancelled, Timeout, Expired, Offline, Denied, Server, Storage, LogoutUnconfirmed }
internal class HarnessFailure(
    val issue: HarnessIssue, val status: Int = 0, val terminalReceipt: Boolean = false,
) : Exception(issue.name)
internal fun invalid(): Nothing = throw HarnessFailure(HarnessIssue.Incompatible)

internal fun canonicalOrigin(raw: String, debug: Boolean = BuildConfig.DEBUG): String {
    val value = raw.trim()
    val url = value.toHttpUrlOrNull()
    if (url == null || value.any { it.isWhitespace() || it == '\\' || it.isISOControl() } ||
        url.username.isNotEmpty() || url.password.isNotEmpty() || url.encodedPath != "/" ||
        url.query != null || url.fragment != null || value.substringAfter("://").trimEnd('/').contains('/') ||
        !(url.isHttps || (debug && url.host == "127.0.0.1" && url.scheme == "http"))
    ) throw HarnessFailure(HarnessIssue.Address)
    return url.toString().removeSuffix("/")
}

internal fun harnessModelLabel(id: String) = "WanDot #${id.substringAfter(':')}"

internal class Authorization(val id: String, val url: String, val timeoutMs: Long)
internal class HarnessModel(val listed: ListedModel, val streaming: Boolean, val maxOutput: Int?)

internal fun JsonObject.string(key: String) = (get(key) as? JsonPrimitive)?.takeIf { it.isString }?.content
internal fun JsonObject.obj(key: String) = get(key) as? JsonObject
internal fun JsonObject.bool(key: String) = (get(key) as? JsonPrimitive)?.takeUnless { it.isString }?.booleanOrNull
internal fun JsonObject.number(key: String) = (get(key) as? JsonPrimitive)?.takeUnless { it.isString }?.longOrNull
internal fun JsonObject.required(key: String, limit: Int = 256) =
    string(key)?.takeIf { it.isNotBlank() && it.length <= limit && it.none(Char::isISOControl) } ?: invalid()

/** Bounded JSON with a short reconnect for idempotent operations. Never replay a ticket or a refresh token. */
private suspend fun executeJson(http: OkHttpClient, request: Request): JsonObject =
    suspendCancellableCoroutine { cont ->
        val call = http.newCall(request)
        cont.invokeOnCancellation { call.cancel() }
        call.enqueue(object : Callback {
            override fun onFailure(call: Call, e: IOException) {
                if (cont.isActive) cont.resumeWithException(e)
            }

            override fun onResponse(call: Call, response: Response) {
                val result = runCatching {
                    response.use {
                        if (!it.isSuccessful) {
                            val issue = when (it.code) {
                                401 -> HarnessIssue.Expired
                                403 -> HarnessIssue.Denied
                                else -> HarnessIssue.Server
                            }
                            val retired = if (request.url.encodedPath == "$HARNESS_ROOT/messaging/feishu/devices/receipt" && it.code in setOf(404, 409)) {
                                val code = runCatching { Json.parseToJsonElement(it.peekBody(4096).string()).jsonObject.number("status_code") }.getOrNull()
                                (it.code == 404 && code == 28306L) || (it.code == 409 && code == 28305L)
                            } else false
                            throw HarnessFailure(issue, it.code, terminalReceipt = retired)
                        }
                        if (it.code == 204) return@use JsonObject(emptyMap())
                        val source = it.body?.source() ?: invalid()
                        if (source.request(4 * 1024 * 1024L + 1)) invalid()
                        val text = source.readUtf8()
                        runCatching { Json.parseToJsonElement(text) as? JsonObject }.getOrNull() ?: invalid()
                    }
                }
                if (cont.isActive) cont.resumeWith(result)
            }
        })
    }

internal class HarnessApi(client: OkHttpClient, val now: () -> Long = System::currentTimeMillis) {
    // Redirects are never followed by authenticated requests, including model calls.
    val http = client.newBuilder().followRedirects(false).followSslRedirects(false)
        .retryOnConnectionFailure(false).build()

    // A single-use authorization or refresh must not be replayed on a stale pooled connection.
    private val grants = http.newBuilder().connectionPool(ConnectionPool(0, 1, TimeUnit.SECONDS))
        .callTimeout(30, TimeUnit.SECONDS).build()

    suspend fun request(
        origin: String, path: String, token: String? = null, body: JsonObject? = null, idempotency: String? = null,
    ): JsonObject {
        require(path.startsWith("/") && !path.contains("..") && !path.contains('\\'))
        val builder = Request.Builder().url("$origin$HARNESS_ROOT$path")
            .header("Accept", "application/json").header("User-Agent", "WanDot/${BuildConfig.VERSION_NAME}")
        if (path == "/models") builder.header("X-WanDot-Workspace", "1")
        token?.let { builder.header("Authorization", "Bearer $it") }
        body?.let { builder.post(it.toString().toRequestBody("application/json".toMediaType())) }
        if (body != null && idempotency != null) builder.header("Idempotency-Key", idempotency)
        val request = builder.build()
        val auth = path == "/authorizations" || path == "/token" || path == "/logout"
        val client = if (auth) grants else http
        return try {
            executeJson(client, request)
        } catch (e: IOException) {
            if (body != null && path != "/chat-history" && path != "/logout") throw e
            delay(350)
            executeJson(client, request)
        }
    }

    suspend fun authorize(origin: String, redirect: String, verifier: String, state: String): Authorization {
        val config = request(origin, "/config")
        if (config.bool("enabled") != true) throw HarnessFailure(HarnessIssue.Disabled)
        if (config.string("client_id") != "dsh-desktop" || config.string("contract_version") !in setOf("0.4.0", "0.5.0")) invalid()
        val auth = request(origin, "/authorizations", body = buildJsonObject {
            put("client_id", "dsh-desktop")
            put("device_name", "WanDot Android")
            put("client_version", BuildConfig.VERSION_NAME)
            put("redirect_uri", redirect)
            put("state", state)
            put("code_challenge", Pkce.challenge(verifier))
            put("code_challenge_method", "S256")
        })
        val id = auth.required("auth_id", 36)
        val url = loginPage(origin, id, auth.required("authorize_url", 4096))
        val expires = auth.number("expires_in")?.takeIf { it > 0 } ?: invalid()
        return Authorization(id, url, expires.coerceAtMost(300) * 1000L)
    }

    suspend fun exchange(origin: String, auth: Authorization, verifier: String, ticket: String) =
        token(origin, buildJsonObject {
            put("grant_type", "identity_ticket")
            put("identity_ticket", ticket)
            put("auth_id", auth.id)
            put("code_verifier", verifier)
        })

    suspend fun refresh(before: HarnessSession): HarnessSession {
        val next = token(before.origin, buildJsonObject {
            put("grant_type", "refresh_token")
            put("refresh_token", before.refresh)
        })
        if (next.owner != before.owner || next.sessionId != before.sessionId) throw HarnessFailure(HarnessIssue.Expired)
        return next
    }

    private suspend fun token(origin: String, body: JsonObject): HarnessSession {
        val start = now()
        val result = request(origin, "/token", body = body)
        if (result.string("token_type") != "Bearer") invalid()
        val user = result.obj("user") ?: invalid()
        val tenant = result.obj("tenant") ?: invalid()
        fun expiry(key: String) = start + (result.number(key)?.takeIf { it in 1..315_360_000L } ?: invalid()) * 1000
        return HarnessSession(
            origin, tenant.required("id"), user.required("id"), tenant.required("name"),
            user.string("display_name")?.takeIf { it.isNotBlank() }?.takeWhole(256) ?: user.required("username"),
            result.required("access_token", 32768).also { if (it.any { ch -> ch.code !in 33..126 }) invalid() },
            result.required("refresh_token", 256), expiry("expires_in"), expiry("refresh_expires_in"), result.required("session_id"),
        )
    }

    suspend fun logout(session: HarnessSession) {
        request(session.origin, "/logout", body = buildJsonObject { put("refresh_token", session.refresh) })
    }

    suspend fun models(session: HarnessSession): HarnessCatalogResult {
        val data = request(session.origin, "/models", session.access)
        if (data.string("object") != "list") invalid()
        val items = data["data"] as? JsonArray ?: invalid()
        val entries = items.mapNotNull { item ->
            val entry = item as? JsonObject ?: return@mapNotNull null
            val id = entry.string("id")?.takeIf { it.matches(MODEL) && it.substringAfter(':').toLongOrNull() != null }
                ?: return@mapNotNull null
            val caps = entry.obj("capabilities") ?: return@mapNotNull null
            val responses = caps.bool("responses") == true
            val streaming = caps.bool("streaming") ?: return@mapNotNull null
            val tools = caps.bool("tools") ?: return@mapNotNull null
            val reasoning = caps.bool("reasoning_content") ?: return@mapNotNull null
            val modalities = entry["input_modalities"] as? JsonArray
            val vision = modalities?.contains(JsonPrimitive("image")) ?: (caps.bool("vision") == true)
            val levels = ((entry["supported_reasoning_levels"] ?: entry.obj("reasoning")?.get("efforts")) as? JsonArray)
                ?.mapNotNull { effort ->
                    when (effort) {
                        is JsonObject -> effort.string("effort") ?: effort.string("id")
                        is JsonPrimitive -> effort.contentOrNull
                        else -> null
                    }?.takeIf { it.matches(EFFORT) }
                }?.distinct()?.take(32)
            val route = if (responses) ModelProtocol.Responses else ModelProtocol.ChatCompletions
            val listed = ListedModel(
                id = id, displayName = entry.string("display_name")?.trim()?.takeWhole(128)
                    ?.takeUnless { it.isBlank() || it == id } ?: harnessModelLabel(id),
                toolCalls = tools, vision = vision, reasoning = reasoning || !levels.isNullOrEmpty(), chat = true,
                contextTokens = entry.number("context_window")?.takeIf { it in 1..Int.MAX_VALUE.toLong() }?.toInt(),
                reasoningEfforts = levels, protocols = listOf(route),
                endpoint = ModelEndpoint(route, session.origin + HARNESS_ROOT, "reasoning_content".takeIf { reasoning }),
            )
            HarnessModel(listed, streaming, entry.number("max_output_tokens")?.takeIf { it in 1..Int.MAX_VALUE.toLong() }?.toInt())
        }.distinctBy { it.listed.id }.also { if (items.isNotEmpty() && it.isEmpty()) invalid() }
        return HarnessCatalogResult(entries, data.obj("model_routes")?.let(EnterpriseRoutes::parse))
    }

    private companion object {
        val MODEL = Regex("soyoung:[1-9][0-9]{0,18}")
        val EFFORT = Regex("[A-Za-z0-9_.-]{1,64}")
    }
}
