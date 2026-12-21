package com.wangzan101.mika.chat.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.wangzan101.mika.R
import com.wangzan101.mika.enterprise.string
import com.wangzan101.mika.ui.components.ButtonSize
import com.wangzan101.mika.ui.components.IYoungButton
import com.wangzan101.mika.ui.theme.IYoungIcons
import com.wangzan101.mika.ui.theme.IYoungTheme
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject

// Presentation only. Routing, authorization and downloads belong to the host.
internal val FunctionShape = RoundedCornerShape(20.dp)
internal val ActionShape = RoundedCornerShape(12.dp)
internal val InsetShape = RoundedCornerShape(14.dp)

@Composable
internal fun Modifier.functionSurface(): Modifier {
    val c = IYoungTheme.colors
    return this.clip(FunctionShape)
        .background(c.surface)
        .border(1.dp, c.ink.copy(alpha = .12f), FunctionShape)
}

@Composable
internal fun cardTint(tone: String? = null): Color {
    val c = IYoungTheme.colors
    return when (tone) {
        "warning" -> if (c.isDark) Color(0xFFFFB563) else Color(0xFFA84D05)
        "success" -> if (c.isDark) Color(0xFF6BDAC1) else Color(0xFF08754F)
        "neutral" -> c.ink2
        else -> if (c.isDark) Color(0xFF80C2FF) else Color(0xFF175CC2)
    }
}

private fun cardIcon(symbol: String?, tone: String? = null) =
    when (symbol) {
        "device" -> IYoungIcons.Desktop
        "destination",
        "answer" -> IYoungIcons.Chats
        "cloud" -> IYoungIcons.Cloud
        "task" -> IYoungIcons.ListChecks
        "calendar" -> IYoungIcons.Calendar
        "clock" -> IYoungIcons.Clock
        "create" -> IYoungIcons.Plus
        "execution" ->
            when (tone) {
                "success" -> IYoungIcons.Check
                "warning" -> IYoungIcons.Info
                else -> IYoungIcons.Clock
            }
        "stop" -> IYoungIcons.Stop
        "file" -> IYoungIcons.Doc
        "next" -> IYoungIcons.Arrow
        else -> IYoungIcons.Info
    }

@Composable
internal fun CardFact(text: String, symbol: String, tone: String? = null) {
    val color = cardTint(tone)
    Row(
        Modifier.fillMaxWidth().background(color.copy(alpha = .09f), InsetShape).padding(12.dp),
        horizontalArrangement = Arrangement.spacedBy(9.dp),
    ) {
        Icon(cardIcon(symbol, tone), null, Modifier.size(20.dp), tint = color)
        Text(
            text,
            style = MaterialTheme.typography.bodyMedium,
            fontWeight = FontWeight.Medium,
            color = color,
        )
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun DialogueSummary(panel: JsonObject) {
    Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Text(
            panel.string("heading").orEmpty(),
            Modifier.padding(bottom = 3.dp),
            style = MaterialTheme.typography.titleLarge,
            fontWeight = FontWeight.Bold,
            color = IYoungTheme.colors.ink,
        )
        val rows = (panel["rows"] as? JsonArray)?.filterIsInstance<JsonObject>().orEmpty()
        val task = rows.any { it.string("symbol") == "execution" }
        val (status, details) =
            rows.partition { task && it.string("symbol") in listOf("execution", "destination") }
        if (status.isNotEmpty())
            FlowRow(
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                verticalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                status.forEach { row ->
                    CardBadge(
                        row.string("text").orEmpty(),
                        row.string("symbol").orEmpty(),
                        row.string("tone"),
                    )
                }
            }
        details.forEach { row ->
            val text = row.string("text").orEmpty()
            if (row.string("tone") == "neutral")
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    Icon(
                        cardIcon(row.string("symbol")),
                        null,
                        Modifier.size(18.dp),
                        tint = IYoungTheme.colors.ink2,
                    )
                    Text(
                        text,
                        style = MaterialTheme.typography.bodyMedium,
                        color = IYoungTheme.colors.ink2,
                    )
                }
            else CardFact(text, row.string("symbol").orEmpty(), row.string("tone"))
        }
        panel.string("result")?.takeIf { it.isNotBlank() }?.let { CardResult(it) }
    }
}

@Composable
internal fun CardPrimary(
    label: String,
    enabled: Boolean,
    modifier: Modifier = Modifier,
    onClick: () -> Unit,
) {
    IYoungButton(
        label,
        onClick,
        modifier.fillMaxWidth().heightIn(min = 48.dp),
        size = ButtonSize.Medium,
        enabled = enabled,
        maxLines = 3,
    )
}

@Composable
internal fun DialogueAction(
    label: String,
    action: JsonObject? = null,
    enabled: Boolean = true,
    onClick: () -> Unit,
) {
    val c = IYoungTheme.colors
    val style = action?.string("style")
    if (style == "primary") {
        CardPrimary(label, enabled, onClick = onClick)
        return
    }
    val danger = style == "danger"
    val tint = if (danger) MaterialTheme.colorScheme.error else cardTint(action?.string("tone"))
    Row(
        Modifier.fillMaxWidth()
            .clip(ActionShape)
            .background(c.ink.copy(alpha = .055f))
            .clickable(enabled = enabled, role = Role.Button, onClick = onClick)
            .heightIn(min = 48.dp)
            .padding(horizontal = 12.dp, vertical = 7.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Icon(
            cardIcon(if (action == null) "file" else action.string("symbol")),
            null,
            Modifier.size(20.dp),
            tint = tint,
        )
        Column(Modifier.weight(1f)) {
            Text(
                action?.string("name") ?: label,
                style = MaterialTheme.typography.bodyMedium,
                fontWeight = FontWeight.Medium,
                color = if (danger) tint else c.ink,
            )
            action?.string("reference")?.let {
                Text(it, style = MaterialTheme.typography.bodySmall, color = c.ink2)
            }
        }
        action?.string("badge")?.let {
            Text(
                it,
                Modifier.widthIn(max = 112.dp)
                    .background(tint.copy(alpha = .1f), RoundedCornerShape(12.dp))
                    .padding(horizontal = 7.dp, vertical = 4.dp),
                style = MaterialTheme.typography.labelMedium,
                color = tint,
            )
        }
        Icon(
            when {
                action == null -> IYoungIcons.Download
                style == "input" -> IYoungIcons.Edit
                else -> IYoungIcons.Chevron
            },
            null,
            Modifier.size(16.dp),
            tint = c.ink2,
        )
    }
}

@Composable
internal fun DialogueShortcuts(
    items: List<JsonObject>,
    menu: Boolean,
    enabled: Boolean,
    select: (JsonObject) -> Unit,
) {
    val scale = androidx.compose.ui.platform.LocalDensity.current.fontScale
    BoxWithConstraints(Modifier.fillMaxWidth()) {
        val gap = 8.dp
        val stacked = maxWidth < (if (menu) 125.dp else 82.dp) * items.size * scale
        val width = if (stacked) maxWidth else (maxWidth - gap * (items.size - 1)) / items.size
        val tiles: @Composable () -> Unit = {
            items.forEach { item ->
                Row(
                    Modifier.width(width)
                        .clip(ActionShape)
                        .background(cardTint().copy(alpha = .09f))
                        .clickable(enabled = enabled, role = Role.Button) { select(item) }
                        .heightIn(min = 48.dp)
                        .padding(6.dp),
                    horizontalArrangement =
                        Arrangement.spacedBy(6.dp, Alignment.CenterHorizontally),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    if (menu)
                        Icon(
                            cardIcon(item.string("symbol")),
                            null,
                            Modifier.size(18.dp),
                            tint = cardTint(),
                        )
                    Text(
                        item.string("label").orEmpty(),
                        color = cardTint(),
                        style = MaterialTheme.typography.titleSmall,
                        fontWeight = FontWeight.SemiBold,
                    )
                }
            }
        }
        if (stacked) Column(verticalArrangement = Arrangement.spacedBy(gap)) { tiles() }
        else Row(horizontalArrangement = Arrangement.spacedBy(gap)) { tiles() }
    }
}

@Composable
private fun CardResult(text: String) {
    var expanded by remember(text) { mutableStateOf(false) }
    var overflow by remember(text) { mutableStateOf(false) }
    Column(Modifier.fillMaxWidth()) {
        Text(
            text,
            Modifier.padding(vertical = 3.dp),
            style = MaterialTheme.typography.bodyMedium,
            color = IYoungTheme.colors.ink,
            maxLines = if (expanded) Int.MAX_VALUE else 3,
            overflow = TextOverflow.Ellipsis,
            onTextLayout = { if (!expanded) overflow = it.hasVisualOverflow },
        )
        if (expanded || overflow)
            TextButton(onClick = { expanded = !expanded }) {
                Text(
                    stringResource(if (expanded) R.string.collapse else R.string.expand),
                    color = cardTint(),
                )
            }
    }
}

internal fun cardTone(state: String?) =
    when (state) {
        "failed",
        "uncertain",
        "blocked",
        "waiting_device",
        "waiting_answer",
        "missed" -> "warning"
        "succeeded",
        "active",
        "sent" -> "success"
        "stopped",
        "paused",
        "cancelled",
        "consumed" -> "neutral"
        else -> "info"
    }

@Composable
internal fun CardBadge(text: String, symbol: String, tone: String?) {
    val tint = cardTint(tone)
    Row(
        Modifier.background(tint.copy(alpha = .10f), RoundedCornerShape(10.dp))
            .padding(horizontal = 10.dp, vertical = 6.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(5.dp),
    ) {
        Icon(cardIcon(symbol, tone), null, Modifier.size(16.dp), tint = tint)
        Text(text, style = MaterialTheme.typography.labelLarge, color = tint)
    }
}
