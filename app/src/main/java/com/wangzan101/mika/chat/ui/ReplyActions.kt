@file:OptIn(androidx.compose.material3.ExperimentalMaterial3Api::class, androidx.compose.foundation.layout.ExperimentalLayoutApi::class)

package com.wangzan101.mika.chat.ui

import com.wangzan101.mika.core.model.takeWhole
import android.app.NotificationManager
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.widget.Toast
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.wangzan101.mika.R
import com.wangzan101.mika.core.agent.QuoteMessage
import com.wangzan101.mika.core.trigger.TriggerDefinition
import com.wangzan101.mika.core.trigger.TriggerSource
import com.wangzan101.mika.task.TriggerRuntime
import com.wangzan101.mika.ui.MarkdownModel
import com.wangzan101.mika.ui.components.*
import com.wangzan101.mika.ui.theme.*
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.text.DateFormat
import java.time.ZonedDateTime
import java.util.Date

private enum class Panel { Links, Checks, Reminder, More }
private fun Context.replyPrefs() = getSharedPreferences("reply_actions", Context.MODE_PRIVATE)

@Composable
internal fun ReplyHeader() {
    Row(Modifier.padding(top = 6.dp, bottom = 3.dp), verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(7.dp)) {
        WandouReplyAvatar()
        Text(stringResource(R.string.iyoung_name), style = IYoungType.Caption, fontWeight = FontWeight.Medium, color = IYoungTheme.colors.ink2)
    }
}

@Composable
internal fun ReplyActions(ex: Exchange, index: Int, thread: String?, latest: Boolean) {
    val text = ex.replyText() ?: return
    val context = LocalContext.current
    val prefs = remember(context) { context.replyPrefs() }
    val id = remember(thread, ex.runId, index, text) { ex.replyKey(thread.orEmpty(), index) }
    val reviewId = TriggerRuntime.REVIEW_PREFIX + id
    val surface = remember(text) { MobileCards.read(text) }
    val menu = LocalMessageMenu.current ?: return
    val c = IYoungTheme.colors
    val evidence = (ex.status as? ExchangeStatus.Done)?.evidence?.takeIf(String::isNotBlank)
    val reading by produceState(ReplyReading(emptyMap(), emptyList()), text) {
        value = withContext(Dispatchers.Default) { ReplyReading.from(surface.prose) }
    }
    val title = stringResource(R.string.reply_remind)
    val scope = rememberCoroutineScope()
    val uri = LocalUriHandler.current
    val calendar = remember { DateFormat.getDateTimeInstance(DateFormat.MEDIUM, DateFormat.SHORT) }
    var panel by remember(id) { mutableStateOf<Panel?>(null) }
    var saved by remember(id) { mutableStateOf(prefs.getBoolean(id, false)) }
    var reminder by remember(id) { mutableLongStateOf(prefs.getLong("at-$id", 0)) }
    var checked by remember(id) { mutableStateOf(prefs.getStringSet("check-$id", emptySet()).orEmpty().toSet()) }
    val choices = latest && thread != null && reading.checks.isNotEmpty() && !surface.cards.any { it.decision }
    fun plain() = MarkdownModel.toPlainText(surface.plain)
    fun notify(res: Int) = Toast.makeText(context, res, Toast.LENGTH_SHORT).show()
    fun toggle() {
        saved = !saved
        prefs.edit().putBoolean(id, saved).apply()
    }
    LaunchedEffect(reviewId) {
        if (reminder > 0) {
            reminder = withContext(Dispatchers.IO) {
                TriggerRuntime.list(context).firstOrNull { it.id == reviewId && it.enabled && it.reminderText != null }?.nextAtMs ?: 0L
            }
        }
    }
    fun tag(name: String) = if (latest) name else "$name-$index"
    Column(Modifier.fillMaxWidth().padding(bottom = 10.dp).testTag("reply-actions-$index")) {
        if (choices) {
            FlowRow(Modifier.fillMaxWidth().padding(vertical = 5.dp), horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                ReplyChip(R.string.reply_checklist, IYoungIcons.ListChecks, "reply-checklist") { panel = Panel.Checks }
                ReplyChip(R.string.reply_remind, IYoungIcons.Calendar, "reply-reminder") { panel = Panel.Reminder }
            }
        }
        if (reminder > System.currentTimeMillis()) {
            Row(Modifier.testTag(tag("reply-review")), verticalAlignment = Alignment.CenterVertically) {
                Text("$title · ${calendar.format(Date(reminder))}", Modifier.weight(1f), style = IYoungType.Caption, color = c.ink2)
                Text(stringResource(R.string.undo), Modifier.clickable(role = Role.Button) {
                    scope.launch {
                        runCatching { withContext(Dispatchers.IO) { TriggerRuntime.remove(context, reviewId) } }.onSuccess {
                            prefs.edit().remove("at-$id").apply(); reminder = 0
                        }.onFailure { notify(R.string.op_failed) }
                    }
                }.padding(12.dp), color = c.ink, style = IYoungType.Value)
            }
        }
        Row(Modifier.fillMaxWidth().alpha(if (latest || saved || reading.links.isNotEmpty() || evidence != null) 1f else .8f), verticalAlignment = Alignment.CenterVertically) {
            if (reading.links.isNotEmpty() || evidence != null) {
                Row(Modifier.weight(1f).heightIn(min = 44.dp).clickable(role = Role.Button) { panel = Panel.Links }.testTag(tag("reply-sources")),
                    horizontalArrangement = Arrangement.spacedBy(5.dp), verticalAlignment = Alignment.CenterVertically) {
                    Icon(IYoungIcons.Book, null, Modifier.size(16.dp), tint = c.ink2)
                    Text(stringResource(R.string.reply_sources), Modifier.weight(1f), style = IYoungType.Caption, color = c.ink2, maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
            }
            ReplyAction(IYoungIcons.Copy, R.string.chat_copy, tag("reply-copy")) {
                context.getSystemService(ClipboardManager::class.java).setPrimaryClip(ClipData.newPlainText(null, plain()))
                notify(R.string.chat_copied)
            }
            ReplyAction(IYoungIcons.Quote, R.string.chat_quote, tag("reply-quote")) { menu.quote(QuoteMessage.From.Mika, plain()) }
            if (thread != null) ReplyAction(if (saved) IYoungIcons.Check else IYoungIcons.Bookmark,
                if (saved) R.string.reply_unsave else R.string.reply_saved, tag("reply-bookmark"), ::toggle)
            ReplyAction(IYoungIcons.More, R.string.more, tag("reply-more")) { panel = Panel.More }
        }
    }
    when (panel) {
        null -> Unit
        Panel.More -> ActionSheet(null, buildList {
            add(SheetAction(stringResource(R.string.reply_share), IYoungIcons.Share) {
                val send = Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, plain())
                runCatching { context.startActivity(Intent.createChooser(send, null)) }.onFailure { notify(R.string.op_failed) }
            })
            if (reading.checks.isNotEmpty()) add(SheetAction(stringResource(R.string.reply_checklist), IYoungIcons.ListChecks) { panel = Panel.Checks })
            if (thread != null) add(SheetAction(title, IYoungIcons.Calendar) { panel = Panel.Reminder })
        }, onDismiss = { if (panel == Panel.More) panel = null })
        Panel.Links -> IYoungSheet(onDismissRequest = { panel = null }) {
            Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).navigationBarsPadding().padding(18.dp)) {
                Text(stringResource(R.string.reply_sources), style = IYoungType.Title, color = c.ink)
                if (evidence != null) Text(evidence, Modifier.padding(vertical = 12.dp), style = IYoungType.Body, color = c.ink)
                reading.links.forEach { (url, name) ->
                    Column(Modifier.fillMaxWidth().clickable(role = Role.Button) {
                        runCatching { uri.openUri(url) }.onFailure { notify(R.string.op_failed) }
                    }.padding(vertical = 12.dp)) {
                        Text(name, style = IYoungType.Value, color = c.ink)
                        Text(java.net.URI(url).host, style = IYoungType.Hint, color = c.ink2)
                    }
                }
            }
        }
        Panel.Checks -> IYoungSheet(onDismissRequest = { panel = null }) {
            Column(Modifier.fillMaxWidth().navigationBarsPadding().padding(18.dp)) {
                Text(stringResource(R.string.reply_checklist) + "   ${checked.size} / ${reading.checks.size}", style = IYoungType.Title, color = c.ink)
                Column(Modifier.weight(1f, fill = false).verticalScroll(rememberScrollState())) {
                    reading.checks.forEachIndexed { i, task ->
                        val key = i.toString()
                        Row(Modifier.fillMaxWidth().testTag("reply-check-$i").toggleable(key in checked, role = Role.Checkbox) {
                            checked = if (key in checked) checked - key else checked + key
                            prefs.edit().putStringSet("check-$id", checked).apply()
                        }.padding(vertical = 14.dp), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                            Box(Modifier.size(20.dp).border(1.dp, c.ink3, CircleShape), contentAlignment = Alignment.Center) {
                                if (key in checked) Icon(IYoungIcons.Check, null, Modifier.size(15.dp), tint = c.ink)
                            }
                            Text(task, style = IYoungType.Body, color = if (key in checked) c.ink3 else c.ink)
                        }
                    }
                }
                IYoungButton(stringResource(R.string.report_close), { panel = null }, Modifier.fillMaxWidth())
            }
        }
        Panel.Reminder -> if (thread != null) ReviewSheet(title, plain().lineSequence().firstOrNull { it.isNotBlank() }.orEmpty().takeWhole(96), reviewId, thread, calendar, { panel = null }) { time ->
            reminder = time
            prefs.edit().putLong("at-$id", time).apply()
            panel = null
        }
    }
}

@Composable
private fun ReplyAction(icon: ImageVector, label: Int, tag: String, action: () -> Unit) {
    Box(Modifier.size(44.dp).clip(CircleShape).testTag(tag).clickable(role = Role.Button, onClick = action), contentAlignment = Alignment.Center) {
        Icon(icon, stringResource(label), Modifier.size(18.dp), tint = IYoungTheme.colors.ink2)
    }
}

@Composable
private fun ReplyChip(label: Int, icon: ImageVector, tag: String, click: () -> Unit) {
    val c = IYoungTheme.colors
    Row(Modifier.clip(IYoungShapes.Pill).border(.75.dp, c.edge, IYoungShapes.Pill).testTag(tag)
        .clickable(role = Role.Button, onClick = click).padding(horizontal = 13.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        Icon(icon, null, Modifier.size(16.dp), tint = c.ink2)
        Text(stringResource(label), style = IYoungType.Caption.copy(fontSize = 14.sp), color = c.ink)
    }
}

@Composable
private fun ReviewSheet(title: String, summary: String, id: String, thread: String, format: DateFormat, dismiss: () -> Unit, saved: (Long) -> Unit) {
    val c = IYoungTheme.colors
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val times = remember { reviewDates(ZonedDateTime.now()) }
    var selected by remember { mutableIntStateOf(0) }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableIntStateOf(0) }
    IYoungSheet(onDismissRequest = { if (!busy) dismiss() }) {
        Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).navigationBarsPadding().padding(18.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Text(title, style = IYoungType.Title, color = c.ink)
            if (summary.isNotEmpty()) Text(summary, style = IYoungType.Body, color = c.ink2, maxLines = 3, overflow = TextOverflow.Ellipsis)
            times.forEachIndexed { index, time ->
                Row(Modifier.fillMaxWidth().selectable(selected == index, enabled = !busy, role = Role.RadioButton) { selected = index }.padding(vertical = 13.dp)) {
                    Text(format.format(Date(time)), Modifier.weight(1f), style = IYoungType.Body, color = c.ink)
                    if (selected == index) Icon(IYoungIcons.Check, null, Modifier.size(18.dp), tint = c.ink)
                }
            }
            if (error != 0) Text(stringResource(error), style = IYoungType.Caption, color = c.bad)
            if (!TriggerRuntime.canScheduleExactly(context)) Text(stringResource(R.string.plans_screen_off_row), style = IYoungType.Caption, color = c.ink2)
            IYoungButton(stringResource(R.string.reply_confirm), {
                if (!context.getSystemService(NotificationManager::class.java).areNotificationsEnabled()) {
                    error = R.string.reply_notification
                } else if (!busy) {
                    busy = true
                    val time = times[selected]
                    scope.launch {
                        try {
                            withContext(Dispatchers.IO) {
                                require(time > System.currentTimeMillis())
                                TriggerRuntime.schedule(context, TriggerDefinition(id, thread, title, time, reminderText = title, source = TriggerSource.User))
                            }
                            saved(time)
                        } catch (_: Exception) { error = R.string.op_failed } finally { busy = false }
                    }
                }
            }, Modifier.fillMaxWidth().testTag("reply-confirm"), enabled = !busy)
            IYoungButton(stringResource(R.string.cancel), dismiss, Modifier.fillMaxWidth(), kind = ButtonKind.Tonal, enabled = !busy)
        }
    }
}

@Composable
internal fun SavedReplies(thread: String, turns: List<Exchange>, jump: (Int) -> Unit, dismiss: () -> Unit) {
    val prefs = LocalContext.current.replyPrefs()
    val saved = remember(turns, thread) { turns.mapIndexedNotNull { index, ex ->
        val text = ex.replyText() ?: return@mapIndexedNotNull null
        if (prefs.getBoolean(ex.replyKey(thread, index), false)) index to text else null
    } }
    ActionSheet(stringResource(if (saved.isEmpty()) R.string.reply_none else R.string.reply_marks),
        saved.map { (index, raw) -> SheetAction(MarkdownModel.toPlainText(MobileCards.read(raw).plain).takeWhole(100), IYoungIcons.Bookmark) { jump(index) } },
        onDismiss = dismiss)
}
