package com.wangzan101.mika.enterprise

import com.wangzan101.mika.core.model.ModelError
import com.wangzan101.mika.BuildConfig
import com.wangzan101.mika.core.model.oauth.LoopbackCallback
import com.wangzan101.mika.core.model.oauth.Pkce
import com.wangzan101.mika.core.workspace.AtomicFiles
import com.wangzan101.mika.diag.IYoungLog
import com.wangzan101.mika.settings.KeyCipher
import com.wangzan101.mika.settings.ProviderStore
import com.wangzan101.mika.settings.ui.models.SignInBrowser
import java.io.File
import java.io.IOException
import kotlinx.coroutines.*
import kotlinx.coroutines.flow.*
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.json.Json

internal data class HarnessIdentity(
    val owner: String, val sessionId: String, val name: String, val tenant: String, val origin: String,
) {
    val providerId get() = "$HARNESS_SIGN_IN:$owner"
}

internal data class HarnessState(
    val identity: HarnessIdentity? = null, val busy: Boolean = false,
    val waiting: Boolean = false, val issue: HarnessIssue? = null, val catalogReady: Boolean = false,
    val catalogHttpStatus: Int? = null,
    val routes: EnterpriseRoutes? = null,
)

internal class HarnessVault(private val root: File, private val cipher: KeyCipher) {
    private val file get() = File(root, "account.bin")

    fun load(): HarnessSession? {
        if (!file.exists()) return null
        return Json.decodeFromString(HarnessSession.serializer(), cipher.decrypt(file.readBytes()).decodeToString())
            .also { require(it.origin == canonicalOrigin(it.origin)) }
    }

    fun save(session: HarnessSession) {
        root.mkdirs()
        val data = Json.encodeToString(HarnessSession.serializer(), session)
        check(AtomicFiles.write(file, cipher.encrypt(data.toByteArray()), durable = true))
    }

    fun clear() {
        check(!file.exists() || file.delete())
    }
}

/** A login owns a fresh generation even when reauthorizing the same enterprise user. */
internal class HarnessAccount(
    private val scope: CoroutineScope,
    private val store: ProviderStore,
    private val vault: HarnessVault,
    internal val api: HarnessApi,
    private val ui: CoroutineDispatcher = Dispatchers.Main.immediate,
    private val origin: String = harnessOrigin(BuildConfig.BUILD_TYPE),
) {
    private val mutableState = MutableStateFlow(HarnessState(busy = true))
    val state = mutableState.asStateFlow()
    private val lock = Mutex()
    private val refreshLock = Mutex()
    private val catalogueLock = Mutex()
    @Volatile private var session: HarnessSession? = null
    @Volatile private var login: Job? = null
    private class PendingLogin(val id: String, val state: String, val ticket: CompletableDeferred<String>)
    @Volatile private var pending: PendingLogin? = null
    @Volatile private var completedLoginId: String? = null
    @Volatile private var models: List<HarnessModel> = emptyList()

    private fun HarnessSession.public() = HarnessIdentity(owner, sessionId, displayName, tenantName, origin)
    private fun matching(id: HarnessIdentity): HarnessSession =
        session?.takeIf { it.owner == id.owner && it.sessionId == id.sessionId }
            ?: throw HarnessFailure(HarnessIssue.Expired)

    private fun failure(e: Exception): HarnessIssue = when (e) {
        is HarnessFailure -> e.issue
        is ModelError, is IOException -> HarnessIssue.Offline
        else -> HarnessIssue.Storage
    }

    /** Load only this installation's Keystore-backed session. Never trust a restored provider as a login. */
    suspend fun restore() = withContext(Dispatchers.IO) {
        lock.withLock {
            try {
                val saved = vault.load()?.takeIf { it.origin == origin }
                if (saved != null && saved.refreshUntil <= api.now()) {
                    vault.clear()
                    throw HarnessFailure(HarnessIssue.Expired)
                }
                session = saved
                store.keepHarnessAccount(saved?.providerId)
                mutableState.value = HarnessState(identity = saved?.public())
            } catch (e: Exception) {
                if (e is CancellationException) throw e
                session = null
                store.keepHarnessAccount(null)
                mutableState.value = HarnessState(issue = failure(e))
            }
        }
    }

    @Synchronized
    fun start(browser: SignInBrowser, failedMessage: String) {
        if (login?.isActive == true || state.value.busy || state.value.identity != null) return
        mutableState.value = HarnessState(busy = true)
        login = scope.launch(Dispatchers.IO) {
            val entered = CompletableDeferred<String>()
            try {
                val stateKey = Pkce.verifier()
                val verifier = Pkce.verifier()
                LoopbackCallback.harness().use { listener ->
                    val auth = api.authorize(origin, listener.redirectUri, verifier, stateKey)
                    withTimeoutOrNull(auth.timeoutMs) {
                        pending = PendingLogin(auth.id, stateKey, entered)
                        mutableState.value = HarnessState(busy = true, waiting = true)
                        // The deployed page calls its shared mobile callback mode wandot-ios.
                        // Set it only after HarnessApi has verified the advertised origin, path and auth ID.
                        withContext(ui) { browser.open(auth.url + "#wandot-ios") }
                        val exchanged = CompletableDeferred<Boolean>()
                        val automatic = async {
                            listener.await(auth.timeoutMs, accept = { params ->
                                params["state"] == stateKey && params["auth_id"] == auth.id &&
                                    ((params["identity_ticket"]?.length in 1..256) xor !params["error"].isNullOrEmpty())
                            }) { params ->
                                val ticket = params["identity_ticket"]
                                if (ticket == null || params["error"] != null) {
                                    entered.completeExceptionally(HarnessFailure(HarnessIssue.Denied))
                                    browser.page(failedMessage)
                                } else {
                                    if (entered.complete(ticket) && exchanged.await()) browser.page(null)
                                    else browser.page(failedMessage)
                                }
                            } ?: entered.completeExceptionally(HarnessFailure(HarnessIssue.Timeout))
                        }
                        try {
                            val ticket = entered.await()
                            mutableState.value = HarnessState(busy = true)
                            api.exchange(origin, auth, verifier, ticket).also { result ->
                                lock.withLock {
                                    currentCoroutineContext().ensureActive()
                                    vault.save(result)
                                    session = result
                                    completedLoginId = auth.id
                                    mutableState.value = HarnessState(identity = result.public())
                                }
                                exchanged.complete(true)
                            }
                        } finally {
                            exchanged.complete(false)
                            listener.close()
                            automatic.join()
                        }
                    } ?: throw HarnessFailure(HarnessIssue.Timeout)
                }
                withContext(ui) { browser.returnToApp() }
                refreshModels()
            } catch (e: CancellationException) {
                mutableState.update { if (it.identity == null) HarnessState() else it.copy(busy = false) }
                throw e
            } catch (e: Exception) {
                mutableState.update { it.copy(busy = false, waiting = false, issue = failure(e)) }
            } finally {
                entered.cancel()
                pending = null
            }
        }
    }

    fun submitTicket(ticket: String) {
        val value = ticket.trim()
        if (value.length in 1..256 && value.none(Char::isWhitespace)) pending?.ticket?.complete(value)
    }

    /** The browser and the loopback listener race for the same one-shot PKCE exchange. */
    fun receiveBrowserReturn(link: String): Boolean {
        if (link.length > 1100 || !link.startsWith("soyoung://login#")) return false
        val fragment = link.substringAfter('#')
        if ('#' in fragment || fragment.count { it == '&' } != 2) return false
        val params = try { LoopbackCallback.parseQuery(fragment) } catch (_: IllegalArgumentException) { return false }
        if (params.keys != setOf("auth_id", "state", "identity_ticket")) return false
        val ticket = params.getValue("identity_ticket")
        if (ticket.length !in 1..256 || ticket.any { it.isWhitespace() || it.isISOControl() }) return false
        val request = pending
        // The hidden loopback may already have signed in while Android blocked the background launch.
        if (request == null) return state.value.identity != null && completedLoginId == params["auth_id"]
        if (request.id != params["auth_id"] || request.state != params["state"] || login?.isActive != true) return false
        request.ticket.complete(ticket)
        return true
    }

    fun cancelLogin() {
        if (state.value.identity == null) login?.cancel()
    }

    /** Commit an acknowledged local snapshot only while this exact login still owns the session. */
    internal suspend fun <T> whileCurrent(id: HarnessIdentity, commit: () -> T): T = lock.withLock {
        matching(id)
        commit()
    }

    /** Calls are cancelled at sign-out; an old response may never update a new login. */
    suspend fun <T> authorized(id: HarnessIdentity, send: suspend (HarnessSession) -> T): T = coroutineScope {
        val call = coroutineContext.job
        matching(id)
        val guard = launch(start = CoroutineStart.UNDISPATCHED) {
            state.first { it.identity != id }
            call.cancel(CancellationException("Enterprise account changed"))
        }
        try {
            val first = access(id)
            val value = try {
                send(first)
            } catch (err: Exception) {
                if (err !is ModelError.Auth && (err !is HarnessFailure || err.status != 401)) throw err
                val next = access(id, first.access)
                send(next)
            }
            matching(id)
            value
        } finally {
            guard.cancel()
        }
    }

    /** One refresh per rejected access token, also when several inference and history calls race. */
    private suspend fun access(id: HarnessIdentity, rejected: String? = null): HarnessSession =
        refreshLock.withLock {
            val old = matching(id)
            if (old.refreshUntil <= api.now()) {
                detach(id, HarnessIssue.Expired)
                throw HarnessFailure(HarnessIssue.Expired)
            }
            if (old.access != rejected && old.validUntil > api.now() + 60_000) return@withLock old
            val next = try {
                api.refresh(old)
            } catch (e: HarnessFailure) {
                if (e.issue == HarnessIssue.Expired || e.status in setOf(400, 403)) detach(id, HarnessIssue.Expired)
                throw e
            }
            lock.withLock {
                matching(id)
                vault.save(next)
                session = next
            }
            next
        }

    fun chooseMain(id: HarnessIdentity, modelId: String) = scope.launch(Dispatchers.IO) {
        lock.withLock {
            if (state.value.identity != id) return@withLock
            val entry = model(id, modelId)?.listed?.takeIf { it.toolCalls == true } ?: return@withLock
            val config = store.configs.value.firstOrNull { it.providerId == id.providerId && it.model == entry.id }
                ?: return@withLock
            if (!store.use(com.wangzan101.mika.core.model.ModelRole.Main, id.providerId, modelId, config.capabilities)) {
                mutableState.update { it.copy(issue = HarnessIssue.Storage) }
            }
        }
    }

    fun refresh() = scope.launch(Dispatchers.IO) { refreshModels() }

    suspend fun refreshModels() {
        val id = state.value.identity ?: return
        val joined = !catalogueLock.tryLock()
        if (joined) catalogueLock.lock()
        try {
            if (state.value.identity != id || (joined && state.value.catalogReady)) return
            mutableState.update { if (it.identity == id) it.copy(busy = true, issue = null, catalogHttpStatus = null) else it }
            val result = authorized(id, api::models)
            lock.withLock {
                matching(id)
                store.applyHarnessCatalog(id, result.entries, result.routes)
                models = result.entries
                mutableState.value = HarnessState(identity = id, catalogReady = true, routes = result.routes)
            }
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            val status = (e as? HarnessFailure)?.status?.takeIf { it in 300..599 }
            if (BuildConfig.DEBUG) runCatching {
                IYoungLog.w("WanDotCatalog", "Model refresh: ${failure(e)} HTTP=$status type=${e.javaClass.simpleName}")
            }
            mutableState.update { if (it.identity == id) it.copy(issue = failure(e), catalogHttpStatus = status) else it }
        } finally {
            mutableState.update { if (it.identity == id) it.copy(busy = false) else it }
            catalogueLock.unlock()
        }
    }

    fun model(id: HarnessIdentity, modelId: String): HarnessModel? =
        models.firstOrNull { state.value.identity == id && it.listed.id == modelId }

    fun signOut() = scope.launch(Dispatchers.IO) {
        val id = state.value.identity ?: return@launch
        val old = detach(id, null) ?: return@launch
        try {
            api.logout(old)
        } catch (e: Exception) {
            if (e is CancellationException) throw e
            mutableState.update {
                if (it.identity == null && !it.busy && it.issue == null)
                    it.copy(issue = HarnessIssue.LogoutUnconfirmed) else it
            }
        }
    }

    private suspend fun detach(id: HarnessIdentity, reason: HarnessIssue?): HarnessSession? = lock.withLock {
        if (state.value.identity != id) return@withLock null
        val previous = session
        models = emptyList()
        session = null
        val cleared = runCatching { vault.clear() }.isSuccess
        mutableState.value = HarnessState(issue = if (cleared) reason else HarnessIssue.Storage)
        store.keepHarnessAccount(null)
        previous
    }
}
