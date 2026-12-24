package com.wangzan101.mika.device.ui

import android.app.KeyguardManager
import android.content.Intent
import android.provider.Settings
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.*
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.wangzan101.mika.R
import com.wangzan101.mika.ui.components.IYoungDialog
import com.wangzan101.mika.cap.phone.PhoneServices
import com.wangzan101.mika.cap.phone.a11y.ForegroundAccess
import com.wangzan101.mika.cap.phone.a11y.PhoneMode
import com.wangzan101.mika.cap.phone.a11y.ScreenAccessibility
import com.wangzan101.mika.cap.phone.a11y.SelfInputWindow

@Composable
internal fun ForegroundConsent(access: ForegroundAccess) {
    val context = LocalContext.current
    val owner = LocalLifecycleOwner.current
    val request by access.request.collectAsStateWithLifecycle()
    val item = request ?: return
    val service by ScreenAccessibility.instance.collectAsState()
    IYoungDialog(onDismissRequest = { item.reply.complete(false) },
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
    if (open) IYoungDialog(onDismissRequest = { open = false }, title = { Text(stringResource(R.string.workspace_select)) },
        text = {
            androidx.compose.foundation.layout.Column {
                Text(stringResource(R.string.workspace_difference))
                for (choice in PhoneMode.entries) TextButton({ foreground.select(choice); open = false }) { Text(label(choice)) }
            }
        }, confirmButton = { TextButton({ open = false }) { Text(stringResource(R.string.cancel)) } })
}
