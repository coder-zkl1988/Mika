package com.wangzan101.mika.device.ui

import com.wangzan101.mika.core.model.takeWhole
import androidx.compose.foundation.layout.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.LifecycleResumeEffect
import com.wangzan101.mika.R
import com.wangzan101.mika.ui.components.IYoungDialog
import com.wangzan101.mika.cap.phone.a11y.SelfInputWindow
import com.wangzan101.mika.device.DeviceLink

/** Sharing a running task is independent of granting permission to dispatch it. */
@Composable
internal fun TaskViewConsent(link: DeviceLink) {
    val active by link.workspaceView.collectAsState()
    val share = active ?: return
    val status = share.state
    val peer by link.session.collectAsState()
    LifecycleResumeEffect(share) { onPauseOrDispose { share.stop() } }
    if (status.code.isBlank() || status.mode == "ended") return
    if (status.requested && share.canControl && share.held) {
        IYoungDialog(onDismissRequest = share::reclaim,
            title = { Text(stringResource(R.string.workspace_takeover)) },
            text = { Text(stringResource(R.string.workspace_takeover_scope, peer?.name.orEmpty(), status.code)) },
            confirmButton = { TextButton({ if (!SelfInputWindow.main.blocksConfirmation()) share.allowControl() }) {
                Text(stringResource(R.string.workspace_once))
            } }, dismissButton = { TextButton(share::reclaim) { Text(stringResource(R.string.workspace_reclaim)) } })
    } else if (status.mode == "waiting") {
        IYoungDialog(onDismissRequest = share::stop,
            title = { Text(stringResource(R.string.workspace_watch_title)) },
            text = { Text(stringResource(R.string.workspace_watch_body, peer?.name.orEmpty(), status.code, share.run.goal.takeWhole(180))) },
            confirmButton = { TextButton({ if (!SelfInputWindow.main.blocksConfirmation()) share.allowView() }) {
                Text(stringResource(R.string.workspace_once))
            } }, dismissButton = { TextButton(share::stop) { Text(stringResource(R.string.workspace_decline)) } })
    } else {
        Surface(modifier = Modifier.fillMaxWidth().statusBarsPadding(), tonalElevation = 3.dp) {
            Row(horizontalArrangement = Arrangement.SpaceBetween) {
                Text(stringResource(when {
                    status.mode == "control" -> R.string.workspace_controlling
                    share.held -> R.string.workspace_paused
                    else -> R.string.workspace_watching
                }), Modifier.weight(1f).padding(12.dp))
                if (share.held) TextButton(share::reclaim) { Text(stringResource(R.string.workspace_reclaim)) }
                TextButton(share::stop) { Text(stringResource(R.string.workspace_stop_view)) }
            }
        }
    }
}
