package com.wangzan101.mika.enterprise

import com.wangzan101.mika.core.model.*
import com.wangzan101.mika.core.model.oauth.Pkce
import com.wangzan101.mika.settings.*
import com.wangzan101.mika.settings.ui.models.SignInBrowser
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.TimeUnit
import javax.crypto.KeyGenerator
import kotlinx.coroutines.*
import kotlinx.coroutines.flow.first
import kotlinx.serialization.json.*
import okhttp3.OkHttpClient
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import org.junit.*
import org.junit.Assert.*
import org.junit.rules.TemporaryFolder

class HarnessAccountTest {
    @get:Rule val tmp = TemporaryFolder()
    private val key = KeyGenerator.getInstance("AES").apply { init(256) }.generateKey()
    private val cipher = AesGcmKeyCipher { key }
    private val server = MockWebServer()
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val base get() = "http://127.0.0.1:${server.port}"
    private val api = HarnessApi(OkHttpClient())
    private val first = Pkce.verifier()
    private val secret = Pkce.verifier()
    private lateinit var vault: HarnessVault
    private lateinit var store: ProviderStore
    private lateinit var account: HarnessAccount

    @Before fun init() {
        server.start()
        vault = HarnessVault(tmp.newFolder(), cipher)
        store = ProviderStore(tmp.newFolder(), cipher)
        account = HarnessAccount(scope, store, vault, api, Dispatchers.Unconfined, origin = base)
        store.enterprise = account
    }

    @After fun close() {
        scope.cancel()
        server.shutdown()
    }

    private fun respond(body: String, code: Int = 200) {
        server.enqueue(MockResponse().setResponseCode(code).setHeader("Content-Type", "application/json").setBody(body))
    }

    private fun next() = requireNotNull(server.takeRequest(4, TimeUnit.SECONDS))
    private fun tokens(access: String = first, user: String = "42") = """
        {"token_type":"Bearer","access_token":"$access","refresh_token":"$secret","expires_in":3600,
        "refresh_expires_in":86400,"session_id":"sid","user":{"id":"$user","username":"employee","display_name":"Test"},
        "tenant":{"id":"5","name":"Test company"}}
    """.trimIndent()
    private fun model(id: String, responses: Boolean = false) = """
        {"id":"soyoung:$id","display_name":"Model $id","context_window":65536,"max_output_tokens":1234,
         "capabilities":{"streaming":true,"tools":true,"vision":true,"responses":$responses,"reasoning_content":false}}
    """.trimIndent()
    private fun catalog(vararg items: String) = """{"object":"list","data":[${items.joinToString(",")}]}"""
    private suspend fun connect() {
        vault.save(HarnessSession(base, "5", "42", "Test company", "Test", first, secret, api.now()+3600000, api.now()+86400000, "sid"))
        account.restore()
        respond(catalog(model("2"), model("3", true)))
        account.refreshModels()
        assertEquals("/api/v1/dsh/models", next().path)
    }

    @Test fun enterpriseVisionFollowsTheSelectedMainWithoutOverwritingAnExplicitOptOut() = runBlocking {
        connect()
        val id = requireNotNull(account.state.value.identity)
        assertEquals(store.configFor(ModelRole.Main)?.id, store.configFor(ModelRole.Vision)?.id)
        val plain = model("2").replace("\"vision\":true", "\"vision\":false")
        respond(catalog(plain, model("3")))
        account.refreshModels()
        assertEquals("1", next().getHeader("X-WanDot-Workspace"))
        assertEquals("soyoung:2", store.configFor(ModelRole.Main)?.model)
        assertEquals("soyoung:3", store.configFor(ModelRole.Vision)?.model)
        account.chooseMain(id, "soyoung:3").join()
        assertEquals(store.configFor(ModelRole.Main)?.id, store.configFor(ModelRole.Vision)?.id)
        assertTrue(store.choose(ModelRole.Vision, RoleChoice.Off))
        respond(catalog(model("3"), plain))
        account.refreshModels()
        next()
        assertNull(store.configFor(ModelRole.Vision))
        assertEquals(false, store.roles.value.enterpriseVisionAuto)
    }

    @Test fun speechAndMediaUseBoundRoutesAndTheOriginalRequestId() = runBlocking {
        connect()
        val identity = account.state.value.identity!!
        val extra = """"model_routes":{"version":1,"revision":"r","routes":[
            {"role":"asr","kind":"tool","routeId":"asr","enabled":true},
            {"role":"tts","kind":"tool","routeId":"tts","enabled":false},
            {"role":"image_gen","kind":"job","routeId":"image_gen","enabled":true}]},"""
        respond(catalog(model("2")).replaceFirst("{", "{" + extra))
        account.refreshModels()
        next()
        assertTrue(account.state.value.offers("asr"))
        assertFalse(account.state.value.offers("tts"))
        respond("""{"text":"sample","duration_ms":20}""")
        assertEquals("sample", account.transcribe(identity, byteArrayOf(1, 2, 3)))
        val upload = next()
        assertEquals("/api/v1/dsh/ai-tools/asr", upload.path)
        assertEquals("application/octet-stream", upload.getHeader("Content-Type"))
        val job = MediaReceipt("image_gen", java.util.UUID.randomUUID().toString(), "unknown")
        assertEquals(job, MediaReceipt.read(job.encode()))
        respond("""{"requestId":"${job.id}","status":"queued"}""")
        val (queued, link) = account.media(identity, job, "create", "demo")
        assertEquals("queued", queued.status)
        assertNull(link)
        assertEquals("/api/v1/dsh/media-jobs", next().path)
        respond("""{"requestId":"${job.id}","status":"done"}""")
        assertTrue(account.media(identity, job, "status").first.terminal)
        val body = next().body.readUtf8()
        assertFalse("prompt" in body)
        assertTrue(job.id in body)
    }

    @Test fun mobileReturnWorksWithoutLoopbackAndCannotExchangeTwice() = runBlocking {
        account.restore()
        respond("""{"enabled":true,"client_id":"dsh-desktop","contract_version":"0.5.0"}""")
        respond("""{"auth_id":"id","authorize_url":"$base/desktop-login?auth_id=id","expires_in":30}""")
        respond(tokens())
        respond(catalog(model("1")))
        val opened = CompletableDeferred<String>()
        account.start(object : SignInBrowser {
            override fun open(url: String) { opened.complete(url) }
            override fun returnToApp() = Unit
            override fun page(failure: String?) = "ok"
        }, "failed")
        assertTrue(withTimeout(5000) { opened.await() }.endsWith("#wandot-ios"))
        next()
        val request = Json.parseToJsonElement(next().body.readUtf8()).jsonObject
        val state = request.required("state")
        val ticket = Pkce.verifier()
        val reply = "soyoung://login#auth_id=id&identity_ticket=$ticket&state=$state"
        for (invalid in listOf(reply.replace("id=id", "id=old"), reply + "&state=$state", reply.replace(state, "wrong"),
            reply.replace("login#", "login?"), reply.replace(ticket, "%zz"), reply.replace(ticket, ""), reply.replace("login#", "login/path#"))) {
            assertFalse(account.receiveBrowserReturn(invalid))
        }
        assertTrue(account.receiveBrowserReturn(reply))
        account.receiveBrowserReturn(reply)
        val exchange = Json.parseToJsonElement(next().body.readUtf8()).jsonObject
        assertTrue(exchange.required("identity_ticket") == ticket)
        assertEquals(request.required("code_challenge"), Pkce.challenge(exchange.required("code_verifier")))
        withTimeout(5000) { account.state.first { it.catalogReady } }
        assertTrue(account.receiveBrowserReturn(reply))
        assertEquals("/api/v1/dsh/models", next().path)
        assertEquals(4, server.requestCount)
    }

    @Test fun browserAuthorizationChecksStateAndSavesOnlyEncryptedCredentials() = runBlocking {
        account.restore()
        respond("""{"enabled":true,"client_id":"dsh-desktop","contract_version":"0.5.0"}""")
        respond("""{"auth_id":"id","authorize_url":"$base/desktop-login?auth_id=id","expires_in":30}""")
        respond(tokens())
        respond(catalog(model("1")))
        val loginPage = CompletableDeferred<String>()
        val ticket = Pkce.verifier()
        account.start(object : SignInBrowser {
            override fun open(url: String) { loginPage.complete(url) }
            override fun returnToApp() = Unit
            override fun page(failure: String?) = failure ?: "ok"
        }, "failed")
        assertEquals("$base/desktop-login?auth_id=id#wandot-ios", withTimeout(5000) { loginPage.await() })
        assertEquals("/api/v1/dsh/config", next().path)
        val start = Json.parseToJsonElement(next().body.readUtf8()).jsonObject
        val callback = start.required("redirect_uri")
        assertTrue(callback.startsWith("http://127.0.0.1:") && callback.endsWith("/dsh/callback"))
        val state = start.required("state")
        fun hit(query: String): Int {
            val c = URL("$callback?auth_id=id&identity_ticket=$ticket&$query").openConnection() as HttpURLConnection
            c.readTimeout = 4000
            return try { c.responseCode } finally { c.disconnect() }
        }
        assertEquals(400, hit("state=wrong"))
        assertEquals(400, hit("state=wrong&state=$state"))
        assertEquals(200, hit("state=$state"))
        val token = Json.parseToJsonElement(next().body.readUtf8()).jsonObject
        assertEquals(start.required("code_challenge"), Pkce.challenge(token.required("code_verifier")))
        assertTrue(token.string("identity_ticket") == ticket)
        withTimeout(5000) { account.state.first { it.catalogReady } }
        assertEquals("soyoung:1", store.configFor(ModelRole.Main)?.model)
        assertTrue(vault.load()?.access == first)
        assertFalse(tmp.root.walkTopDown().filter { it.isFile }.any { f -> f.readText().let { it.contains(first) || it.contains(secret) } })
        assertFalse(account.state.value.toString().contains(secret))
    }

    @Test fun enterpriseRouteNeverLeaksKeysOrOverwritesAPersonalDefault() = runBlocking {
        val custom = store.connect("Personal", ProviderConfig.Kind.OpenAiCompat, "https://example.test", null, emptyList())
        assertTrue(store.use(ModelRole.Main, custom.id, "personal", Capabilities(true, false, 64000, false)))
        connect()
        val id = requireNotNull(account.state.value.identity)
        assertEquals(id.providerId, store.providers.value.first().id)
        assertEquals("SoYoung Harness", store.providers.value.first().name)
        assertEquals("WanDot #2", harnessModelLabel("soyoung:2"))
        assertEquals(custom.id, store.configFor(ModelRole.Main)?.providerId)
        assertTrue(store.providerKeys(id.providerId).isEmpty())
        assertFalse(store.provider(id.providerId)!!.canEditBaseUrl)
        account.chooseMain(id, "soyoung:2").join()
        val adapter = store.primaryModelFor(ModelRole.Main)!!
        respond("""{"choices":[{"message":{"role":"assistant","content":"Hello"},"finish_reason":"stop"}]}""")
        val message = Message(Role.User, listOf(Part.Text("test")), Author.User)
        assertEquals("Hello", adapter.complete("system", listOf(message), emptyList()).parts.filterIsInstance<Part.Text>().single().text)
        val call = next()
        assertEquals("/api/v1/dsh/chat/completions", call.path)
        assertTrue(call.getHeader("Authorization") == "Bearer $first")
        val request = Json.parseToJsonElement(call.body.readUtf8()).jsonObject
        assertEquals(1234L, request.number("max_tokens"))
        assertEquals("soyoung:2", request.string("model"))
        respond(catalog(model("3", true)))
        account.refreshModels()
        next()
        assertEquals("soyoung:3", store.configFor(ModelRole.Main)?.model)
        respond("{}", 204)
        account.signOut().join()
        assertNull(vault.load())
        assertEquals(listOf(custom.id), store.providers.value.map { it.id })
        assertTrue(runCatching { adapter.complete("", listOf(message), emptyList()) }.exceptionOrNull() is ModelError.SignInExpired)
    }

    @Test fun refreshRechecksEnterpriseToolsAndImageInputBeforeSwitchingMain() = runBlocking {
        connect()
        val id = requireNotNull(account.state.value.identity)
        assertEquals("soyoung:2", store.configFor(ModelRole.Main)?.model)
        val noTools = model("2").replace("\"tools\":true", "\"tools\":false")
        val textOnly = model("3", true).replace("\"capabilities\":", "\"input_modalities\":[\"text\"],\"capabilities\":")
        respond(catalog(noTools, textOnly))
        account.refreshModels()
        next()
        val fallback = requireNotNull(store.configFor(ModelRole.Main))
        assertEquals("soyoung:3", fallback.model)
        assertTrue(fallback.capabilities.toolCalls)
        assertFalse(fallback.capabilities.vision)
        account.chooseMain(id, "soyoung:2").join()
        assertEquals(fallback.id, store.configFor(ModelRole.Main)?.id)
        respond(catalog(model("2"), model("3", true)))
        account.refreshModels()
        next()
        assertEquals(fallback.id, store.configFor(ModelRole.Main)?.id)
        assertTrue(requireNotNull(store.configFor(ModelRole.Main)).capabilities.vision)
        account.chooseMain(id, "soyoung:2").join()
        assertEquals("soyoung:2", store.configFor(ModelRole.Main)?.model)
    }

    @Test fun twoConcurrentRejectionsRefreshOnceAndTheOldSessionCannotAccessAnotherAccount() = runBlocking {
        connect()
        val id = account.state.value.identity!!
        val rotated = Pkce.verifier()
        respond(tokens(rotated))
        val results = List(2) {
            async {
                account.authorized(id) { current ->
                    if (current.access == first) throw HarnessFailure(HarnessIssue.Expired, 401)
                    current.access == rotated
                }
            }
        }.awaitAll()
        assertTrue(results.all { it })
        assertEquals("/api/v1/dsh/token", next().path)
        assertEquals(2, server.requestCount)
        assertTrue(vault.load()?.access == rotated)
        respond(tokens(Pkce.verifier(), user = "999"))
        runCatching { account.authorized(id) { throw HarnessFailure(HarnessIssue.Expired, 401) } }
        assertNull(account.state.value.identity)
        assertNull(vault.load())
    }

    @Test fun logoutIsSafeToRetryWithoutRestoringLocalCredentials() = runBlocking {
        connect()
        server.enqueue(MockResponse().setSocketPolicy(okhttp3.mockwebserver.SocketPolicy.DISCONNECT_AFTER_REQUEST))
        server.enqueue(MockResponse().setResponseCode(204))
        account.signOut().join()
        assertNull(vault.load())
        assertNull(account.state.value.identity)
        assertNull(account.state.value.issue)
        repeat(2) {
            val request = next()
            assertEquals("/api/v1/dsh/logout", request.path)
            assertTrue(Json.parseToJsonElement(request.body.readUtf8()).jsonObject.string("refresh_token") == secret)
        }
    }

    @Test fun serverLogoutFailureIsVisibleAndDoesNotKeepAnActiveProvider() = runBlocking {
        connect()
        respond("{}", 503)
        account.signOut().join()
        assertEquals(HarnessIssue.LogoutUnconfirmed, account.state.value.issue)
        assertTrue(store.providers.value.none { it.isHarness })
        assertNull(vault.load())
    }

    @Test fun enterpriseLoginStaysOnTheBuildOrigin() {
        val test = "https://harness.sy.soyoung.com"
        val prod = "https://harness.soyoung.com"
        val old = "https://harness-test.sy.soyoung.com"
        val path = "/desktop-login?auth_id=id"
        for (build in listOf("debug", "perf", "logs", "test")) assertEquals(test, harnessOrigin(build))
        assertEquals(prod, harnessOrigin("release"))
        assertEquals(test + path, loginPage(test, "id", old + path))
        assertEquals(prod + path, loginPage(prod, "id", prod + path))
        for (bad in listOf(prod + path, old + path + "&auth_id=id", old + path + "#x", old + path + "x",
            old + ".invalid" + path, old + "/other?auth_id=id")) {
            assertTrue(runCatching { loginPage(test, "id", bad) }.exceptionOrNull() is HarnessFailure)
        }
        assertTrue(runCatching { loginPage(prod, "id", old + path) }.exceptionOrNull() is HarnessFailure)
    }

    @Test fun restoringAnotherEnvironmentDoesNotUseItsSession() = runBlocking {
        vault.save(HarnessSession(harnessOrigin("release"), "5", "42", "Test", "Test", first, secret,
            api.now()+3600000, api.now()+86400000, "sid"))
        account.restore()
        assertNull(account.state.value.identity)
        assertEquals(0, server.requestCount)
    }

    @Test fun rejectsUnsafeOriginOrOffOriginLogin() = runBlocking {
        for (url in listOf("http://example.test","https://a@host","https://host/path","https://host?token=1","https://host/#x",base)) {
            assertTrue(runCatching { canonicalOrigin(url, false) }.isFailure)
        }
        respond("""{"enabled":true,"client_id":"dsh-desktop","contract_version":"0.5.0"}""")
        respond("""{"auth_id":"id","authorize_url":"https://other.test/desktop-login?auth_id=id","expires_in":30}""")
        assertTrue(runCatching { api.authorize(base, "http://127.0.0.1:9090/dsh/callback", Pkce.verifier(), Pkce.verifier()) }
            .exceptionOrNull() is HarnessFailure)
    }
}
