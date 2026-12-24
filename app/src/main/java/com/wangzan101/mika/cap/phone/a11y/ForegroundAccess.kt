package com.wangzan101.mika.cap.phone.a11y

import android.app.KeyguardManager
import android.content.Context
import android.content.Intent
import android.provider.Settings
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.*
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.wangzan101.mika.R
import com.wangzan101.mika.cap.phone.PhoneServices
import com.wangzan101.mika.core.device.shell.HelperRestart
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.withTimeoutOrNull

internal enum class PhoneMode { Auto, Foreground, Enhanced }

internal fun PhoneMode.useForeground(ready: Boolean, paired: Boolean, enhanced: Boolean): Boolean = when (this) {
    PhoneMode.Foreground -> true
    PhoneMode.Enhanced -> false
    PhoneMode.Auto -> !ready && !paired && !enhanced
}

/** Per-process, single occupied main display. Never restore an in-flight consent after process death. */
internal class ForegroundAccess(context: Context) {
    private val prefs = context.getSharedPreferences("wandot-phone-mode", Context.MODE_PRIVATE)
    val mode = MutableStateFlow(PhoneMode.entries.find { it.name == prefs.getString("mode", "") } ?: PhoneMode.Auto)
    class Request(val owner: String, val label: String, val target: String) {
        val reply = CompletableDeferred<Boolean>()
    }
    val request = MutableStateFlow<Request?>(null)
    private var owner: String? = null
    fun select(value: PhoneMode) {
        prefs.edit().putString("mode", value.name).apply(); mode.value = value
    }
    fun preferred(services: PhoneServices): Boolean {
        val control = services.shellControl
        return mode.value.useForeground(services.hub.shell.value != null, control.paired,
            control.rootStart || control.shizukuStart || control.restart == HelperRestart.UsbCommand || control.restart == HelperRestart.LocalPort)
    }
    @Synchronized fun claim(key: String): Boolean {
        if (owner != null && owner != key) return false
        owner = key
        return true
    }
    @Synchronized fun owns(key: String) = owner == key
    @Synchronized fun release(key: String) {
        if (owner != key) return
        owner = null
        request.value?.takeIf { it.owner == key }?.reply?.complete(false)
        request.value = null
    }
    suspend fun ask(key: String, task: String, pkg: String): Boolean {
        val row = Request(key, task.take(240), pkg)
        if (!owns(key) || !request.compareAndSet(null, row)) return false
        return try {
            withTimeoutOrNull(90000) { row.reply.await() } == true && owns(key)
        } finally { request.compareAndSet(row, null) }
    }
}

@Composable
internal fun ForegroundConsent(access: ForegroundAccess) {
    val context = LocalContext.current
    val owner = LocalLifecycleOwner.current
    val request by access.request.collectAsStateWithLifecycle()
    val item = request ?: return
    val service by ScreenAccessibility.instance.collectAsState()
    AlertDialog(onDismissRequest = { item.reply.complete(false) },
        title = { Text(stringResource(R.string.workspace_front)) },
        text = { Text(stringResource(R.string.workspace_scope, item.target, item.label)) },
        dismissButton = { TextButton({ item.reply.complete(false) }) { Text(stringResource(R.string.cancel)) } },
        confirmButton = {
            if (service == null) {
                TextButton({ runCatching { context.startActivity(Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS)) } }) {
                    Text(stringResource(R.string.workspace_a11y))
                }
            } else TextButton({
                if (!SelfInputWindow.main.blocksConfirmation() && owner.lifecycle.currentState == Lifecycle.State.RESUMED &&
                    !context.getSystemService(KeyguardManager::class.java).isDeviceLocked) {
                    item.reply.complete(true)
                }
            }) { Text(stringResource(R.string.workspace_once)) }
        })
}

@Composable
internal fun PhoneModeSelector() {
    val context = LocalContext.current
    val foreground = PhoneServices.of(context).foreground
    val selected by foreground.mode.collectAsState()
    var open by remember { mutableStateOf(false) }
    @Composable fun label(choice: PhoneMode) = stringResource(when (choice) {
        PhoneMode.Auto -> R.string.workspace_auto
        PhoneMode.Foreground -> R.string.workspace_front
        PhoneMode.Enhanced -> R.string.workspace_enhanced
    })
    TextButton({ open = true }) { Text(stringResource(R.string.workspace_mode, label(selected))) }
    if (open) AlertDialog(onDismissRequest = { open = false }, title = { Text(stringResource(R.string.workspace_select)) },
        text = {
            androidx.compose.foundation.layout.Column {
                Text(stringResource(R.string.workspace_difference))
                for (choice in PhoneMode.entries) TextButton({ foreground.select(choice); open = false }) { Text(label(choice)) }
            }
        }, confirmButton = { TextButton({ open = false }) { Text(stringResource(R.string.cancel)) } })
}
