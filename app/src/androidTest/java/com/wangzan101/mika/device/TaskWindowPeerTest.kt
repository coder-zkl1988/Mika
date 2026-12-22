package com.wangzan101.mika.device

import android.graphics.Bitmap
import android.os.SystemClock
import android.util.Base64
import androidx.test.platform.app.InstrumentationRegistry
import java.io.ByteArrayOutputStream
import java.net.InetAddress
import java.net.ServerSocket
import java.net.Socket
import java.net.SocketTimeoutException
import kotlinx.coroutines.*
import org.junit.Assume.assumeTrue
import org.junit.Test

/** Optional emulator-only peer. Publishes a synthetic bitmap and never accesses a TaskRun. */
class TaskWindowPeerTest {
    @Test
    fun pinnedViewer() = runBlocking {
        assumeTrue(InstrumentationRegistry.getArguments().getString("syntheticPeer") == "yes")
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val data = ByteArrayOutputStream()
        Bitmap.createBitmap(300, 480, Bitmap.Config.ARGB_8888).apply {
            eraseColor(0xff24b987.toInt())
            compress(Bitmap.CompressFormat.JPEG, 80, data)
            recycle()
        }
        val jpeg = Base64.encodeToString(data.toByteArray(), Base64.NO_WRAP)
        val gate = TaskViewGate { SystemClock.elapsedRealtime() }
        val server = TaskViewServer(context, gate)
        val endpoint = server.address.substringBefore('#')
        val file = context.cacheDir.resolve("synthetic.addr")
        val service = launch(Dispatchers.IO) { server.serve() }
        // Android Emulator NAT cannot directly route incoming test connections to its Wi-Fi IP.
        val bridge =
            launch(Dispatchers.IO) {
                ServerSocket(0, 2, InetAddress.getByName("127.0.0.1")).use { listener ->
                    listener.soTimeout = 400
                    file.writeText(
                        listener.localPort.toString() + "#" + server.address.substringAfter('#')
                    )
                    while (isActive && gate.active()) {
                        val client =
                            try {
                                listener.accept()
                            } catch (_: SocketTimeoutException) {
                                continue
                            }
                        client.use {
                            Socket(
                                    endpoint.substringBefore(':'),
                                    endpoint.substringAfter(':').toInt(),
                                )
                                .use { upstream ->
                                    client.soTimeout = 3500
                                    upstream.soTimeout = 3500
                                    coroutineScope {
                                        val copy = launch {
                                            runCatching {
                                                client
                                                    .getInputStream()
                                                    .copyTo(upstream.getOutputStream())
                                            }
                                        }
                                        runCatching {
                                            upstream
                                                .getInputStream()
                                                .copyTo(client.getOutputStream())
                                        }
                                        client.close()
                                        copy.join()
                                    }
                                }
                        }
                    }
                }
            }
        try {
            withTimeout(120000) {
                while (gate.state().code.isBlank()) delay(50)
                check(gate.state().mode == "waiting")
                gate.confirm(false)
                gate.publish(jpeg)
                while (gate.active()) {
                    delay(220)
                    gate.publish(jpeg)
                }
                check(gate.state().mode == "ended")
            }
        } finally {
            gate.close()
            bridge.cancelAndJoin()
            service.cancelAndJoin()
            server.close()
            file.delete()
        }
        Unit
    }
}
