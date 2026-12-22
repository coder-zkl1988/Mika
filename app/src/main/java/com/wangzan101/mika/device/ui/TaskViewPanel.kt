package com.wangzan101.mika.device.ui

import androidx.compose.foundation.layout.*
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.LifecycleResumeEffect
import com.wangzan101.mika.IYoungApp
import com.wangzan101.mika.R
import com.wangzan101.mika.chat.ui.functionSurface
import com.wangzan101.mika.device.TaskViewSource
import com.wangzan101.mika.ui.QrCodeImage
import com.wangzan101.mika.ui.components.*

@Composable
internal fun TaskViewPanel(app: IYoungApp, cloud: Boolean) {
    val runs by app.taskState.runs.collectAsState()
    var sharing by remember { mutableStateOf<TaskViewSource?>(null) }
    val share = sharing
    Column(
        Modifier.fillMaxWidth().functionSurface().padding(14.dp),
        verticalArrangement = Arrangement.spacedBy(9.dp),
    ) {
        Text(stringResource(R.string.window_title), style = MaterialTheme.typography.titleMedium)
        if (share == null) {
            Text(
                stringResource(
                    if (runs.isEmpty()) R.string.window_empty else R.string.window_intro
                ),
                style = MaterialTheme.typography.bodySmall,
            )
            for (run in runs) {
                key(run.key) {
                    val web by run.webOpen.collectAsState()
                    val frames by (if (web) run.frames else run.phoneFrames).collectAsState()
                    Text(run.goal, maxLines = 2)
                    IYoungButton(
                        stringResource(R.string.device_lan),
                        { sharing = TaskViewSource(app, run, false) },
                        size = ButtonSize.Medium,
                        enabled = frames != null,
                    )
                    if (cloud)
                        IYoungButton(
                            stringResource(R.string.device_cloud),
                            { sharing = TaskViewSource(app, run, true) },
                            kind = ButtonKind.Tonal,
                            size = ButtonSize.Medium,
                            enabled = frames != null,
                        )
                }
            }
        } else {
            LifecycleResumeEffect(share) {
                onPauseOrDispose {
                    share.stop()
                    sharing = null
                }
            }
            LaunchedEffect(share) { share.start() }
            Text(share.run.goal, maxLines = 2)
            val status = share.state
            Text(stringResource(if (share.cloud) R.string.device_cloud else R.string.device_lan))
            if (status.mode == "ended") {
                Text(
                    stringResource(
                        if (share.failed) R.string.device_failed else R.string.window_ended
                    )
                )
            } else if (status.code.isEmpty()) {
                if (share.address.isEmpty()) CircularProgressIndicator()
                else {
                    if (!share.cloud)
                        QrCodeImage(
                            share.address,
                            stringResource(R.string.window_title),
                            Modifier.size(164.dp),
                        )
                    SelectionContainer {
                        Text(share.address, style = MaterialTheme.typography.bodySmall)
                    }
                }
            } else {
                Text(status.code, style = MaterialTheme.typography.headlineSmall)
                when {
                    status.mode == "waiting" ->
                        IYoungButton(
                            stringResource(R.string.window_approve),
                            share::allowView,
                            maxLines = 3,
                        )
                    status.mode == "control" ->
                        IYoungButton(
                            stringResource(R.string.window_revoke),
                            share::revoke,
                            maxLines = 2,
                        )
                    status.requested -> {
                        if (share.canControl)
                            IYoungButton(
                                stringResource(R.string.window_control),
                                share::allowControl,
                                maxLines = 3,
                            )
                        IYoungButton(
                            stringResource(R.string.chat_refuse),
                            share::revoke,
                            kind = ButtonKind.Tonal,
                        )
                    }
                    else -> Text(stringResource(R.string.window_readonly))
                }
            }
            IYoungButton(
                stringResource(
                    if (status.mode == "ended") R.string.terminal_close_confirm
                    else R.string.device_stop
                ),
                {
                    share.stop()
                    sharing = null
                },
                kind = ButtonKind.Tonal,
            )
        }
    }
}
