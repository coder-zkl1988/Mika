package com.wangzan101.mika.chat.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.wangzan101.mika.R
import com.wangzan101.mika.core.frontdesk.DeskStep
import com.wangzan101.mika.core.frontdesk.DeskTaskPhase
import com.wangzan101.mika.core.frontdesk.DeskTaskView
import com.wangzan101.mika.core.frontdesk.deskLine
import com.wangzan101.mika.core.run.record.RunEvent
import com.wangzan101.mika.i18n.tr
import com.wangzan101.mika.ui.components.GlassTaskCard
import com.wangzan101.mika.ui.theme.IYoungIcons
import com.wangzan101.mika.ui.theme.IYoungShapes
import com.wangzan101.mika.ui.theme.IYoungTheme
import com.wangzan101.mika.ui.theme.IYoungType

/** 卡片展开时最多列出最近这么多步,更早的收成一行「前面还有 N 步」,全程看「查看过程」。 */
private const val CARD_STEPS_SHOWN = 6

/**
 * 前台派出的每件事在发起它那一轮下面一张卡片(行 key 见 [deskCardKey]),画法见 [TaskCard]、[TaskDoneRow]。
 * 卡片按 [DeskTaskView] 画:步骤是任务实际做过的事(见 [deskActionSteps]),要你处理时问题和按钮在卡里([DeskNeedCard] 内嵌)。
 */
internal fun LazyListScope.deskTaskCards(
    cards: List<DeskTaskView>, highlightKey: String?, reduceMotion: Boolean, vm: ChatViewModel, onDetail: (String) -> Unit,
) {
    cards.forEach { view ->
        val key = deskCardKey(view.taskId)
        item(key) {
            JumpHighlight(highlightKey == key, reduceMotion) {
                if (view.inProgress) DeskTaskCard(view, key, reduceMotion, vm, onDetail)
                else TaskDoneRow(view.title, view.state, key) { onDetail(view.taskId) }
            }
        }
    }
}

@Composable
private fun DeskTaskCard(view: DeskTaskView, key: String, reduceMotion: Boolean, vm: ChatViewModel, onDetail: (String) -> Unit) {
    val needsYou = view.state == DeskTaskPhase.NeedsYou && view.need != null
    // 问题和确认按钮始终在卡片内可见，不在标题下重复一次问题。
    val line = when (view.state) {
        DeskTaskPhase.NeedsYou -> if (needsYou) null else view.line ?: deskPhaseStyle(view).label
        DeskTaskPhase.Queued -> deskPhaseStyle(view).label
        DeskTaskPhase.Running -> view.chatProgress
        else -> view.line
    }
    TaskCard(
        key, view.taskId, view.title, view.state, line, view.jumpTo?.let { to -> { vm.openConversation(to) } }, view.startedAt, view.actions,
        reduceMotion, onStop = { vm.cancelDeskTask(view.taskId) }, onDetail = { onDetail(view.taskId) },
        need = if (needsYou) ({ DeskNeedCard(view, needCardKey(view.taskId), { vm.answerDeskTask(view.taskId, it) }, { vm.cancelDeskTask(view.taskId) }, vm) }) else null,
    )
}

/**
 * 在做、排队时只显示状态点、名字和当前进展。点卡头才显示用时和最近的操作。
 * [line] 为 null 时不回填内部动作。[onLine] 给了时这一句点得动。
 * 只有要你处理时带颜色:橙点、橙描边、橙字,[need] 是卡里内嵌的问题和按钮。底下「停止」「查看过程」;[onDetail] 为 null 时不给「查看过程」。
 */
@Composable
internal fun TaskCard(
    key: String, stateKey: String, title: String, phase: DeskTaskPhase, line: String?, onLine: (() -> Unit)?,
    startedAt: Long?, steps: List<DeskStep>, reduceMotion: Boolean,
    onStop: () -> Unit, onDetail: (() -> Unit)?, need: (@Composable () -> Unit)?,
) {
    val c = IYoungTheme.colors
    val waiting = phase == DeskTaskPhase.NeedsYou
    var expanded by rememberSaveable(stateKey) { mutableStateOf(false) }
    val showSteps = expanded && steps.isNotEmpty()
    val shape = IYoungShapes.Card
    GlassTaskCard(
        Modifier.fillMaxWidth().padding(bottom = ReplyGap).testTag(key)
            .then(if (need != null) Modifier.border(1.dp, c.warnSolid, shape) else Modifier),
    ) {
        Row(
            Modifier.fillMaxWidth().testTag("$key-toggle")
                .clickable(
                    enabled = steps.isNotEmpty(),
                    role = Role.Button,
                    onClickLabel = stringResource(if (expanded) R.string.desk_tray_collapse else R.string.desk_tray_expand),
                ) { expanded = !expanded }
                .padding(start = 14.dp, end = 12.dp, top = 12.dp, bottom = 10.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            StatusDot(phase, reduceMotion)
            Column(Modifier.weight(1f)) {
                Text(
                    title, style = IYoungType.BodyStrong.copy(fontSize = 15.sp, lineHeight = 20.sp),
                    color = c.ink, maxLines = 1, overflow = TextOverflow.Ellipsis,
                )
                val repeated = line == title || (showSteps && line == steps.last().text)
                if (!line.isNullOrBlank() && (!repeated || onLine != null)) Text(
                    line,
                    Modifier.padding(top = 1.dp).then(onLine?.let { Modifier.clickable(role = Role.Button, onClick = it) } ?: Modifier),
                    // 此刻这一步是任务写的原话(App 名、标题都在),最多折两行
                    style = TrayText, color = if (waiting) c.warn else c.ink2,
                    maxLines = 2, overflow = TextOverflow.Ellipsis,
                )
            }
            if (showSteps && startedAt != null) {
                Text(ChatCopy.clock((rememberNow() - startedAt).coerceAtLeast(0L)), style = ClockText, color = c.ink3, maxLines = 1)
            }
            // 有步骤才有东西可展开
            if (steps.isNotEmpty()) Icon(IYoungIcons.Chevron, null, Modifier.size(16.dp).rotate(if (expanded) 90f else -90f), tint = c.ink3)
        }
        if (need != null) {
            Box(Modifier.fillMaxWidth().padding(start = 14.dp, end = 14.dp, bottom = 10.dp)) {
                CompositionLocalProvider(LocalNeedInline provides true) { need() }
            }
        }
        if (showSteps) {
            val earlier = (steps.size - CARD_STEPS_SHOWN).coerceAtLeast(0)
            Column(Modifier.fillMaxWidth().padding(start = 14.dp, end = 14.dp, bottom = 6.dp)) {
                if (earlier > 0) {
                    Text(
                        stringResource(R.string.desk_card_earlier, earlier), Modifier.padding(start = 18.dp, bottom = 2.dp),
                        style = IYoungType.Hint, color = c.ink3,
                    )
                }
                val shown = steps.takeLast(CARD_STEPS_SHOWN)
                shown.forEachIndexed { i, step ->
                    DeskStepRow(step, startedAt, first = i == 0, last = i == shown.lastIndex, waiting = waiting)
                }
            }
        }
        HorizontalDivider(thickness = 0.5.dp, color = c.hair)
        Row(Modifier.fillMaxWidth().padding(horizontal = 14.dp), horizontalArrangement = Arrangement.SpaceBetween) {
            Text(
                stringResource(R.string.desk_tray_stop),
                Modifier.clip(IYoungShapes.Pill).clickable(role = Role.Button, onClick = onStop).padding(vertical = 9.dp),
                style = TrayText, fontWeight = FontWeight.Medium, color = c.ink2,
            )
            if (onDetail != null) Text(
                stringResource(R.string.desk_card_detail),
                Modifier.clip(IYoungShapes.Pill).clickable(role = Role.Button, onClick = onDetail).padding(vertical = 9.dp),
                style = TrayText, fontWeight = FontWeight.Medium, color = c.ink2,
            )
        }
    }
}

/** 正文和交付物已经给出结果时，只在后面保留查看过程的入口。 */
internal fun LazyListScope.taskDetailLink(key: String, highlightKey: String?, reduceMotion: Boolean, actions: @Composable () -> Unit, onDetail: () -> Unit) {
    item(key) {
        JumpHighlight(highlightKey == key, reduceMotion) {
            Text(
                stringResource(R.string.desk_card_detail),
                Modifier.testTag(key).clip(IYoungShapes.Chip).clickable(role = Role.Button, onClick = onDetail)
                    .padding(horizontal = 2.dp, vertical = 8.dp),
                style = TrayText, color = IYoungTheme.colors.ink3,
            )
        }
        actions()
    }
}

/** 尚无结果正文、失败或取消时，保留任务名和结局。 */
@Composable
internal fun TaskDoneRow(title: String, phase: DeskTaskPhase, key: String, onDetail: (() -> Unit)?) {
    val c = IYoungTheme.colors
    val style = deskPhaseStyle(phase)
    val ok = phase == DeskTaskPhase.Done
    Row(
        Modifier.fillMaxWidth().padding(start = 2.dp, bottom = ReplyGap - 4.dp).testTag(key)
            .clip(IYoungShapes.Chip).then(onDetail?.let { Modifier.clickable(role = Role.Button, onClick = it) } ?: Modifier)
            .padding(vertical = 4.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Box(Modifier.size(18.dp).background(c.fill, CircleShape), contentAlignment = Alignment.Center) {
            Icon(if (ok) IYoungIcons.Check else IYoungIcons.Close, null, Modifier.size(11.dp), tint = c.ink2)
        }
        // 名字太长时只截名字,「· 结局」总在
        Row(Modifier.weight(1f), verticalAlignment = Alignment.CenterVertically) {
            Text(title, Modifier.weight(1f, fill = false), style = TrayText, color = c.ink2, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Text(" · ${style.label}", style = TrayText, color = c.ink2, maxLines = 1)
        }
        if (onDetail != null) Text(stringResource(R.string.desk_card_detail), style = TrayText, color = c.ink2, maxLines = 1)
    }
}

/**
 * 任务实际做过的事列成卡片上的几步:用聊天页一问一答同一套说法([ChatReduce.rows],也是运行过程页的工具说法),
 * 每步带这一步开始的时间。没做过事为空。
 */
internal fun deskActionSteps(
    activities: List<RunEvent.Activity>, toolLabel: (String) -> String, appLabel: (String) -> String,
): List<DeskStep> {
    if (activities.isEmpty()) return emptyList()
    val startedAt = activities.groupBy { it.step }.mapValues { (_, list) -> list.first().atMs }
    val ex = Exchange("", emptyList(), ExchangeStatus.Working, live = true, activities = activities)
    // ToolLabels 不认识的工具会原样返回内部名字。
    val rows = ChatReduce.rows(ex, { name -> toolLabel(name).takeUnless { it == name } ?: tr(R.string.confirm_other) }, appLabel)
    return rows.mapNotNull { row ->
        val failed = row.subtitle.isNotBlank()
        val text = if (failed) "${row.title} · ${row.subtitle}" else row.title
        deskLine(text)?.let { DeskStep(it, startedAt[row.step] ?: 0L, failed, row.step) }
    }
}
