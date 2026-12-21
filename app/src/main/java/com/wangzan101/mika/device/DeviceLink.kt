package com.wangzan101.mika.device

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

internal class DeviceLink(private val context: Context, private val account: HarnessAccount) {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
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
    val taskAccess = MutableStateFlow(false)
    private var grant = 0L
    private var requests = 0
    fun allowTasks(enabled: Boolean) {
        grant++
        taskAccess.value = enabled && session.value?.connected == true
        if (direct.value) local?.send(capabilities().toString())
    }
    private fun capabilities() = packet("desk.access", "tasks" to taskAccess.value.toString())
    val sharing = MutableStateFlow(false)
    val failed = MutableStateFlow(false)
    val signedIn = MutableStateFlow(false)
    val active = MutableStateFlow(false)
    val remoteAccess = MutableStateFlow(true)
    private fun newId() = "wdp_" + UUID.randomUUID().toString().replace("-", "")
    private fun now() = SystemClock.elapsedRealtime()

    init {
        scope.launch {
            account.state.map { it.identity }.distinctUntilChanged().collect { next ->
                if (next?.sessionId != identity?.sessionId || next?.owner != identity?.owner) {
                    disable()
                    identity = next
                    id = newId()
                    signedIn.value = next != null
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
        enabled = true; active.value = true; failed.value = false
        discover()
        if (!remoteAccess.value) return
        val login = identity ?: return
        relayJob = scope.launch {
            while (isActive && identity == login) {
                try {
                    val secret = ByteArray(32).also { SecureRandom().nextBytes(it) }.toByteString().hex()
                    val device = id
                    val body = buildJsonObject {
                        put("desktopId", device); put("attachSecret", secret); put("displayName", "WanDot · " + Build.MODEL.take(70))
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
        if (restart) disable()
        remoteAccess.value = value
        if (restart) enable()
    }

    fun disable() {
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
        val trust = object : X509TrustManager {
            override fun getAcceptedIssuers(): Array<X509Certificate> = emptyArray()
            override fun checkClientTrusted(chain: Array<X509Certificate>, auth: String) { throw CertificateException() }
            override fun checkServerTrusted(chain: Array<X509Certificate>, auth: String) {
                val leaf = chain.firstOrNull() ?: throw CertificateException()
                leaf.checkValidity()
                if (digest(leaf.encoded) != address.pin) throw CertificateException()
            }
        }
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
                    webSocket.send(packet("hello", "id" to id, "name" to Build.MODEL, "ticket" to session.value?.ticket.orEmpty()).toString())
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
                if (address == null) { relay = null; cloud.value = false; failed.value = true }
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
            if (old == null) { changedAt = now(); session.value = offer }
            if (address != null) live = true
            lastCheck = now()
            direct.value = live && old?.connected == true
            return packet(if (old?.accepted == true) "accepted" else "waiting")
        }
        if (old == null || (address != null && !live)) return packet("denied")
        if (address == null && old.ticket != frame.field("ticket")) return packet("denied")
        if (address != null && old.connected && frame.field("type") == "desk.models") {
            desktopModels.update(frame)
            return capabilities()
        }
        if (frame.field("type") == "desk.request") {
            if (!old.connected || !taskAccess.value || requests >= 4) return capabilities()
            val currentGrant = grant
            requests++
            try {
                val result = withContext(Dispatchers.IO) {
                    (context.applicationContext as com.wangzan101.mika.IYoungApp).mcp.desktopTasks
                        .execute(frame, digest(old.ticket.toByteArray()))
                }
                if (grant != currentGrant || session.value?.ticket != old.ticket) return packet("denied")
                return result
            } finally { requests-- }
        }
        val (next, reply) = old.exchange(frame, address != null)
        if (next == null) disconnect() else {
            lastCheck = now(); session.value = next; direct.value = live && next.connected
        }
        if (reply.field("type") == "active" && next?.connected == true) return capabilities()
        return reply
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
        grant++
        taskAccess.value = false
        val previous = local
        local = null
        previous?.close(1000, "unpair")
        lostLocal(); session.value = null
    }
    private fun lostLocal() {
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
                        scope.launch { if (discovery === owner) { discovered[info.serviceName] = address; desktops.value = discovered.toMap() } }
                    }
                })
            }
            override fun onServiceLost(info: NsdServiceInfo) { scope.launch { discovered.remove(info.serviceName); desktops.value = discovered.toMap() } }
        }
        discovery = listener
        runCatching { manager.discoverServices("_wandot._tcp.", NsdManager.PROTOCOL_DNS_SD, listener) }.onFailure { failed.value = true }
    }
}
