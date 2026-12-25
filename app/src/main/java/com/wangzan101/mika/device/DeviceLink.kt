package com.wangzan101.mika.device

import com.wangzan101.mika.core.model.takeWhole
import android.annotation.SuppressLint
import android.content.Context
import android.content.Intent
import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import android.os.Build
import android.os.SystemClock
import com.wangzan101.mika.enterprise.HarnessAccount
import com.wangzan101.mika.enterprise.HarnessIdentity
import java.net.Inet4Address
import java.net.Proxy
import java.security.SecureRandom
import java.security.cert.CertificateException
import java.security.cert.X509Certificate
import java.util.UUID
import java.util.concurrent.TimeUnit
import javax.net.ssl.SSLContext
import javax.net.ssl.X509TrustManager
import kotlinx.coroutines.*
import kotlinx.coroutines.flow.*
import kotlinx.serialization.json.*
import okhttp3.*
import okio.ByteString.Companion.toByteString

/**
 * The self-signed LAN peer advertises the SHA-256 of its entire leaf certificate, not a CA or SPKI.
 * Only this exact, currently valid leaf can authenticate the server. The cloud client keeps system trust.
 */
@SuppressLint("CustomX509TrustManager")
internal class DesktopCertificateTrust(private val pin: String) : X509TrustManager {
    override fun getAcceptedIssuers(): Array<X509Certificate> = emptyArray()

    override fun checkClientTrusted(chain: Array<X509Certificate>, authType: String) {
        throw CertificateException("Client certificates are not supported")
    }

    override fun checkServerTrusted(chain: Array<X509Certificate>, authType: String) {
        val leaf = chain.firstOrNull() ?: throw CertificateException("Missing desktop certificate")
        leaf.checkValidity()
        if (digest(leaf.encoded) != pin) throw CertificateException("Desktop certificate mismatch")
    }
}

internal class DeviceLink(
    private val context: Context,
    private val account: HarnessAccount,
    private val scope: CoroutineScope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate),
) {
    private val trust = TrustedDesktop(context)
    private val trustScope get() = identity?.let { it.origin + ":" + it.owner } ?: "guest"
    private var pendingTrust: JsonObject? = null
    private var reconnect: JsonObject? = null
    private var taskOwner = ""
    private var autoResume = false
    val trustRequested = MutableStateFlow(false)
    val trusted = MutableStateFlow(false)
    val trustFailed = MutableStateFlow(false)
    private val peerChannel = DevicePeer(context, scope)
    val peerDirect = peerChannel.direct
    val desktopModels = DesktopModels(scope)
    private val client = OkHttpClient.Builder().connectTimeout(4, TimeUnit.SECONDS).pingInterval(8, TimeUnit.SECONDS)
        .followRedirects(false).followSslRedirects(false).retryOnConnectionFailure(false).build()
    private var identity: HarnessIdentity? = null
    private var id = newId()
    private var relay: WebSocket? = null
    @Volatile private var local: WebSocket? = null
    private var relayJob: Job? = null
    private var changedAt = 0L
    private var lastCheck = 0L
    private var lastDirect = 0L
    private var retryAt = 0L
    private var attempt = 0
    private var live = false
    private var enabled = false
    private var discovered = mutableMapOf<String, DesktopAddress>()
    val desktops = MutableStateFlow<Map<String, DesktopAddress>>(emptyMap())
    val session = MutableStateFlow<DeviceSession?>(null)
    val direct = MutableStateFlow(false)
    val cloud = MutableStateFlow(false)
    val outbox = PhoneOutbox()
    val taskAccess = MutableStateFlow(false)
    val rememberedTasks = MutableStateFlow(false)
    private val preferences = context.getSharedPreferences("wandot-device-access", Context.MODE_PRIVATE)
    private var restored = false
    private var pendingResume = false
    private fun grantKey(peer: DeviceSession) = DesktopTaskGrant.key(trustScope, identity?.sessionId, peer.pin, taskOwner)

    fun rememberTasks(value: Boolean) {
        val peer = session.value ?: return
        val key = grantKey(peer)
        if (value && (!trusted.value || !direct.value || !peer.connected || !taskAccess.value || key == null)) return
        val update = preferences.edit().putString("tasks:" + peer.pin, if (value) key else null)
        if (value) update.putString("resume", digest(requireNotNull(identity).sessionId.toByteArray()))
            .putBoolean("remote", remoteAccess.value)
        else if (preferences.all.keys.none { it.startsWith("tasks:") && it != "tasks:" + peer.pin }) update.remove("resume")
        val saved = update.commit()
        rememberedTasks.value = saved && value
        if (!saved) {
            trustFailed.value = true
            trust.forget(trustScope, peer.pin)
            trusted.value = false
        }
        if (!value || !saved) setTaskAccess(false)
    }

    private fun restoreTasks(peer: DeviceSession) {
        if (!pendingResume || !peer.connected) return
        pendingResume = false
        val saved = preferences.getString("tasks:" + peer.pin, null)
        if (!DesktopTaskGrant.restore(saved, grantKey(peer), trusted.value, direct.value, peer.connected)) return
        setTaskAccess(true)
        restored = true
        rememberedTasks.value = true
    }
    private var channel: PairedTaskChannel? = null
    private var grant = 0L
    private var requests = 0
    fun allowTasks(enabled: Boolean) {
        if (!enabled && session.value?.let { preferences.contains("tasks:" + it.pin) } == true) {
            rememberTasks(false)
        } else setTaskAccess(enabled)
    }
    private fun setTaskAccess(enabled: Boolean) {
        restored = false
        grant++
        channel?.close()
        channel = null
        taskAccess.value = enabled && session.value?.connected == true
        if (taskAccess.value) {
            channel = PairedTaskChannel(context.applicationContext as com.wangzan101.mika.IYoungApp, taskOwner, scope) { source ->
                if (source === channel && taskAccess.value && account.state.value.identity == identity) {
                    val hint = packet("desk.changed", "grant_id" to source.grant, "revision" to source.revision.toString())
                    if (direct.value) local?.send(hint.toString()) else peerChannel.hint(hint)
                }
            }
        } else outbox.clear()
        if (direct.value) local?.send(capabilities().toString())
    }
    private fun capabilities() = buildJsonObject {
        put("type", "desk.access"); put("tasks", taskAccess.value.toString()); put("rtc", "1")
        put("workspaceVersion", 1)
        put("platform", "android")
        put("localMirror", "display")
        channel?.let {
            put("taskView", direct.value)
            put("taskInput", direct.value)
            put("foreground", true)
            put("taskInteractionV1", "1"); put("originBindingV1", "1"); put("grant_id", it.grant)
            put("revision", it.revision.toString())
        }
    }
    val workspaceView = MutableStateFlow<TaskViewSource?>(null)
    val sharing = MutableStateFlow(false)
    val failed = MutableStateFlow(false)
    val signedIn = MutableStateFlow(false)
    val active = MutableStateFlow(false)
    val remoteAccess = MutableStateFlow(true)
    val directory = AccountDiscovery(context, account)
    internal val relayId: String get() = id
    private fun newId() = "wdp_" + UUID.randomUUID().toString().replace("-", "")
    private fun now() = SystemClock.elapsedRealtime()

    init {
        scope.launch {
            // An initial busy state carries no identity until the account vault has been read.
            account.state.filter { !it.busy || it.identity != null }.map { it.identity }.distinctUntilChanged().collect { next ->
                val previous = identity
                if (next?.sessionId == previous?.sessionId && next?.owner == previous?.owner && next?.origin == previous?.origin) {
                    if (next == null && preferences.contains("resume")) clearTaskGrants()
                    identity = next
                    return@collect
                }
                val resume = previous == null && next != null &&
                    preferences.getString("resume", null) == digest(next.sessionId.toByteArray())
                stopConnections()
                if (!resume) clearTaskGrants()
                identity = next
                directory.reset(next)
                id = newId()
                signedIn.value = next != null
                if (resume) {
                    remoteAccess.value = preferences.getBoolean("remote", false)
                    enable()
                }
            }
        }
        scope.launch {
            while (isActive) {
                delay(1500)
                val peer = session.value ?: continue
                if ((!peer.connected && now() - changedAt > 120000) || (peer.connected && now() - lastCheck > 45000)) {
                    disconnect(); continue
                }
                if (direct.value && now() - lastDirect > 9500) lostLocal()
                if (local == null && peer.accepted && now() >= retryAt && peer.addresses.isNotEmpty()) {
                    connect(peer.addresses[attempt++ % peer.addresses.size])
                }
            }
        }
    }

    fun enable() {
        if (enabled) return
        autoResume = true; enabled = true; active.value = true; failed.value = false
        discover()
        if (!remoteAccess.value) return
        val login = identity ?: return
        relayJob = scope.launch {
            while (isActive && identity == login) {
                try {
                    val secret = ByteArray(32).also { SecureRandom().nextBytes(it) }.toByteString().hex()
                    val device = id
                    val body = buildJsonObject {
                        put("desktopId", device); put("attachSecret", secret); put("displayName", "WanDot · " + Build.MODEL.takeWhole(70))
                    }
                    val ids = account.authorized(login) { s ->
                        val response = account.api.request(s.origin, "/mobile/bind", s.access, body)
                        check(response["ok"] == JsonPrimitive(true))
                        s.tenant to s.user
                    }
                    ensureActive()
                    val target = login.origin.replaceFirst("https://", "wss://").replaceFirst("http://", "ws://") + "/api/v1/dsh/mobile/attach"
                    val socket = client.newWebSocket(Request.Builder().url(target).build(), listener(null, ids, secret))
                    relay = socket
                    while (isActive && relay === socket) {
                        delay(15000)
                        if (relay === socket && !socket.send(packet("ping").toString())) break
                    }
                    socket.cancel()
                } catch (e: CancellationException) { throw e }
                catch (_: Exception) { failed.value = true }
                cloud.value = false
                delay(4000)
            }
        }
    }

    fun allowRemote(value: Boolean) {
        if (remoteAccess.value == value) return
        val restart = enabled
        if (restart) stopConnections()
        if (!value) directory.visibility(false)
        remoteAccess.value = value
        if (restart) enable()
        preferences.edit().putBoolean("remote", value).apply()
    }

    fun disable() {
        directory.visibility(false)
        // Turning off device connections revokes remembered task authority as well as the live socket.
        stopConnections()
        clearTaskGrants()
    }

    private fun clearTaskGrants() {
        // Report a failed durable revocation even after the live channel has closed.
        if (!preferences.edit().clear().commit()) trustFailed.value = true
    }

    /** Stop the process-owned transport without changing the user's explicit reconnect preference. */
    internal fun stopConnections() {
        rememberedTasks.value = false
        val previous = identity; val device = id
        disconnect()
        if (enabled && remoteAccess.value && previous != null && account.state.value.identity == previous) {
            scope.launch {
                try {
                    account.authorized(previous) { s -> account.api.request(s.origin, "/mobile/unbind", s.access, buildJsonObject { put("desktopId", device) }) }
                } catch (e: CancellationException) { throw e } catch (_: Exception) { /* The server expires socket presence. */ }
            }
            id = newId()
        }
        enabled = false; active.value = false
        relayJob?.cancel(); relayJob = null; relay?.cancel(); relay = null; cloud.value = false
        discovery?.let { runCatching { manager.stopServiceDiscovery(it) } }; discovery = null
        discovered.clear(); desktops.value = emptyMap()
    }

    fun connect(address: DesktopAddress) {
        if (!enabled || local != null) return
        if (session.value?.pin?.let { it != address.pin } == true) return
        failed.value = false
        val trust = DesktopCertificateTrust(address.pin)
        val ssl = SSLContext.getInstance("TLS").apply { init(null, arrayOf(trust), null) }
        val lan = client.newBuilder().proxy(Proxy.NO_PROXY).sslSocketFactory(ssl.socketFactory, trust)
            .hostnameVerifier { host, connection -> host == address.host && digest(connection.peerCertificates.first().encoded) == address.pin }
            .build()
        desktopModels.connected(lan, address)
        local = lan.newWebSocket(Request.Builder().url("wss://${address.host}:${address.port}/wandot").build(), listener(address))
    }

    private fun listener(address: DesktopAddress?, ids: Pair<String,String>? = null, secret: String = "") = object : WebSocketListener() {
        private fun current(ws: WebSocket) = enabled && account.state.value.identity == identity && (if (address != null) local else relay) === ws
        override fun onOpen(webSocket: WebSocket, response: Response) {
            scope.launch {
                if (!current(webSocket)) { webSocket.cancel(); return@launch }
                if (address == null) {
                    cloud.value = webSocket.send(packet("attach", "desktopId" to id, "attachSecret" to secret).toString())
                    failed.value = false
                } else {
                    val saved = if (session.value == null) trust.read(trustScope, address.pin) else null
                    reconnect = saved
                    webSocket.send(packet("hello", "id" to id, "name" to Build.MODEL, "ticket" to session.value?.ticket.orEmpty(),
                        "resume" to saved?.field("secret").orEmpty()).toString())
                }
            }
        }
        override fun onMessage(webSocket: WebSocket, text: String) {
            if (text.length > 65536) { webSocket.cancel(); return }
            scope.launch {
                if (!current(webSocket)) return@launch
                val frame = runCatching { Json.parseToJsonElement(text) as? JsonObject }.getOrNull() ?: return@launch
                if (address != null) {
                    val reply = handle(frame, address)
                    if (reply.field("type") !in listOf("active", "waiting", "disconnected")) webSocket.send(reply.toString())
                    return@launch
                }
                val headers = frame["headers"] as? JsonObject ?: return@launch
                if (frame.field("type") != "request" || frame.field("method") != "POST" || frame.field("path") != "/api/v1/rpc" ||
                    headers.field("x-dsh-tenant-id") != ids?.first || headers.field("x-dsh-user-id") != ids?.second) return@launch
                val rpc = runCatching { Json.parseToJsonElement(frame.field("body")).jsonObject }.getOrNull()
                val payload = rpc?.get("payload") as? JsonObject
                val result = if (rpc?.field("method") == "wandot.device.v1" && payload != null) handle(payload, null) else packet("denied")
                webSocket.send(buildJsonObject {
                    put("type", "response"); put("id", frame.field("id")); put("status", 200); put("body", result.toString())
                }.toString())
            }
        }
        override fun onClosing(webSocket: WebSocket, code: Int, reason: String) { webSocket.close(1000, null); ended(webSocket) }
        override fun onFailure(webSocket: WebSocket, t: Throwable, response: Response?) { ended(webSocket) }
        private fun ended(ws: WebSocket) {
            scope.launch {
                if (!current(ws)) return@launch
                if (address == null) {
                    relay = null; cloud.value = false; failed.value = true
                    if (!direct.value && !peerDirect.value) channel?.releaseAll()
                }
                else { lostLocal(); if (session.value == null) failed.value = true }
            }
        }
    }

    private suspend fun handle(frame: JsonObject, address: DesktopAddress?): JsonObject {
        val old = session.value
        if (address != null) lastDirect = now()
        if (frame.field("type") == "offer") {
            val offer = DeviceSession.offer(frame, address) ?: return packet("denied")
            if (old != null && (offer.ticket != old.ticket || offer.pin != old.pin)) return packet("busy")
            if (old == null) {
                val saved = reconnect?.takeIf { address != null && frame["resumed"] == JsonPrimitive(true) }
                if (address != null && reconnect != null && saved == null) {
                    val grantRemoved = preferences.edit().remove("tasks:" + address.pin).commit()
                    val trustRemoved = trust.forget(trustScope, address.pin)
                    trustFailed.value = !grantRemoved || !trustRemoved
                }
                reconnect = null
                changedAt = now(); autoResume = false
                pendingResume = saved != null
                trusted.value = saved != null
                taskOwner = saved?.field("owner") ?: digest(offer.ticket.toByteArray())
                val invited = address == null && directory.accepted(frame)
                session.value = offer.copy(accepted = saved != null || invited)
            }
            if (address != null) { live = true; peerChannel.close() }
            lastCheck = now()
            direct.value = live && old?.connected == true
            return packet(if (session.value?.accepted == true) "accepted" else "waiting")
        }
        if (old == null || (address != null && !live)) return packet("denied")
        if (address == null && old.ticket != frame.field("ticket")) return packet("denied")
        if (address == null && old.connected && !live && remoteAccess.value && frame.field("type") == "desk.offer") {
            val answer = peerChannel.answer(frame.field("sdp")) { message ->
                if (session.value?.ticket != old.ticket || !enabled || !remoteAccess.value || live) packet("denied")
                else handle(JsonObject(message + ("ticket" to JsonPrimitive(old.ticket))), null)
            } ?: return capabilities()
            return packet("desk.answer", "id" to frame.field("id"), "sdp" to answer)
        }
        if (address != null && old.connected) when (frame.field("type")) {
            "desk.remember" -> {
                val secret = frame.field("secret")
                if (secret.matches(Regex("[0-9a-f]{64}"))) {
                    pendingTrust = packet("trust", "secret" to secret, "owner" to taskOwner)
                    trustRequested.value = true; trustFailed.value = false
                }
                return capabilities()
            }
            "desk.saved" -> {
                val stored = !trustRequested.value && pendingTrust?.let { trust.save(trustScope, old.pin, it) } == true
                pendingTrust = null; trustRequested.value = false; trusted.value = stored; trustFailed.value = !stored
                if (!stored) return packet("desk.forget")
                return capabilities()
            }
            "desk.forget" -> { forgetDesktop(false); return capabilities() }
        }
        if (address != null && old.connected && frame.field("type") == "desk.models") {
            desktopModels.update(frame)
            return capabilities()
        }
        if (old.connected && frame.field("type") == "check") channel?.heartbeat(frame)
        if (frame.field("type") == "desk.request") {
            if (!old.connected || !taskAccess.value || requests >= 4) return capabilities()
            if (frame.field("path").startsWith("phone/")) return outbox.respond(frame)
            val currentGrant = grant
            val current = channel ?: return packet("denied")
            requests++
            try {
                val budget = when {
                    address != null -> 1000L
                    peerDirect.value -> 2000L
                    else -> 5000L
                }
                val result = current.request(frame, budget, address != null)
                if (grant != currentGrant || session.value?.ticket != old.ticket) return packet("denied")
                return if (frame.field("path") == "tasks" && frame["body"] == null && !frame.field("query").contains("before="))
                    outbox.include(result) else result
            } finally { requests-- }
        }
        val (next, reply) = old.exchange(frame, address != null)
        if (next == null) disconnect() else {
            lastCheck = now(); session.value = next; direct.value = live && next.connected
            if (directory.granted(next)) setTaskAccess(true) else restoreTasks(next)
        }
        if (reply.field("type") == "active" && next?.connected == true) return capabilities()
        return reply
    }

    fun confirmTrust(allow: Boolean) {
        val request = pendingTrust ?: return
        if (!direct.value || !trustRequested.value) return
        trustRequested.value = false
        if (!allow) { pendingTrust = null; local?.send(packet("desk.decline").toString()); return }
        local?.send(packet("desk.trusted", "proof" to digest(request.field("secret").toByteArray())).toString())
    }
    fun forgetDesktop(notify: Boolean = true) {
        val peer = session.value ?: return
        rememberTasks(false)
        if (!trust.forget(trustScope, peer.pin)) { trustFailed.value = true; return }
        pendingTrust = null; trustRequested.value = false; trusted.value = false
        if (notify && direct.value) local?.send(packet("desk.forget").toString())
    }
    fun approve() {
        val old = session.value ?: return
        if (now() - changedAt > 120000) { disconnect(); return }
        session.value = old.copy(accepted = true)
        if (live) local?.send(packet("accepted").toString())
    }
    /** Only the opaque reference travels over the existing pinned, approved LAN socket. */
    fun taskHint(id: String) {
        if (direct.value && session.value?.connected == true && id.matches(Regex("[0-9a-f]{32}"))) {
            local?.send(packet("wandot.task.v1", "taskId" to id).toString())
        }
    }
    fun send(text: String) {
        val peer = session.value ?: return
        if (!peer.connected || peer.outbound != null || text.isBlank() || text.length > 4096) return
        val row = DeviceText(UUID.randomUUID().toString(), text.trim(), false)
        session.value = peer.copy(outbound = row, messages = (peer.messages + row).takeLast(50))
        if (direct.value) local?.send(packet("message", "id" to row.id, "text" to row.text).toString())
    }
    fun disconnect() {
        workspaceView.value?.stop()
        directory.clearApproval()
        peerChannel.close()
        restored = false; pendingResume = false; rememberedTasks.value = false
        trusted.value = false; trustFailed.value = false; taskOwner = ""; autoResume = false
        grant++
        channel?.close()
        channel = null
        taskAccess.value = false
        outbox.clear()
        val previous = local
        local = null
        previous?.close(1000, "unpair")
        lostLocal(); session.value = null
    }
    private fun lostLocal() {
        workspaceView.value?.stop()
        channel?.releaseAll()
        pendingResume = false
        if (restored) setTaskAccess(false)
        reconnect = null; pendingTrust = null; trustRequested.value = false
        desktopModels.clear()
        live = false; direct.value = false; stopShare()
        local?.cancel(); local = null; retryAt = now() + 4000
    }
    fun shareFrame(bytes: ByteArray) {
        if (direct.value && sharing.value && bytes.size <= 1024 * 1024) local?.let { if (it.queueSize() < 100000) it.send(bytes.toByteString()) }
    }
    fun stopShare() {
        if (sharing.value) {
            sharing.value = false; local?.send(packet("stopped").toString())
            context.stopService(Intent(context, MirrorService::class.java))
        }
    }

    private val manager get() = context.getSystemService(NsdManager::class.java)
    private var discovery: NsdManager.DiscoveryListener? = null
    @Suppress("DEPRECATION")
    private fun discover() {
        val listener = object : NsdManager.DiscoveryListener {
            override fun onDiscoveryStarted(type: String) = Unit
            override fun onDiscoveryStopped(type: String) = Unit
            override fun onStartDiscoveryFailed(type: String, code: Int) { failed.value = true }
            override fun onStopDiscoveryFailed(type: String, code: Int) = Unit
            override fun onServiceFound(info: NsdServiceInfo) {
                val owner = this
                manager.resolveService(info, object : NsdManager.ResolveListener {
                    override fun onResolveFailed(service: NsdServiceInfo, code: Int) = Unit
                    override fun onServiceResolved(service: NsdServiceInfo) {
                        val host = (service.host as? Inet4Address)?.hostAddress ?: return
                        val pin = service.attributes["pin"]?.decodeToString() ?: return
                        val address = DesktopAddress.parse(host + ":" + service.port + "#" + pin) ?: return
                        scope.launch {
                            if (discovery !== owner) return@launch
                            discovered[info.serviceName] = address; desktops.value = discovered.toMap()
                            if (autoResume && local == null && session.value == null && trust.read(trustScope, address.pin) != null) connect(address)
                        }
                    }
                })
            }
            override fun onServiceLost(info: NsdServiceInfo) { scope.launch { discovered.remove(info.serviceName); desktops.value = discovered.toMap() } }
        }
        discovery = listener
        runCatching { manager.discoverServices("_wandot._tcp.", NsdManager.PROTOCOL_DNS_SD, listener) }.onFailure { failed.value = true }
    }
}
