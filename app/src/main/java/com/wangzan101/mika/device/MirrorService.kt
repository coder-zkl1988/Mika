package com.wangzan101.mika.device

import android.app.*
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.Bitmap
import android.graphics.PixelFormat
import android.hardware.display.DisplayManager
import android.hardware.display.VirtualDisplay
import android.media.ImageReader
import android.media.projection.MediaProjection
import android.media.projection.MediaProjectionManager
import android.os.*
import com.wangzan101.mika.IYoungApp
import com.wangzan101.mika.R
import java.io.ByteArrayOutputStream

/** Started only from the system MediaProjection consent activity. No input or audio channel. */
class MirrorService : Service() {
    private val link get() = (application as IYoungApp).deviceLink
    private var capture: MediaProjection? = null
    private var display: VirtualDisplay? = null
    private var reader: ImageReader? = null
    private val thread = HandlerThread("WanDotMirror")
    private val callback = object : MediaProjection.Callback() { override fun onStop() { stopSelf() } }
    override fun onBind(intent: Intent?) = null

    @Suppress("DEPRECATION")
    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val data = intent?.getParcelableExtra<Intent>("grant")
        if (data == null || !link.direct.value || link.session.value?.ticket != intent.getStringExtra("session")) {
            stopSelf(); return START_NOT_STICKY
        }
        if (capture != null) return START_NOT_STICKY
        val channel = "wandot-mirror"
        getSystemService(NotificationManager::class.java).createNotificationChannel(
            NotificationChannel(channel, getString(R.string.device_share), NotificationManager.IMPORTANCE_LOW))
        val stop = PendingIntent.getService(this, 0, Intent(this, MirrorService::class.java), PendingIntent.FLAG_IMMUTABLE)
        val notification = Notification.Builder(this, channel).setSmallIcon(android.R.drawable.ic_menu_view)
            .setContentTitle(getString(R.string.device_sharing)).setOngoing(true)
            .addAction(Notification.Action.Builder(null, getString(R.string.device_stop), stop).build()).build()
        startForeground(30012, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION)
        try {
            val projection = getSystemService(MediaProjectionManager::class.java).getMediaProjection(Activity.RESULT_OK, data) ?: error("no grant")
            capture = projection
            projection.registerCallback(callback, Handler(Looper.getMainLooper()))
            val metrics = resources.displayMetrics
            val scale = minOf(1f, 1280f / maxOf(metrics.widthPixels, metrics.heightPixels))
            val width = (metrics.widthPixels * scale).toInt().coerceAtLeast(1)
            val height = (metrics.heightPixels * scale).toInt().coerceAtLeast(1)
            val source = ImageReader.newInstance(width, height, PixelFormat.RGBA_8888, 2)
            reader = source
            thread.start()
            var last = 0L
            val session = link.session.value?.ticket
            source.setOnImageAvailableListener({ queue ->
                runCatching {
                    queue.acquireLatestImage()?.use { image ->
                        val now = SystemClock.elapsedRealtime()
                        if (now - last < 120 || !link.sharing.value || link.session.value?.ticket != session) return@use
                        last = now
                        val plane = image.planes[0]
                        val bitmap = Bitmap.createBitmap(plane.rowStride / plane.pixelStride, height, Bitmap.Config.ARGB_8888)
                        try {
                            bitmap.copyPixelsFromBuffer(plane.buffer)
                            val cropped = Bitmap.createBitmap(bitmap, 0, 0, width, height)
                            val bytes = ByteArrayOutputStream()
                            try { cropped.compress(Bitmap.CompressFormat.JPEG, 68, bytes) }
                            finally { if (cropped !== bitmap) cropped.recycle() }
                            if (link.session.value?.ticket == session) link.shareFrame(bytes.toByteArray())
                        } finally { bitmap.recycle() }
                    }
                }.onFailure { stopSelf() }
            }, Handler(thread.looper))
            display = projection.createVirtualDisplay("WanDot", width, height, metrics.densityDpi,
                DisplayManager.VIRTUAL_DISPLAY_FLAG_AUTO_MIRROR, source.surface, null, null)
            link.sharing.value = true
        } catch (_: Exception) { link.failed.value = true; stopSelf() }
        return START_NOT_STICKY
    }
    override fun onDestroy() {
        link.stopShare()
        display?.release(); reader?.close(); thread.quitSafely()
        capture?.unregisterCallback(callback); capture?.stop()
        super.onDestroy()
    }
}
