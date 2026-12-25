package com.wangzan101.mika.enterprise

import com.wangzan101.mika.core.model.takeWhole
import android.Manifest
import android.content.Intent
import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import com.wangzan101.mika.IYoungApp
import com.wangzan101.mika.R
import com.wangzan101.mika.ui.components.ButtonKind
import com.wangzan101.mika.ui.components.ButtonSize
import com.wangzan101.mika.ui.components.IYoungButton
import com.wangzan101.mika.ui.components.IYoungSheet
import com.wangzan101.mika.ui.theme.IYoungTheme
import com.wangzan101.mika.voice.PcmRecorder
import com.wangzan101.mika.voice.Wav
import java.util.UUID
import kotlinx.coroutines.*

private fun roleName(role: String) = when (role) {
    "asr" -> R.string.harness_asr
    "tts" -> R.string.harness_tts
    "image_gen" -> R.string.harness_image
    else -> R.string.harness_video
}

@Composable
internal fun EnterpriseServiceSettings(state: HarnessState, id: HarnessIdentity) {
    val prefs = LocalContext.current.servicePreferences(id)
    Text(stringResource(R.string.harness_services), color = IYoungTheme.colors.ink)
    Text(stringResource(R.string.harness_prefs), color = IYoungTheme.colors.ink2)
    for (role in enterpriseRoles) {
        var enabled by remember(id, role) { mutableStateOf(prefs.getBoolean(role, true)) }
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            Text(stringResource(roleName(role)), Modifier.weight(1f), color = IYoungTheme.colors.ink)
            if (state.offers(role)) Switch(enabled, { enabled = it; prefs.edit().putBoolean(role, it).apply() })
            else Text(stringResource(R.string.harness_missing), color = IYoungTheme.colors.ink2)
        }
    }
}

private fun jobStatus(value: String) = when (value) {
    "queued" -> R.string.harness_queued
    "running" -> R.string.harness_running
    "done" -> R.string.harness_done
    "cancelled" -> R.string.harness_cancelled
    "expired" -> R.string.harness_expired
    "failed" -> R.string.harness_failed
    else -> R.string.harness_unknown
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun EnterpriseToolsPanel(
    account: HarnessAccount, id: HarnessIdentity, thread: String?, input: String, setText: (String) -> Unit,
    claim: () -> String, last: String?, shown: Boolean, show: (Boolean) -> Unit, plain: Boolean,
) {
    val context = LocalContext.current
    val app = context.applicationContext as? IYoungApp ?: return
    val prefs = remember(id) { app.servicePreferences(id) }
    val state by account.state.collectAsState()
    val scope = rememberCoroutineScope()
    val currentText by rememberUpdatedState(input)
    val currentThread by rememberUpdatedState(thread)
    val owner = LocalLifecycleOwner.current
    var work by remember(id) { mutableStateOf<Job?>(null) }
    var failure by remember(id, thread) { mutableStateOf(false) }
    var recorder by remember(id) { mutableStateOf<PcmRecorder?>(null) }
    var receipt by remember(id, thread) { mutableStateOf(thread?.let { MediaReceipt.read(prefs.getString("media.$it", null)) }) }
    var pending by remember(id, thread) { mutableStateOf<String?>(null) }
    var playing by remember(id) { mutableStateOf(false) }
    var claimed by remember(id) { mutableStateOf<String?>(null) }
    fun available(role: String) = state.identity == id && state.offers(role) && prefs.getBoolean(role, true)
    fun stop() {
        recorder?.cancel(); recorder = null
        work?.cancel(); work = null
        if (playing) app.voicePlayer.stop()
        playing = false; pending = null
    }
    fun close() { stop(); show(false) }
    DisposableEffect(id, owner) {
        val listener = LifecycleEventObserver { _, event -> if (event == Lifecycle.Event.ON_STOP) stop() }
        owner.lifecycle.addObserver(listener)
        onDispose { owner.lifecycle.removeObserver(listener); stop() }
    }
    LaunchedEffect(id, thread) {
        if (claimed != thread) stop()
        claimed = thread
    }
    val microphone = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { allowed ->
        if (allowed && shown && available("asr") && pending == "asr") {
            val next = PcmRecorder()
            if (next.start()) recorder = next else failure = true
        } else failure = true
        pending = null
    }
    fun launch(block: suspend () -> Unit) {
        if (work != null) return
        failure = false
        val job = scope.launch(start = CoroutineStart.LAZY) {
            try { block() } catch (e: CancellationException) { throw e } catch (_: Exception) { failure = true }
            finally { if (work === coroutineContext.job) { work = null; playing = false } }
        }
        work = job; job.start()
    }
    fun submit(op: String, job: MediaReceipt) {
        if (work != null || !available(job.role)) return
        val threadId = thread ?: claim()
        claimed = threadId
        val key = "media.$threadId"
        if (op == "create") {
            if (!plain || input.isBlank() || input.length > 4000 || receipt?.terminal == false) return
            if (!prefs.edit().putString(key, job.encode()).commit()) { failure = true; return }
            receipt = job
        }
        launch {
            val (updated, link) = account.media(id, job, op, input.takeIf { op == "create" })
            if (account.state.value.identity != id || !available(job.role)) return@launch
            if (MediaReceipt.read(prefs.getString(key, null))?.id != job.id) return@launch
            prefs.edit().putString(key, updated.encode()).apply()
            if (currentThread == threadId) {
                receipt = updated
                if (link != null && shown) {
                    val uri = Uri.parse(link)
                    if (uri.scheme != "https" || uri.host.isNullOrEmpty() || uri.userInfo != null) invalid()
                    context.startActivity(Intent(Intent.ACTION_VIEW, uri))
                }
            }
        }
    }
    val job = receipt
    if (job != null && !shown) {
        TextButton({ show(true) }) { Text(stringResource(roleName(job.role)) + " · " + stringResource(jobStatus(job.status))) }
    }
    if (!shown) return
    IYoungSheet(onDismissRequest = { close() }) {
        Column(Modifier.fillMaxWidth().imePadding().verticalScroll(rememberScrollState()).padding(20.dp),
               verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Text(stringResource(R.string.harness_services), color = IYoungTheme.colors.ink)
            Text(stringResource(R.string.harness_notice), color = IYoungTheme.colors.ink2)
            if (failure) Text(stringResource(R.string.harness_issue), color = IYoungTheme.colors.bad)
            if (work != null) CircularProgressIndicator()
            val capture = recorder
            if (capture != null) {
                IYoungButton(stringResource(R.string.harness_finish), {
                    recorder = null
                    launch {
                        val bytes = withContext(Dispatchers.IO) { Wav.encode(capture.stop()) }
                        if (!available("asr")) invalid()
                        val text = account.transcribe(id, bytes)
                        if (currentText != input || currentThread != thread || account.state.value.identity != id) invalid()
                        setText(input + text); show(false)
                    }
                }, size = ButtonSize.Medium)
            } else if (work == null) {
                if (job != null) {
                    Text(stringResource(roleName(job.role)) + " · " + stringResource(jobStatus(job.status)))
                    if (!job.terminal && available(job.role)) Row {
                        TextButton({ submit("status", job) }) { Text(stringResource(R.string.harness_check)) }
                        TextButton({ submit("cancel", job) }) { Text(stringResource(R.string.harness_cancel)) }
                    } else if (job.status == "done" && available(job.role)) {
                        TextButton({ submit("download", job) }) { Text(stringResource(R.string.harness_open)) }
                    }
                }
                for (role in enterpriseRoles) {
                    val active = available(role)
                    val canStart = when (role) {
                        "asr" -> true
                        "tts" -> !last.isNullOrBlank()
                        else -> plain && input.isNotBlank() && input.length <= 4000 && job?.terminal != false
                    }
                    IYoungButton(
                        stringResource(roleName(role)) + if (!active) " · " + stringResource(R.string.harness_missing) else "",
                        {
                        when (role) {
                            "asr" -> { pending = role; microphone.launch(Manifest.permission.RECORD_AUDIO) }
                            "tts" -> launch {
                                val bytes = account.speech(id, last ?: return@launch)
                                if (account.state.value.identity != id || !available(role)) return@launch
                                playing = true; app.voicePlayer.playAndAwait(bytes, "audio/wav")
                            }
                            else -> pending = role
                        }
                        }, enabled = active && canStart && pending == null, modifier = Modifier.fillMaxWidth(),
                        kind = ButtonKind.Secondary, size = ButtonSize.Medium, maxLines = 2,
                    )
                }
                val role = pending
                if (role != null && role.endsWith("_gen")) {
                    Text(input.takeWhole(220))
                    IYoungButton(stringResource(R.string.harness_submit) + " · " + stringResource(roleName(role)),
                        { pending = null; submit("create", MediaReceipt(role, UUID.randomUUID().toString(), "unknown")) },
                        size = ButtonSize.Medium)
                }
            }
            TextButton({ close() }) { Text(stringResource(if (work != null || capture != null) R.string.harness_stop else R.string.cancel)) }
        }
    }
}
