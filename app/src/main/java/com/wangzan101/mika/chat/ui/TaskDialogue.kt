package com.wangzan101.mika.chat.ui

import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.repeatOnLifecycle
import com.wangzan101.mika.R
import com.wangzan101.mika.enterprise.*
import com.wangzan101.mika.settings.ui.FeishuMark
import com.wangzan101.mika.ui.components.IYoungTextField
import com.wangzan101.mika.ui.theme.IYoungIcons
import com.wangzan101.mika.ui.theme.IYoungTheme
import java.util.TimeZone
import java.util.UUID
import kotlinx.coroutines.*
import kotlinx.serialization.json.*

// This state is scoped to one chat and login. Never persist actions in a model turn.
internal class TaskDialogue {
    class Turn(val text: String, val token: String? = null) {
        val id = UUID.randomUUID().toString()
        val zone = TimeZone.getDefault().id
    }

    var turn by mutableStateOf<Turn?>(null)
    var card by mutableStateOf<JsonObject?>(null)
    var failed by mutableStateOf(false)
    var prompt by mutableStateOf<JsonObject?>(null)
    var original by mutableStateOf("")
    var busy by mutableStateOf(false)

    fun begin(text: String) {
        close()
        original = if (text == "/task") "" else text
        turn = Turn(text)
    }

    fun close() {
        turn = null
        card = null
        failed = false
        prompt = null
        busy = false
        original = ""
    }

    fun send(token: String, text: String = "") {
        if (!busy) {
            prompt = null
            turn = Turn(text, token)
            busy = true
        }
    }

    companion object {
        private val command =
            Regex(
                """^(?!.*(?:[吗呢么嘛]$|怎么|如何|是什么|为什么|能否|可不可以))(?:(?:云端任务|飞书任务|任务助手|飞书助手|/task|/任务|任务中心|我的任务|我的云端任务|任务进度|查看任务|飞书任务进度|异常任务|补发结果|停止任务|查看云端任务|我的计划|查看计划|我的云端计划|飞书计划|暂停计划|恢复计划|取消计划)$|^(?:请帮我|帮我|请)?(?:飞书任务|创建(?:一个)?(?:云端)?任务|新建任务|云端任务|云端执行|飞书执行|/task(?: |$)|/任务|飞书计划|新建计划|创建(?:一个)?(?:定时)?计划|定时任务|创建定时任务|(?:每天|每日|每周[一二三四五六日天1-7]|今天|明天|后天) *(?:早上|上午|中午|下午|晚上|凌晨)? *(?:[0-9]{1,2}|十二|十一|十|[一二三四五六七八九两])(?:点|时|:|：)|(?:每天|每日|每周[一二三四五六日天1-7])(?:提醒|整理|汇总|总结|发送|生成|检查|统计|推送)))"""
            )

        fun matches(text: String) = text.none { it in "\n?？" } && command.containsMatchIn(text)
    }
}

@Composable
internal fun TaskDialogueCard(
    chat: TaskDialogue,
    user: HarnessIdentity?,
    account: HarnessAccount,
    visible: Boolean,
) {
    val request = chat.turn ?: return
    var linking by remember { mutableStateOf(false) }
    if (linking) {
        val dismiss = {
            linking = false
            chat.begin("/task")
        }
        androidx.compose.ui.window.Dialog(
            onDismissRequest = dismiss,
            properties =
                androidx.compose.ui.window.DialogProperties(usePlatformDefaultWidth = false),
        ) {
            com.wangzan101.mika.settings.ui.FeishuScreen(onBack = dismiss)
        }
    }
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    val card = chat.card
    val refresh = card?.string("refresh")
    var file by remember { mutableStateOf<Pair<String, String>?>(null) }
    var fileError by remember { mutableStateOf(false) }
    val save =
        rememberLauncherForActivityResult(
            ActivityResultContracts.CreateDocument("application/octet-stream")
        ) { uri ->
            val pair = file
            file = null
            if (uri != null && pair != null && user != null)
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
                        fileError = true
                    }
                }
        }
    LaunchedEffect(request) {
        if (user == null || chat.failed) return@LaunchedEffect
        chat.busy = true
        try {
            val result =
                account.feishu(
                    user,
                    "dialogue",
                    buildJsonObject {
                        put("text", request.text)
                        put("zone", request.zone)
                        request.token?.let { put("token", it) }
                    },
                    request.id,
                )
            if (chat.turn === request && account.state.value.identity == user) chat.card = result
        } catch (e: CancellationException) {
            throw e
        } catch (_: Exception) {
            if (chat.turn === request) chat.failed = true
        } finally {
            if (chat.turn === request) chat.busy = false
        }
    }
    val poll =
        visible && !chat.busy && !chat.failed && chat.prompt == null && card?.bool("poll") == true
    LaunchedEffect(poll, refresh, lifecycle) {
        if (poll && refresh != null)
            lifecycle.repeatOnLifecycle(Lifecycle.State.RESUMED) {
                delay(5000)
                if (chat.turn === request) chat.send(refresh)
            }
    }
    Box(Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 6.dp).functionSurface()) {
        Column(Modifier.padding(horizontal = 16.dp)) {
            DialogueHeader(chat, card)
            key(if (chat.failed) null else card?.string("id") ?: request) {
                Column(
                    Modifier.heightIn(max = 330.dp)
                        .verticalScroll(rememberScrollState())
                        .padding(bottom = 16.dp),
                    verticalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    when {
                        user == null -> HarnessEntry(compact = true)
                        chat.failed -> {
                            CardFact(stringResource(R.string.im_error), "warning", "warning")
                            if (chat.original.isNotEmpty()) Text(chat.original)
                            CardPrimary(stringResource(R.string.im_tasks), true) {
                                chat.begin("/task")
                            }
                            TextButton(onClick = { linking = true }) {
                                Text(stringResource(R.string.im_feishu))
                            }
                        }
                        card == null -> Text(chat.original)
                        else -> {
                            DialogueChoices(chat, card) { f ->
                                fileError = false
                                file = card.required("id") to f.required("file_id")
                                save.launch(f.required("name"))
                            }
                            if (card.string("kind") == "link")
                                CardPrimary(stringResource(R.string.im_link), !chat.busy) {
                                    linking = true
                                }
                            if (fileError) Text(stringResource(R.string.im_error))
                        }
                    }
                }
            }
        }
    }
}

@Composable
internal fun DialogueChoices(
    chat: TaskDialogue,
    card: JsonObject,
    download: ((JsonObject) -> Unit)? = null,
) {
    val c = IYoungTheme.colors
    val schedule = card.obj("schedule")
    val panel = card.obj("panel")
    val body = card.string("body").orEmpty()
    when {
        schedule != null -> ScheduleSummary(schedule)
        panel != null -> DialogueSummary(panel)
        card.string("kind") in listOf("warning", "disabled") -> CardFact(body, "warning", "warning")
        card.string("kind") == "link" -> CardFact(body, "destination")
        body.isNotBlank() -> Text(body, style = MaterialTheme.typography.bodyMedium, color = c.ink2)
    }
    val prompt = chat.prompt
    if (prompt != null) {
        var text by remember(prompt) { mutableStateOf("") }
        IYoungTextField(
            text,
            { text = it },
            Modifier.fillMaxWidth(),
            label = { Text(prompt.required("label")) },
            maxLines = 3,
        )
        Row {
            TextButton(onClick = { chat.prompt = null }) { Text(stringResource(R.string.cancel)) }
            CardPrimary(prompt.required("label"), text.isNotBlank(), Modifier.weight(1f)) {
                chat.send(prompt.required("token", 65536), text.trim())
            }
        }
    } else {
        if (download != null && card.string("id") != null) {
            (card["files"] as? JsonArray)?.filterIsInstance<JsonObject>()?.forEach { f ->
                DialogueAction(f.string("name").orEmpty(), enabled = !chat.busy) { download(f) }
            }
        }
        val more = card.secondaryActions()
        val items = card.choices().filterNot { it in more }
        val kind = card.string("kind")
        val tiles =
            items
                .filter {
                    (kind == "menu" && it.string("style") == "input") ||
                        (kind == "choice" &&
                            it.string("style") == "normal" &&
                            it.string("symbol") == "clock")
                }
                .takeIf { it.size in 2..3 }
                .orEmpty()
        fun select(a: JsonObject) {
            val token = a.string("token") ?: return
            if (a.string("style") == "input") chat.prompt = a else chat.send(token)
        }
        if (tiles.isNotEmpty()) DialogueShortcuts(tiles, kind == "menu", !chat.busy, ::select)
        items
            .filterNot { it in tiles }
            .sortedBy { card.string("kind") == "review" && it.string("style") == "primary" }
            .forEach { a ->
                DialogueAction(a.string("label").orEmpty(), a, !chat.busy) { select(a) }
            }
    }
}

private fun JsonObject.choices() =
    (get("actions") as? JsonArray)?.filterIsInstance<JsonObject>().orEmpty()

private fun JsonObject.secondaryActions(): List<JsonObject> {
    if (obj("schedule") == null && string("kind") != "task") return emptyList()
    val all = choices()
    return if (all.any { it.string("style") in listOf("primary", "input") })
        all.filter { it.string("style") in listOf("normal", "danger") }
    else emptyList()
}

@Composable
internal fun DialogueHeader(chat: TaskDialogue, card: JsonObject?) {
    val c = IYoungTheme.colors
    val task = card?.string("kind") == "task" && card.obj("panel") != null
    Row(verticalAlignment = Alignment.CenterVertically) {
        FeishuMark(Modifier.size(22.dp))
        Spacer(Modifier.width(8.dp))
        Text(
            if (task) stringResource(R.string.im_tasks)
            else card?.string("title") ?: stringResource(R.string.im_feishu),
            Modifier.weight(1f),
            style = MaterialTheme.typography.labelLarge,
            color = c.ink2,
            maxLines = 2,
        )
        if (chat.busy) CircularProgressIndicator(Modifier.size(18.dp), strokeWidth = 2.dp)
        val more = card?.secondaryActions().orEmpty()
        if (!chat.failed && more.isNotEmpty()) {
            var open by remember(card) { mutableStateOf(false) }
            Box {
                IconButton(enabled = !chat.busy, onClick = { open = true }) {
                    Icon(
                        IYoungIcons.More,
                        stringResource(R.string.attach_more),
                        Modifier.size(20.dp),
                        tint = c.ink2,
                    )
                }
                DropdownMenu(expanded = open, onDismissRequest = { open = false }) {
                    more.forEach { action ->
                        DropdownMenuItem(
                            text = {
                                Text(
                                    action.string("label").orEmpty(),
                                    color =
                                        if (action.string("style") == "danger")
                                            MaterialTheme.colorScheme.error
                                        else c.ink,
                                )
                            },
                            onClick = {
                                open = false
                                action.string("token")?.let { chat.send(it) }
                            },
                        )
                    }
                }
            }
        }
        IconButton(onClick = chat::close) {
            Icon(
                IYoungIcons.Close,
                stringResource(R.string.terminal_close_confirm),
                Modifier.size(28.dp)
                    .background(c.ink.copy(alpha = .06f), RoundedCornerShape(50))
                    .padding(6.dp),
                tint = c.ink2,
            )
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun ScheduleSummary(plan: JsonObject) {
    val c = IYoungTheme.colors
    val accent = cardTint()
    Column(
        Modifier.fillMaxWidth().padding(bottom = 6.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Text(
            plan.string("task").orEmpty(),
            style = MaterialTheme.typography.titleLarge,
            fontWeight = FontWeight.Bold,
            color = c.ink,
        )
        Column(
            Modifier.fillMaxWidth()
                .background(
                    accent.copy(alpha = if (c.isDark) .14f else .065f),
                    RoundedCornerShape(14.dp),
                )
                .padding(horizontal = 14.dp, vertical = 10.dp),
            verticalArrangement = Arrangement.spacedBy(5.dp),
        ) {
            FlowRow(
                Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalArrangement = Arrangement.spacedBy(4.dp),
            ) {
                Row(
                    Modifier.align(Alignment.CenterVertically),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    Icon(IYoungIcons.Clock, null, Modifier.size(21.dp), tint = accent)
                    Text(
                        plan.string("repeat").orEmpty(),
                        style = MaterialTheme.typography.titleSmall,
                        fontWeight = FontWeight.SemiBold,
                        color = accent,
                    )
                }
                Text(
                    plan.string("time").orEmpty(),
                    style = MaterialTheme.typography.titleLarge,
                    fontWeight = FontWeight.Bold,
                    color = c.ink,
                )
            }
            Text(
                plan.string("caption")
                    ?: listOfNotNull(plan.string("next"), plan.string("zone")).joinToString(" · "),
                style = MaterialTheme.typography.bodySmall,
                color = c.ink2,
            )
        }
        FlowRow(
            horizontalArrangement = Arrangement.spacedBy(12.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(7.dp),
            ) {
                Icon(
                    if (plan.bool("device") == true) IYoungIcons.Phone else IYoungIcons.Cloud,
                    null,
                    Modifier.size(18.dp),
                    tint = c.ink2,
                )
                Text(
                    plan.string("place").orEmpty(),
                    style = MaterialTheme.typography.bodyMedium,
                    color = c.ink,
                )
            }
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(7.dp),
            ) {
                Icon(IYoungIcons.Forward, null, Modifier.size(14.dp), tint = c.ink2)
                Icon(IYoungIcons.Chats, null, Modifier.size(18.dp), tint = c.ink2)
                Text(
                    plan.string("recipient").orEmpty(),
                    style = MaterialTheme.typography.bodyMedium,
                    color = c.ink,
                )
            }
        }
        plan.string("notice")?.let {
            Text(it, style = MaterialTheme.typography.bodySmall, color = c.ink2)
        }
    }
}
