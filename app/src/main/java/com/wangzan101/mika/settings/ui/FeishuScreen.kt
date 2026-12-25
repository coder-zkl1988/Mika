package com.wangzan101.mika.settings.ui

import com.wangzan101.mika.core.model.takeWhole
import android.app.DatePickerDialog
import android.app.TimePickerDialog
import android.content.Context
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.repeatOnLifecycle
import com.wangzan101.mika.IYoungApp
import com.wangzan101.mika.R
import com.wangzan101.mika.enterprise.*
import com.wangzan101.mika.ui.components.ButtonSize
import com.wangzan101.mika.ui.components.GroupCard
import com.wangzan101.mika.ui.components.GroupLabel
import com.wangzan101.mika.ui.components.IYoungButton
import com.wangzan101.mika.ui.components.IYoungDialog
import com.wangzan101.mika.ui.components.IYoungTextField
import com.wangzan101.mika.ui.components.PageIntro
import com.wangzan101.mika.ui.components.PageScaffold
import java.time.Instant
import java.time.LocalDateTime
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle
import kotlinx.coroutines.*
import kotlinx.serialization.json.*

internal fun JsonObject?.items(key: String = "items") =
    (this?.get(key) as? JsonArray)?.filterIsInstance<JsonObject>().orEmpty()

@Composable
internal fun FeishuScreen(onBack: () -> Unit) {
    val account = (LocalContext.current.applicationContext as IYoungApp).harness
    val state by account.state.collectAsState()
    BackHandler(onBack = onBack)
    key(state.identity) {
        PageScaffold(stringResource(R.string.im_feishu), onBack = onBack) {
            val user = state.identity
            if (user == null) {
                Column(
                    Modifier.fillMaxWidth().padding(24.dp),
                    horizontalAlignment = androidx.compose.ui.Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(12.dp),
                ) {
                    FeishuMark(Modifier.size(60.dp))
                    Text(
                        stringResource(R.string.im_login),
                        style = MaterialTheme.typography.titleMedium,
                    )
                    Text(
                        stringResource(R.string.im_intro),
                        style = MaterialTheme.typography.bodyMedium,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                    HarnessEntry(compact = true)
                }
            } else CloudContents(account, user)
        }
    }
}

@Composable
private fun CloudContents(account: HarnessAccount, user: HarnessIdentity) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val life = LocalLifecycleOwner.current
    var me by remember { mutableStateOf<JsonObject?>(null) }
    var challenge by remember { mutableStateOf<JsonObject?>(null) }
    var tasks by remember { mutableStateOf<List<JsonObject>>(emptyList()) }
    var plans by remember { mutableStateOf<List<JsonObject>>(emptyList()) }
    var devices by remember { mutableStateOf<List<JsonObject>>(emptyList()) }
    var failed by remember { mutableStateOf(false) }
    var busy by remember { mutableStateOf(false) }
    var editor by remember { mutableStateOf(false) }
    var cancel by remember { mutableStateOf<JsonObject?>(null) }
    var unbind by remember { mutableStateOf(false) }
    var taskPages by remember { mutableIntStateOf(1) }
    var planPages by remember { mutableIntStateOf(1) }
    var moreTasks by remember { mutableStateOf(false) }
    var morePlans by remember { mutableStateOf(false) }
    suspend fun records(resource: String, pages: Int): Pair<List<JsonObject>, Boolean> {
        val result = mutableMapOf<String, JsonObject>()
        var cursor = ""
        repeat(pages) {
            val page = account.feishu(user, resource + cursor)
            page.items().forEach { row ->
                result[row.string("task_id") ?: row.required("plan_id")] = row
            }
            val next =
                page.string("next_cursor")?.takeIf { it.matches(Regex("[0-9a-f]{32}")) }
                    ?: return result.values.toList() to false
            cursor = "?cursor=" + next
        }
        return result.values.toList() to true
    }
    var serial by remember { mutableIntStateOf(0) }
    var file by remember { mutableStateOf<Pair<String, String>?>(null) }
    val saveFile =
        rememberLauncherForActivityResult(
            ActivityResultContracts.CreateDocument("application/octet-stream")
        ) { uri ->
            val pair = file
            if (uri != null && pair != null)
                scope.launch {
                    try {
                        val bytes = account.feishuFile(user, pair.first, pair.second)
                        withContext(Dispatchers.IO) {
                            requireNotNull(context.contentResolver.openOutputStream(uri)).use {
                                it.write(bytes)
                            }
                        }
                    } catch (e: CancellationException) {
                        throw e
                    } catch (_: Exception) {
                        failed = true
                    }
                }
            file = null
        }
    LaunchedEffect(user, life, serial, busy) {
        if (busy) return@LaunchedEffect
        life.lifecycle.repeatOnLifecycle(Lifecycle.State.STARTED) {
            while (isActive) {
                try {
                    val info = account.feishu(user, "me")
                    ensureActive()
                    me = info
                    if (
                        challenge?.string("expires_at")?.let {
                            Instant.parse(it) <= Instant.now()
                        } == true
                    )
                        challenge = null
                    if (info.bool("bound") == true) {
                        challenge = null
                        records("tasks", taskPages).let {
                            tasks = it.first
                            moreTasks = it.second
                        }
                        records("plans", planPages).let {
                            plans = it.first
                            morePlans = it.second
                        }
                        devices = account.feishu(user, "devices").items()
                    } else {
                        editor = false
                        cancel = null
                        taskPages = 1
                        planPages = 1
                        tasks = emptyList()
                        plans = emptyList()
                        devices = emptyList()
                    }
                    failed = false
                } catch (e: CancellationException) {
                    throw e
                } catch (_: Exception) {
                    failed = true
                }
                delay(5000)
            }
        }
    }
    fun post(path: String, data: JsonObject) {
        if (busy || (failed && path != "unbind")) return
        busy = true
        scope.launch {
            try {
                val reply = account.feishu(user, path, data)
                if (path == "device-tasks" && data.obj("target")?.string("platform") == "desktop") {
                    reply.string("task_id")?.let {
                        (context.applicationContext as IYoungApp).deviceLink.taskHint(it)
                    }
                }
                if (path == "plans/preview" || path == "device-tasks") editor = false
                challenge = if (path == "challenges") reply else null
                serial++
            } catch (e: CancellationException) {
                throw e
            } catch (_: Exception) {
                failed = true
            } finally {
                busy = false
            }
        }
    }
    GroupCard {
        Column(
            Modifier.fillMaxWidth().padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            Text(user.name, style = MaterialTheme.typography.titleMedium)
            Text(
                user.tenant,
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
            if (busy || (me == null && !failed)) LinearProgressIndicator(Modifier.fillMaxWidth())
            if (failed)
                Text(stringResource(R.string.im_error), color = MaterialTheme.colorScheme.error)
            when {
                me?.bool("bound") == true ->
                    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                        IYoungButton(
                            stringResource(if (editor) R.string.collapse else R.string.plans_add),
                            size = ButtonSize.Medium,
                            maxLines = 3,
                            enabled = !busy && !failed,
                            onClick = { editor = !editor },
                        )
                        TextButton(onClick = { serial++ }, enabled = !busy) {
                            Text(stringResource(R.string.refresh))
                        }
                    }
                me != null && me?.string("state") != "active" ->
                    Text(stringResource(R.string.im_disabled))
                challenge != null -> {
                    val cmd = "绑定 " + challenge?.string("code")
                    Text(
                        challenge?.string("directory").orEmpty() +
                            " · " +
                            challenge?.string("bot_id")
                    )
                    Text(stringResource(R.string.im_verify, "确认绑定"))
                    SelectionContainer { Text(cmd) }
                    Text(
                        localTime(challenge?.string("expires_at")),
                        style = MaterialTheme.typography.bodySmall,
                    )
                    Row {
                        IYoungButton(
                            stringResource(R.string.chat_copy),
                            size = ButtonSize.Medium,
                            maxLines = 3,
                            onClick = {
                                val clip = android.content.ClipData.newPlainText("Feishu", cmd)
                                if (android.os.Build.VERSION.SDK_INT >= 33)
                                    clip.description.extras =
                                        android.os.PersistableBundle().apply {
                                            putBoolean(
                                                android.content.ClipDescription.EXTRA_IS_SENSITIVE,
                                                true,
                                            )
                                        }
                                context
                                    .getSystemService(android.content.ClipboardManager::class.java)
                                    .setPrimaryClip(clip)
                            },
                        )
                        TextButton(
                            enabled = !busy && !failed,
                            onClick = {
                                post(
                                    "challenges/" + challenge?.string("id") + "/cancel",
                                    buildJsonObject {},
                                )
                            },
                        ) {
                            Text(stringResource(R.string.cancel))
                        }
                    }
                }
                me != null ->
                    IYoungButton(
                        stringResource(R.string.im_link),
                        size = ButtonSize.Medium,
                        maxLines = 3,
                        enabled = !busy && !failed,
                        onClick = { post("challenges", buildJsonObject {}) },
                    )
            }
            if (me?.bool("bound") != true)
                TextButton(onClick = { serial++ }, enabled = !busy) {
                    Text(stringResource(R.string.refresh))
                }
        }
    }
    cancel?.let { plan ->
        IYoungDialog(
            onDismissRequest = { cancel = null },
            title = { Text(stringResource(R.string.im_cancel_question)) },
            text = { Text(plan.string("text").orEmpty()) },
            confirmButton = {
                TextButton(
                    enabled = !busy && !failed,
                    onClick = {
                        cancel = null
                        post(
                            "plans/" + plan.required("plan_id") + "/cancel",
                            buildJsonObject { put("version", plan.number("version")) },
                        )
                    },
                ) {
                    Text(
                        stringResource(R.string.im_confirm),
                        color = MaterialTheme.colorScheme.error,
                    )
                }
            },
            dismissButton = {
                TextButton(onClick = { cancel = null }) { Text(stringResource(R.string.cancel)) }
            },
        )
    }
    if (unbind)
        IYoungDialog(
            onDismissRequest = { unbind = false },
            title = { Text(stringResource(R.string.im_unlink)) },
            confirmButton = {
                TextButton(
                    onClick = {
                        unbind = false
                        post(
                            "unbind",
                            buildJsonObject { put("version", me?.number("version") ?: 0L) },
                        )
                    }
                ) {
                    Text(stringResource(R.string.im_confirm))
                }
            },
            dismissButton = {
                TextButton(onClick = { unbind = false }) { Text(stringResource(R.string.cancel)) }
            },
        )
    if (me?.bool("bound") != true) return
    if (editor) GroupCard { PlanEditor(context, devices, !busy && !failed, ::post) }
    val (review, scheduled) = plans.partition { !it.string("preview_id").isNullOrBlank() }
    val enabled = !busy && !failed
    if (review.isNotEmpty()) GroupLabel(stringResource(R.string.im_state_draft))
    review.forEach { plan -> ScheduleRow(plan, enabled, ::post) { cancel = plan } }
    GroupLabel(stringResource(R.string.im_tasks))
    if (tasks.isEmpty()) PageIntro(stringResource(R.string.im_empty))
    tasks.forEach { task ->
        key(task.string("task_id")) {
            FeishuTaskRow(task, enabled, ::post) { id, f ->
                file = id to f.required("file_id")
                saveFile.launch(f.required("name"))
            }
        }
    }
    if (moreTasks)
        TextButton(
            onClick = {
                taskPages++
                serial++
            }
        ) {
            Text(stringResource(R.string.more))
        }
    if (scheduled.isNotEmpty()) GroupLabel(stringResource(R.string.im_plans))
    scheduled.forEach { plan -> ScheduleRow(plan, enabled, ::post) { cancel = plan } }
    if (morePlans)
        TextButton(
            onClick = {
                planPages++
                serial++
            }
        ) {
            Text(stringResource(R.string.more))
        }
    TextButton(enabled = !busy, onClick = { unbind = true }) {
        Text(stringResource(R.string.im_unlink), color = MaterialTheme.colorScheme.error)
    }
}

@Composable
private fun PlanEditor(
    context: Context,
    devices: List<JsonObject>,
    enabled: Boolean,
    post: (String, JsonObject) -> Unit,
) {
    var text by remember { mutableStateOf("") }
    var date by remember {
        mutableStateOf(LocalDateTime.now().plusHours(1).withSecond(0).withNano(0))
    }
    var frequency by remember { mutableStateOf("once") }
    var target by remember { mutableStateOf<JsonObject?>(null) }
    val zone = ZoneId.systemDefault().id
    val canSend = enabled && text.isNotBlank() && (target == null || target in devices)
    fun send(path: String) =
        post(
            path,
            buildJsonObject {
                put("text", text)
                put("zone", zone)
                put("frequency", frequency)
                put("weekday", date.dayOfWeek.value)
                put("local_date", date.toLocalDate().toString())
                put(
                    "local_time",
                    date.format(DateTimeFormatter.ofPattern("HH:mm", java.util.Locale.ROOT)),
                )
                put(
                    "target",
                    buildJsonObject {
                        put("kind", if (target == null) "cloud" else "device")
                        target?.forEach { (key, value) -> put(key, value) }
                    },
                )
            },
        )
    Column(Modifier.padding(16.dp)) {
        IYoungTextField(text, { text = it }, label = { Text(stringResource(R.string.im_content)) })
        Row {
            listOf(
                    "once" to R.string.im_once,
                    "daily" to R.string.im_daily,
                    "weekly" to R.string.im_weekly,
                )
                .forEach { (key, label) ->
                    TextButton(onClick = { frequency = key }) {
                        Text((if (frequency == key) "✓ " else "") + stringResource(label))
                    }
                }
        }
        TextButton(
            onClick = {
                DatePickerDialog(
                        context,
                        { _, y, m, d ->
                            date =
                                LocalDateTime.of(
                                    java.time.LocalDate.of(y, m + 1, d),
                                    date.toLocalTime(),
                                )
                            TimePickerDialog(
                                    context,
                                    { _, h, min -> date = date.withHour(h).withMinute(min) },
                                    date.hour,
                                    date.minute,
                                    true,
                                )
                                .show()
                        },
                        date.year,
                        date.monthValue - 1,
                        date.dayOfMonth,
                    )
                    .show()
            }
        ) {
            Text(date.toString().replace('T', ' ') + " · " + zone)
        }
        TextButton(onClick = { target = null }) {
            Text((if (target == null) "✓ " else "") + stringResource(R.string.im_cloud))
        }
        devices.forEach { d ->
            TextButton(onClick = { target = d }) {
                Text(
                    (if (d == target) "✓ " else "") +
                        d.required("name") +
                        " · " +
                        d.required("platform") +
                        " · " +
                        d.required("device_id").takeWhole(6)
                )
            }
        }
        IYoungButton(
            stringResource(R.string.im_preview),
            size = ButtonSize.Medium,
            maxLines = 3,
            enabled = canSend,
            onClick = { send("plans/preview") },
        )
        if (target != null)
            TextButton(enabled = canSend, onClick = { send("device-tasks") }) {
                Text(stringResource(R.string.im_device))
            }
    }
}

internal fun Context.stageLabel(value: String?): String? =
    when (value) {
        "accepted" -> getString(R.string.im_state_accepted)
        "running" -> getString(R.string.im_state_running)
        "waiting_answer" -> getString(R.string.im_state_waiting_answer)
        "waiting_device" -> getString(R.string.im_state_waiting_device)
        "resuming" -> getString(R.string.im_state_resuming)
        "stopping" -> getString(R.string.im_state_stopping)
        "stopped" -> getString(R.string.im_state_stopped)
        "succeeded" -> getString(R.string.im_state_succeeded)
        "failed" -> getString(R.string.im_state_failed)
        "uncertain" -> getString(R.string.im_state_uncertain)
        "pending" -> getString(R.string.im_state_pending)
        "sending" -> getString(R.string.im_state_sending)
        "sent" -> getString(R.string.im_state_sent)
        "blocked" -> getString(R.string.im_state_blocked)
        "draft" -> getString(R.string.im_state_draft)
        "active" -> getString(R.string.im_state_active)
        "paused" -> getString(R.string.im_state_paused)
        "cancelled" -> getString(R.string.im_state_cancelled)
        "missed" -> getString(R.string.im_state_missed)
        "consumed" -> getString(R.string.im_state_consumed)
        "expired" -> getString(R.string.im_state_expired)
        "rejected" -> getString(R.string.im_state_rejected)
        "REAUTH_REQUIRED" -> getString(R.string.im_state_reauth_required)
        "QUOTA_EXHAUSTED" -> getString(R.string.im_state_quota_exhausted)
        "TEMPORARILY_UNAVAILABLE" -> getString(R.string.im_state_temporarily_unavailable)
        "DEVICE_OFFLINE" -> getString(R.string.im_state_device_offline)
        "SCHEDULE_SKIPPED" -> getString(R.string.im_state_schedule_skipped)
        "DELIVERY_FAILED" -> getString(R.string.im_state_delivery_failed)
        "RUN_FAILED" -> getString(R.string.im_state_run_failed)
        "QUESTION_EXPIRED" -> getString(R.string.im_state_question_expired)
        "OUTCOME_UNKNOWN" -> getString(R.string.im_state_outcome_unknown)
        "daily" -> getString(R.string.im_daily)
        "weekly" -> getString(R.string.im_weekly)
        "once" -> getString(R.string.im_once)
        "cloud" -> getString(R.string.im_cloud)
        else -> value
    }

internal fun localTime(raw: String?, zone: String? = null): String =
    runCatching {
            Instant.parse(raw)
                .atZone(zone?.let(ZoneId::of) ?: ZoneId.systemDefault())
                .format(
                    DateTimeFormatter.ofLocalizedDateTime(FormatStyle.MEDIUM, FormatStyle.SHORT)
                )
        }
        .getOrElse { raw.orEmpty() }
