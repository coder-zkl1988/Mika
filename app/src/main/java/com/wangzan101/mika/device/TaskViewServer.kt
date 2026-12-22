package com.wangzan101.mika.device

import android.content.Context
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import java.io.BufferedInputStream
import java.io.Closeable
import java.net.Inet4Address
import java.net.Socket
import java.security.KeyPairGenerator
import java.security.KeyStore
import java.security.MessageDigest
import java.security.Principal
import java.security.PrivateKey
import java.security.cert.X509Certificate
import java.util.UUID
import javax.net.ssl.*
import kotlinx.coroutines.*
import kotlinx.serialization.json.*

/** A pinned local TLS endpoint, single POST per socket, no filesystem, cookies or redirects. */
internal class TaskViewServer(context: Context, private val gate: TaskViewGate) : Closeable {
    private val network = context.getSystemService(ConnectivityManager::class.java)

    private data class Subnet(val address: java.net.InetAddress, val prefixLength: Int)

    private val route = network.activeNetwork

    // A LAN with no Internet route can still carry a direct connection. Never bind a VPN or
    // cellular address.
    private fun addresses(): List<Subnet> {
        if (route != null) {
            val caps = network.getNetworkCapabilities(route) ?: return emptyList()
            if (
                !caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_VPN) ||
                    (!caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) &&
                        !caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET))
            )
                return emptyList()
            return network.getLinkProperties(route)?.linkAddresses.orEmpty().map {
                Subnet(it.address, it.prefixLength)
            }
        }
        return java.net.NetworkInterface.getNetworkInterfaces()
            ?.toList()
            .orEmpty()
            .filter { it.isUp && it.name.matches(Regex("(?:eth|wlan)[0-9]+")) }
            .flatMap { it.interfaceAddresses }
            .filter { it.address is Inet4Address }
            .map { Subnet(it.address, it.networkPrefixLength.toInt()) }
    }

    private val link =
        addresses().firstOrNull {
            it.address is Inet4Address && it.address.isSiteLocalAddress && it.prefixLength in 8..30
        } ?: error("local address required")
    private val alias = "wandot.window." + UUID.randomUUID()
    private val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
    private val server: SSLServerSocket
    val address: String

    init {
        try {
            val params =
                KeyGenParameterSpec.Builder(
                        alias,
                        KeyProperties.PURPOSE_SIGN or KeyProperties.PURPOSE_VERIFY,
                    )
                    .setDigests(
                        KeyProperties.DIGEST_NONE,
                        KeyProperties.DIGEST_SHA256,
                        KeyProperties.DIGEST_SHA384,
                        KeyProperties.DIGEST_SHA512,
                    )
                    .setKeySize(256)
                    .build()
            KeyPairGenerator.getInstance(KeyProperties.KEY_ALGORITHM_EC, "AndroidKeyStore")
                .apply { initialize(params) }
                .generateKeyPair()
            val cert = store.getCertificate(alias) as X509Certificate
            val key = store.getKey(alias, null) as PrivateKey
            val manager =
                object : X509ExtendedKeyManager() {
                    override fun getServerAliases(kind: String?, issuers: Array<out Principal>?) =
                        if (kind == "EC") arrayOf(alias) else null

                    override fun chooseEngineServerAlias(
                        kind: String?,
                        issuers: Array<out Principal>?,
                        engine: SSLEngine?,
                    ) = getServerAliases(kind, issuers)?.first()

                    override fun chooseServerAlias(
                        kind: String?,
                        issuers: Array<out Principal>?,
                        socket: Socket?,
                    ) = getServerAliases(kind, issuers)?.first()

                    override fun getCertificateChain(name: String?) =
                        if (name == alias) arrayOf(cert) else null

                    override fun getPrivateKey(name: String?) = key.takeIf { name == alias }

                    override fun getClientAliases(
                        kind: String?,
                        issuers: Array<out Principal>?,
                    ): Array<String>? = null

                    override fun chooseClientAlias(
                        kind: Array<out String>?,
                        issuers: Array<out Principal>?,
                        socket: Socket?,
                    ): String? = null
                }
            val ssl = SSLContext.getInstance("TLS").apply { init(arrayOf(manager), null, null) }
            val pin =
                MessageDigest.getInstance("SHA-256").digest(cert.encoded).joinToString("") {
                    "%02x".format(it)
                }
            server =
                ssl.serverSocketFactory.createServerSocket(0, 3, link.address) as SSLServerSocket
            server.enabledProtocols =
                server.supportedProtocols
                    .filter { it in listOf("TLSv1.2", "TLSv1.3") }
                    .toTypedArray()
            address = link.address.hostAddress + ":" + server.localPort + "#" + pin
        } catch (e: Exception) {
            store.deleteEntry(alias)
            throw e
        }
    }

    fun valid() = network.activeNetwork == route && addresses().contains(link)

    suspend fun serve() =
        withContext(Dispatchers.IO) {
            server.soTimeout = 600
            while (isActive && gate.active() && valid()) {
                val socket =
                    try {
                        server.accept()
                    } catch (e: java.net.SocketException) {
                        if (server.isClosed) break else throw e
                    } catch (_: java.net.SocketTimeoutException) {
                        continue
                    }
                socket.use { client ->
                    connected = client
                    if (!gate.active()) return@use
                    try {
                        client.soTimeout = 2500
                        val remote = client.inetAddress
                        require(remote is Inet4Address && remote.isSiteLocalAddress)
                        val a = remote.address
                        val b = link.address.address
                        require(
                            (0 until link.prefixLength).all { bit ->
                                (a[bit / 8].toInt() xor b[bit / 8].toInt()) and
                                    (128 shr (bit % 8)) == 0
                            }
                        )
                        val stream = BufferedInputStream(client.getInputStream())
                        val body = readRequest(stream)
                        val reply = gate.handle(body).toString().toByteArray()
                        client.getOutputStream().apply {
                            write(
                                ("HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nConnection: close\r\nCache-Control: no-store\r\nContent-Length: " +
                                        reply.size +
                                        "\r\n\r\n")
                                    .toByteArray()
                            )
                            write(reply)
                            flush()
                        }
                    } catch (_: Exception) {
                        /* Reject malformed or disconnected peers without revealing a frame. */
                    }
                }
            }
        }

    @Volatile private var connected: Socket? = null

    fun interrupt() {
        runCatching { connected?.close() }
        runCatching { server.close() }
    }

    override fun close() {
        gate.close()
        try {
            server.close()
        } finally {
            store.deleteEntry(alias)
        }
    }

    companion object {
        fun readRequest(stream: BufferedInputStream): JsonObject {
            var remaining = 8192
            fun line(): String = buildString {
                while (true) {
                    require(--remaining > 0)
                    val ch = stream.read()
                    if (ch == 13) {
                        require(stream.read() == 10)
                        break
                    }
                    require(ch in 32..126)
                    append(ch.toChar())
                }
            }
            require(line() == "POST /task-view HTTP/1.1")
            val headers = mutableMapOf<String, String>()
            while (true) {
                val l = line()
                if (l.isEmpty()) break
                val k = l.substringBefore(':').lowercase()
                require(':' in l && k !in headers)
                headers[k] = l.substringAfter(':').trim()
            }
            require(
                "origin" !in headers &&
                    "transfer-encoding" !in headers &&
                    headers["content-type"]?.substringBefore(';') == "application/json"
            )
            val n = headers.getValue("content-length").toInt()
            require(n in 1..4096)
            val data = ByteArray(n)
            java.io.DataInputStream(stream).readFully(data)
            return Json.parseToJsonElement(String(data, Charsets.UTF_8)).jsonObject
        }
    }
}
