package com.wangzan101.mika.device

import com.wangzan101.mika.core.model.takeWhole
import android.app.KeyguardManager
import android.os.Build
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.repeatOnLifecycle
import com.wangzan101.mika.R
import com.wangzan101.mika.chat.ui.CardFact
import com.wangzan101.mika.enterprise.HarnessAccount
import com.wangzan101.mika.enterprise.feishu
import com.wangzan101.mika.enterprise.number
import com.wangzan101.mika.enterprise.string
import com.wangzan101.mika.ui.components.IYoungDialog
import com.wangzan101.mika.ui.theme.IYoungTheme
import java.io.File
import java.util.UUID
import kotlinx.coroutines.*
import kotlinx.serialization.json.*

/** Only runs while the owner has opened the enabled device panel. */
@Composable
internal fun TaskReceiver(account: HarnessAccount) {
    val context = LocalContext.current
    val state by account.state.collectAsState()
    val user = state.identity ?: return
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    val scope = rememberCoroutineScope()
    val root =
        remember(user) {
            File(context.noBackupFilesDir, "task-" + digest(user.owner.toByteArray()))
        }
    val registration by
        produceState<JsonObject?>(null, user) {
            value =
                withContext(Dispatchers.IO) {
                    root.mkdirs()
                    val file = File(root, "installation")
                    if (!file.exists()) {
                        val temp = File.createTempFile("new", null, root)
                        temp.writeText(UUID.randomUUID().toString())
                        if (!temp.renameTo(file)) return@withContext null
                    }
                    buildJsonObject {
                        put("installation", file.readText())
                        put("registration_epoch", 1)
                        put("protocol", "wandot.task.v1")
                        put("platform", "android")
                        put("name", Build.MODEL.takeWhole(50))
                    }
                }
        }
    val session = registration ?: return
    suspend fun replayReceipt() =
        withContext(Dispatchers.IO) {
            val receipt = File(root, "pending")
            if (receipt.isFile) {
                val fields = Json.parseToJsonElement(receipt.readText()).jsonObject
                val body = JsonObject(fields + session)
                try {
                    val reply = account.feishu(user, "devices/receipt", body)
                    check(reply.string("state") == "done")
                    receipt.delete()
                } catch (e: com.wangzan101.mika.enterprise.HarnessFailure) {
                    if (e.terminalReceipt) receipt.delete() else throw e
                }
            }
        }
    var offer by remember(user) { mutableStateOf<JsonObject?>(null) }
    var shown by remember(user) { mutableStateOf<String?>(null) }
    var sending by remember(user) { mutableStateOf(false) }
    fun unlocked() =
        !context.getSystemService(KeyguardManager::class.java).isDeviceLocked &&
            lifecycle.currentState == Lifecycle.State.RESUMED &&
            account.state.value.identity == user
    LaunchedEffect(user, lifecycle) {
        lifecycle.repeatOnLifecycle(Lifecycle.State.RESUMED) {
            try {
                while (isActive) {
                    try {
                        if (!sending && shown == null && unlocked()) {
                            replayReceipt()
                            val next = account.feishu(user, "devices/poll", session)
                            if (!sending && unlocked())
                                offer = next.takeIf { it.string("operation") == "show_text" }
                        }
                    } catch (e: CancellationException) {
                        throw e
                    } catch (_: Exception) {
                        offer = null
                    }
                    delay(5000)
                }
            } finally {
                offer = null
                shown = null
            }
        }
    }
    shown?.let { text ->
        IYoungDialog(
            onDismissRequest = { shown = null },
            title = { Text(stringResource(R.string.im_feishu)) },
            text = { Text(text, Modifier.verticalScroll(rememberScrollState())) },
            confirmButton = {
                TextButton(onClick = { shown = null }) { Text(stringResource(R.string.im_confirm)) }
            },
        )
    }
    val data = offer ?: return
    val id = data.string("command_id") ?: return
    fun decide(approve: Boolean) {
        if (sending || !unlocked()) return
        if ((data.number("expires_at") ?: 0L) <= System.currentTimeMillis() / 1000) {
            offer = null
            return
        }
        sending = true
        scope.launch {
            fun request(sequence: Long) = buildJsonObject {
                session.forEach { (k, v) -> put(k, v) }
                put("command_id", id)
                put("content_digest", data.string("content_digest"))
                put("sequence", sequence)
                put("approve", approve)
                put("shown", true)
            }
            try {
                val grant =
                    account.feishu(
                        user,
                        "devices/decision",
                        request(data.number("sequence") ?: return@launch),
                    )
                if (
                    approve &&
                        unlocked() &&
                        grant.string("state") == "granted" &&
                        (grant.number("expires_at") ?: 0L) > System.currentTimeMillis() / 1000
                ) {
                    val saved =
                        withContext(Dispatchers.IO) {
                            File(root, digest(id.toByteArray())).createNewFile()
                        }
                    if (saved && unlocked()) {
                        shown = data.string("text") ?: return@launch
                        val receipt = request(grant.number("sequence") ?: return@launch)
                        withContext(Dispatchers.IO) {
                            val temp = File.createTempFile("receipt", null, root)
                            temp.writeText(
                                JsonObject(receipt.filterKeys { it !in session }).toString()
                            )
                            check(temp.renameTo(File(root, "pending")))
                        }
                        replayReceipt()
                    }
                }
            } catch (e: CancellationException) {
                throw e
            } catch (_: Exception) {
                /* No automatic grant replay. */
            } finally {
                sending = false
                offer = null
            }
        }
    }
    DeviceTaskApproval(user.name, Build.MODEL, data.string("text").orEmpty(), sending, ::decide)
}

@Composable
internal fun DeviceTaskApproval(
    owner: String,
    device: String,
    message: String,
    sending: Boolean,
    decide: (Boolean) -> Unit,
) {
    val c = IYoungTheme.colors
    IYoungDialog(
        onDismissRequest = { if (!sending) decide(false) },
        title = {
            Text(
                stringResource(R.string.im_feishu),
                style = MaterialTheme.typography.titleLarge,
                color = c.ink,
            )
        },
        text = {
            Column(
                Modifier.verticalScroll(rememberScrollState()),
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                CardFact("$owner · $device", "device")
                Text(
                    stringResource(R.string.im_device),
                    style = MaterialTheme.typography.bodyMedium,
                    color = c.ink2,
                )
                Text(message, style = MaterialTheme.typography.bodyLarge, color = c.ink)
            }
        },
        confirmButton = {
            TextButton(enabled = !sending && message.isNotBlank(), onClick = { decide(true) }) {
                Text(stringResource(R.string.im_confirm))
            }
        },
        dismissButton = {
            TextButton(enabled = !sending, onClick = { decide(false) }) {
                Text(stringResource(R.string.cancel))
            }
        },
    )
}
