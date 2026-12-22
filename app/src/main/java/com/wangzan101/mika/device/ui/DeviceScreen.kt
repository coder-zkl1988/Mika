package com.wangzan101.mika.device.ui

import android.app.Activity
import android.content.Intent
import android.media.projection.MediaProjectionManager
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.wangzan101.mika.IYoungApp
import com.wangzan101.mika.R
import com.wangzan101.mika.device.DesktopAddress
import com.wangzan101.mika.device.MirrorService
import com.wangzan101.mika.device.PairScanner
import com.wangzan101.mika.device.TaskReceiver
import com.wangzan101.mika.ui.MainActivity
import com.wangzan101.mika.ui.components.ButtonKind
import com.wangzan101.mika.ui.components.IYoungButton
import com.wangzan101.mika.ui.components.IYoungTextField
import com.wangzan101.mika.ui.components.PageIntro
import com.wangzan101.mika.ui.components.PageScaffold

@Composable
internal fun DeviceScreen(onBack: () -> Unit) {
    val context = LocalContext.current
    val link = (context.applicationContext as IYoungApp).deviceLink
    val models by link.desktopModels.choices.collectAsState()
    val modelTurns by link.desktopModels.turns.collectAsState()
    val modelBusy by link.desktopModels.running.collectAsState()
    val modelFailed by link.desktopModels.failed.collectAsState()
    var question by remember(models) { mutableStateOf("") }
    val tasks by link.taskAccess.collectAsState()
    val session by link.session.collectAsState()
    val active by link.active.collectAsState()
    val direct by link.direct.collectAsState()
    val cloud by link.cloud.collectAsState()
    val sharing by link.sharing.collectAsState()
    val signedIn by link.signedIn.collectAsState()
    val remoteAccess by link.remoteAccess.collectAsState()
    val failed by link.failed.collectAsState()
    val desktops by link.desktops.collectAsState()
    var address by remember { mutableStateOf("") }
    var draft by remember(session?.ticket) { mutableStateOf("") }
    var captureSession by remember { mutableStateOf<String?>(null) }
    val screen =
        rememberLauncherForActivityResult(ActivityResultContracts.StartActivityForResult()) { result
            ->
            if (
                result.resultCode == Activity.RESULT_OK &&
                    result.data != null &&
                    direct &&
                    session?.ticket == captureSession
            ) {
                context.startForegroundService(
                    Intent(context, MirrorService::class.java)
                        .putExtra("grant", result.data)
                        .putExtra("session", captureSession)
                )
            }
            captureSession = null
        }
    PageScaffold(stringResource(R.string.device_title), onBack = onBack) {
        PageIntro(stringResource(R.string.device_intro))
        Column(
            Modifier.fillMaxWidth().padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                Text(stringResource(R.string.device_enable), Modifier.weight(1f))
                Switch(
                    active,
                    { if (it) link.enable() else link.disable() },
                    Modifier.testTag("device-enable"),
                )
            }
            if (signedIn && session == null) {
                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                    Text(stringResource(R.string.device_remote), Modifier.weight(1f))
                    Switch(remoteAccess, link::allowRemote, Modifier.testTag("device-remote"))
                }
            }
            if (!active) return@Column
            TaskViewPanel(context.applicationContext as IYoungApp, signedIn && remoteAccess)
            if (signedIn && remoteAccess)
                TaskReceiver((context.applicationContext as IYoungApp).harness)
            Text(
                stringResource(
                    when {
                        !signedIn -> R.string.device_offline
                        !remoteAccess -> R.string.device_lan
                        cloud -> R.string.device_available
                        else -> R.string.device_wait
                    }
                )
            )
            if (failed)
                Text(
                    stringResource(R.string.device_failed),
                    color = MaterialTheme.colorScheme.error,
                )
            val peer = session
            if (peer == null) {
                desktops.forEach { (name, item) ->
                    IYoungButton(
                        name,
                        { link.connect(item) },
                        Modifier.fillMaxWidth(),
                        kind = ButtonKind.Tonal,
                    )
                }
                PairScanner(link::connect)
                IYoungTextField(
                    address,
                    { address = it.trim() },
                    Modifier.fillMaxWidth().testTag("device-address"),
                    singleLine = true,
                    label = { Text(stringResource(R.string.device_address)) },
                )
                val target = DesktopAddress.parse(address)
                IYoungButton(
                    stringResource(R.string.device_pair),
                    { target?.let(link::connect) },
                    Modifier.testTag("device-connect"),
                    enabled = target != null,
                )
            } else {
                Text(peer.name, style = MaterialTheme.typography.titleLarge)
                if (!peer.connected) {
                    Text(peer.code, style = MaterialTheme.typography.headlineLarge)
                    if (!peer.accepted)
                        IYoungButton(
                            stringResource(R.string.device_confirm),
                            link::approve,
                            Modifier.testTag("device-approve"),
                        )
                    else Text(stringResource(R.string.device_approve_desktop))
                } else {
                    Text(
                        stringResource(
                            when {
                                direct -> R.string.device_lan
                                cloud -> R.string.device_cloud
                                else -> R.string.device_wait
                            }
                        )
                    )
                    Row(Modifier.fillMaxWidth(), verticalAlignment = androidx.compose.ui.Alignment.CenterVertically) {
                        Text(stringResource(R.string.device_tasks), Modifier.weight(1f))
                        Switch(tasks, link::allowTasks, Modifier.testTag("device-tasks"))
                    }
                    if (direct) {
                        IYoungButton(
                            stringResource(
                                if (sharing) R.string.device_stop else R.string.device_share
                            ),
                            {
                                if (sharing) link.stopShare()
                                else {
                                    captureSession = peer.ticket
                                    screen.launch(
                                        context
                                            .getSystemService(MediaProjectionManager::class.java)
                                            .createScreenCaptureIntent()
                                    )
                                }
                            },
                            Modifier.testTag("device-mirror"),
                        )
                    }
                    if (direct && models.isNotEmpty()) {
                        Text(stringResource(R.string.desktop_models), style = MaterialTheme.typography.titleMedium)
                        modelTurns.forEach { Text((if (it.role == "user") "↑ " else "↓ ") + it.content) }
                        if (modelFailed) Text(stringResource(R.string.desktop_model_failed))
                        IYoungTextField(question, { if (it.length <= 4000) question = it }, Modifier.fillMaxWidth(),
                            label = { Text(stringResource(R.string.desktop_model_prompt)) })
                        models.forEach { model ->
                            IYoungButton(model.name, { link.desktopModels.ask(model, question); question = "" },
                                enabled = !modelBusy && question.isNotBlank())
                        }
                        if (modelBusy) TextButton(onClick = link.desktopModels::stop) { Text(stringResource(R.string.desktop_model_stop)) }
                        if (modelTurns.isNotEmpty()) TextButton(onClick = link.desktopModels::reset) { Text(stringResource(R.string.desktop_model_clear)) }
                    }
                    IYoungTextField(
                        draft,
                        { if (it.length <= 4096) draft = it },
                        Modifier.fillMaxWidth(),
                        label = { Text(stringResource(R.string.device_message)) },
                    )
                    IYoungButton(
                        stringResource(R.string.device_send),
                        {
                            link.send(draft)
                            draft = ""
                        },
                        enabled = draft.isNotBlank() && peer.outbound == null,
                    )
                    peer.messages.asReversed().forEach { row ->
                        Text((if (row.incoming) "↓ " else "↑ ") + row.text)
                        if (row.incoming)
                            TextButton({
                                context.startActivity(
                                    Intent(context, MainActivity::class.java)
                                        .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP)
                                        .putExtra(MainActivity.EXTRA_DRAFT_TEXT, row.text)
                                )
                            }) {
                                Text(stringResource(R.string.device_draft))
                            }
                    }
                }
                IYoungButton(
                    stringResource(R.string.device_disconnect),
                    link::disconnect,
                    kind = ButtonKind.Tonal,
                )
            }
        }
    }
}
