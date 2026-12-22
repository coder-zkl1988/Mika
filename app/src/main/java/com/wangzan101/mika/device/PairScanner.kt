package com.wangzan101.mika.device

import com.wangzan101.mika.ui.components.IYoungButton
import android.Manifest
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.camera.core.CameraSelector
import androidx.camera.core.ImageAnalysis
import androidx.camera.core.Preview
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.camera.view.PreviewView
import androidx.compose.foundation.layout.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.compose.ui.window.Dialog
import androidx.core.content.ContextCompat
import androidx.lifecycle.compose.LocalLifecycleOwner
import com.google.zxing.BinaryBitmap
import com.google.zxing.PlanarYUVLuminanceSource
import com.google.zxing.common.HybridBinarizer
import com.google.zxing.qrcode.QRCodeReader
import com.wangzan101.mika.R
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

@Composable
internal fun PairScanner(choose: (DesktopAddress) -> Unit) {
    val context = LocalContext.current
    val owner = LocalLifecycleOwner.current
    var scanning by remember { mutableStateOf(false) }
    var failed by remember { mutableStateOf(false) }
    val permission = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
        scanning = granted; failed = !granted
    }
    IYoungButton(stringResource(R.string.device_scan), { permission.launch(Manifest.permission.CAMERA) }, Modifier.fillMaxWidth().testTag("device-scan"))
    if (failed) Text(stringResource(R.string.attach_camera_denied), color = MaterialTheme.colorScheme.error)
    if (!scanning) return
    Dialog(onDismissRequest = { scanning = false }) {
        Surface(shape = MaterialTheme.shapes.large) {
            Column(Modifier.padding(16.dp)) {
                val view = remember { PreviewView(context) }
                Text(stringResource(R.string.device_scan))
                AndroidView(factory = { view }, modifier = Modifier.fillMaxWidth().aspectRatio(1f))
                TextButton({ scanning = false }) { Text(stringResource(R.string.cancel)) }
                DisposableEffect(owner) {
                    val provider = ProcessCameraProvider.getInstance(context)
                    val main = ContextCompat.getMainExecutor(context)
                    val executor = Executors.newSingleThreadExecutor()
                    val closed = AtomicBoolean(false)
                    val preview = Preview.Builder().build().apply { setSurfaceProvider(view.surfaceProvider) }
                    val analysis = ImageAnalysis.Builder().setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST).build()
                    val reader = QRCodeReader()
                    analysis.setAnalyzer(executor) { image ->
                        try {
                            if (closed.get()) return@setAnalyzer
                            val plane = image.planes[0]
                            val data = ByteArray(plane.buffer.remaining()).also { plane.buffer.get(it) }
                            val luminance = PlanarYUVLuminanceSource(data, plane.rowStride, image.height, 0, 0, image.width, image.height, false)
                            val code = reader.decode(BinaryBitmap(HybridBinarizer(luminance))).text
                            val target = DesktopAddress.parse(code) ?: return@setAnalyzer
                            main.execute { if (closed.compareAndSet(false, true)) { scanning = false; choose(target) } }
                        } catch (_: com.google.zxing.ReaderException) { /* No readable pairing code in this frame. */ }
                        finally { image.close() }
                    }
                    provider.addListener({
                        if (!closed.get()) runCatching { provider.get().bindToLifecycle(owner, CameraSelector.DEFAULT_BACK_CAMERA, preview, analysis) }
                            .onFailure { failed = true; scanning = false }
                    }, main)
                    onDispose {
                        closed.set(true); analysis.clearAnalyzer()
                        if (provider.isDone) runCatching { provider.get().unbind(preview, analysis) }
                        executor.shutdown()
                    }
                }
            }
        }
    }
}
