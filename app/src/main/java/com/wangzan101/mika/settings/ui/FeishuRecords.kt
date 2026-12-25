package com.wangzan101.mika.settings.ui

import com.wangzan101.mika.core.model.takeWhole
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.scale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.wangzan101.mika.R
import com.wangzan101.mika.chat.ui.CardBadge
import com.wangzan101.mika.chat.ui.CardFact
import com.wangzan101.mika.chat.ui.cardTone
import com.wangzan101.mika.enterprise.*
import com.wangzan101.mika.ui.components.ButtonKind
import com.wangzan101.mika.ui.components.ButtonSize
import com.wangzan101.mika.ui.components.GroupCard
import com.wangzan101.mika.ui.components.IYoungButton
import com.wangzan101.mika.ui.components.RowChevron
import kotlinx.serialization.json.*

@Composable
internal fun FeishuMark(modifier: Modifier) {
    Canvas(modifier.background(Color(0x190282FC), RoundedCornerShape(30))) {
        scale(size.width / 40f, size.height / 40f, Offset.Zero) {
            drawPath(
                Path().apply {
                    moveTo(6f, 12f)
                    lineTo(18f, 15f)
                    lineTo(24f, 29f)
                    lineTo(16f, 27f)
                    quadraticTo(13f, 26f, 12f, 23f)
                    close()
                },
                Color(0xff2053d9),
            )
            drawPath(
                Path().apply {
                    moveTo(14f, 21f)
                    lineTo(27f, 9f)
                    quadraticTo(30f, 7f, 35f, 7f)
                    lineTo(25f, 26f)
                    quadraticTo(23f, 30f, 20f, 30f)
                    close()
                },
                Color(0xff0282fc),
            )
            drawPath(
                Path().apply {
                    moveTo(7f, 17f)
                    lineTo(20f, 25f)
                    quadraticTo(28f, 29f, 33f, 18f)
                    quadraticTo(31f, 34f, 18f, 32f)
                    quadraticTo(11f, 31f, 7f, 17f)
                },
                Color(0xff00bda0),
            )
        }
    }
}

@Composable
internal fun FeishuEntry(open: () -> Unit) {
    Row(
        Modifier.fillMaxWidth()
            .clickable(role = Role.Button, onClick = open)
            .padding(horizontal = 16.dp, vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        FeishuMark(Modifier.size(36.dp))
        Column(Modifier.weight(1f)) {
            Text(stringResource(R.string.im_feishu), style = MaterialTheme.typography.titleMedium)
            Text(
                stringResource(R.string.im_intro),
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
        RowChevron()
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun FeishuTaskRow(
    task: JsonObject,
    enabled: Boolean,
    post: (String, JsonObject) -> Unit,
    download: (String, JsonObject) -> Unit,
) {
    val context = LocalContext.current
    val id = task.string("task_id") ?: return
    val delivery = task.obj("delivery")
    var expanded by remember(id) { mutableStateOf(false) }
    val state = task.string("execution")
    val canRetry = delivery?.bool("can_retry") == true
    GroupCard {
        Column(Modifier.fillMaxWidth().padding(horizontal = 16.dp)) {
            Column(
                Modifier.fillMaxWidth()
                    .clickable(
                        role = Role.Button,
                        onClickLabel =
                            stringResource(if (expanded) R.string.collapse else R.string.expand),
                    ) {
                        expanded = !expanded
                    }
                    .padding(vertical = 14.dp),
                verticalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                Text(
                    task.string("text").orEmpty().ifBlank { "#" + id.takeWhole(8) },
                    maxLines = if (expanded) Int.MAX_VALUE else 2,
                    overflow = TextOverflow.Ellipsis,
                    style = MaterialTheme.typography.titleMedium,
                )
                Row(verticalAlignment = Alignment.CenterVertically) {
                    FlowRow(
                        modifier = Modifier.weight(1f),
                        horizontalArrangement = Arrangement.spacedBy(6.dp),
                        verticalArrangement = Arrangement.spacedBy(6.dp),
                    ) {
                        CardBadge(context.stageLabel(state).orEmpty(), "execution", cardTone(state))
                        if (delivery != null && (delivery.string("kind") == "result" || canRetry)) {
                            CardBadge(
                                stringResource(R.string.im_delivery) +
                                    " · " +
                                    context.stageLabel(delivery.string("status")),
                                "destination",
                                cardTone(delivery.string("status")),
                            )
                        }
                    }
                    Spacer(Modifier.width(6.dp))
                    Text(
                        stringResource(if (expanded) R.string.collapse else R.string.expand),
                        style = MaterialTheme.typography.labelMedium,
                        color = MaterialTheme.colorScheme.primary,
                    )
                }
            }
            if (expanded) {
                HorizontalDivider()
                Column(
                    Modifier.fillMaxWidth().padding(vertical = 12.dp),
                    verticalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    task.string("result")?.takeIf(String::isNotBlank)?.let {
                        SelectionContainer { Text(it) }
                    }
                    val problems =
                        listOfNotNull(
                                context.stageLabel(task.string("reason")),
                                context.stageLabel(delivery?.string("reason")),
                            )
                            .filter { it.isNotBlank() }
                            .distinct()
                    if (problems.isNotEmpty())
                        Text(problems.joinToString(" · "), color = MaterialTheme.colorScheme.error)
                    Text("#" + id.takeWhole(8), style = MaterialTheme.typography.labelSmall)
                    if (
                        state in
                            listOf(
                                "accepted",
                                "running",
                                "resuming",
                                "waiting_device",
                                "waiting_answer",
                            )
                    )
                        TextButton(
                            enabled = enabled,
                            onClick = {
                                post(
                                    "tasks/$id/stop",
                                    buildJsonObject { put("version", task.number("version")) },
                                )
                            },
                        ) {
                            Text(stringResource(R.string.im_stop))
                        }
                    if (canRetry)
                        IYoungButton(
                            stringResource(R.string.im_resend),
                            size = ButtonSize.Medium,
                            maxLines = 3,
                            kind = ButtonKind.Tonal,
                            enabled = enabled,
                            onClick = {
                                post(
                                    "tasks/$id/redeliver",
                                    buildJsonObject {
                                        put("version", task.number("version"))
                                        put("delivery_id", delivery?.string("id"))
                                    },
                                )
                            },
                        )
                    task.items("files").forEach { f ->
                        TextButton(enabled = enabled, onClick = { download(id, f) }) {
                            Text(f.required("name"))
                        }
                    }
                }
            }
        }
    }
}

@Composable
internal fun ScheduleRow(
    plan: JsonObject,
    enabled: Boolean,
    post: (String, JsonObject) -> Unit,
    onCancel: () -> Unit,
) {
    val context = LocalContext.current
    val id = plan.string("plan_id") ?: return
    val state = plan.string("state")
    val preview = plan.string("preview_id").orEmpty()
    val target = plan.obj("target")
    val action =
        when {
            preview.isNotBlank() -> "confirm" to R.string.im_confirm
            state == "active" -> "pause" to R.string.im_pause
            state == "draft" -> "resume-preview" to R.string.im_preview
            state == "paused" -> "resume-preview" to R.string.im_resume
            state == "missed" -> "makeup-preview" to R.string.im_makeup
            else -> null
        }
    GroupCard {
        Column(
            Modifier.fillMaxWidth().padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            Text(plan.string("text").orEmpty(), style = MaterialTheme.typography.titleMedium)
            CardBadge(context.stageLabel(state).orEmpty(), "calendar", cardTone(state))
            val schedule =
                listOfNotNull(
                        context.stageLabel(plan.string("frequency")),
                        plan.string("local_time"),
                        plan.string("zone"),
                    )
                    .joinToString(" · ")
            val next = plan.string("next_due_at")?.let { localTime(it, plan.string("zone")) }
            CardFact(listOfNotNull(schedule, next).joinToString("\n"), "clock")
            if (target != null)
                CardFact(
                    listOfNotNull(
                            target.string("name") ?: context.stageLabel(target.string("kind")),
                            target.string("device_id")?.takeWhole(6),
                        )
                        .joinToString(" · "),
                    if (target.string("kind") == "device") "device" else "cloud",
                    "neutral",
                )
            Text(stringResource(R.string.im_recipient), style = MaterialTheme.typography.bodySmall)
            if (action != null)
                Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    IYoungButton(
                        stringResource(action.second),
                        size = ButtonSize.Medium,
                        maxLines = 3,
                        kind = ButtonKind.Tonal,
                        enabled = enabled,
                        onClick = {
                            post(
                                "plans/$id/" + action.first,
                                buildJsonObject {
                                    put("version", plan.number("version"))
                                    put("preview_id", preview)
                                },
                            )
                        },
                    )
                    TextButton(enabled = enabled, onClick = onCancel) {
                        Text(
                            stringResource(R.string.cancel),
                            color = MaterialTheme.colorScheme.error,
                        )
                    }
                }
        }
    }
}
