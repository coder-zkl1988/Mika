package com.wangzan101.mika.chat.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.foundation.selection.selectable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.unit.dp
import com.wangzan101.mika.R
import com.wangzan101.mika.ui.theme.IYoungIcons
import com.wangzan101.mika.ui.theme.IYoungTheme
import com.wangzan101.mika.ui.theme.IYoungType
import kotlin.math.abs

internal data class CardInteraction(val next: String? = null, val send: ((String) -> Unit)? = null)

@Composable
internal fun MobileCardList(
    surface: MobileSurface, interaction: CardInteraction = CardInteraction(),
    hasFiles: Boolean = false, modifier: Modifier = Modifier,
) {
    if (surface.cards.isEmpty() || (hasFiles && surface.cards.size == 1 && surface.delivery != null)) return
    Column(modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        for (card in surface.cards) key(card.id) {
            if (card.component != "Delivery" || !hasFiles) MobileCardView(card, interaction)
        }
    }
}

@Composable
internal fun MobileCardView(card: MobileCard, interaction: CardInteraction = CardInteraction(), files: (@Composable () -> Unit)? = null) {
    val c = IYoungTheme.colors
    val shape = RoundedCornerShape(16.dp)
    val icon = when (card.component) {
        "Weather" -> IYoungIcons.Cloud
        "Confirmation" -> IYoungIcons.Shield
        "Progress" -> IYoungIcons.Clock
        "Data" -> IYoungIcons.Chart
        "Delivery" -> IYoungIcons.Doc
        else -> IYoungIcons.ListChecks
    }
    Column(
        Modifier.fillMaxWidth().testTag("a2ui-" + card.component).background(c.surface, shape)
            .border(1.dp, c.ink.copy(alpha = .12f), shape).padding(16.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(9.dp)) {
            Box(Modifier.size(30.dp).background(c.neutralSoft, RoundedCornerShape(10.dp)), contentAlignment = Alignment.Center) {
                Icon(icon, null, Modifier.size(17.dp), tint = c.ink)
            }
            Text(card.title, Modifier.weight(1f), style = IYoungType.BodyStrong, color = c.ink)
            if (card.component == "Progress") Text("${card.completed} / ${card.labels.size}", style = IYoungType.Caption, color = c.ink2)
        }
        if (card.summary.isNotEmpty()) Text(card.summary, style = IYoungType.Caption, color = c.ink2)
        when (card.component) {
            "Weather" -> {
                Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    Text(card.value(0), style = IYoungType.LargeTitle, color = c.ink)
                    Text(card.value(1) + " – " + card.value(2), style = IYoungType.Body, color = c.ink2)
                }
            }
            "Progress" -> {
                Meter(card.completed.toFloat() / card.labels.size)
                card.labels.forEachIndexed { i, label ->
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        val done = i < card.completed
                        Box(Modifier.size(21.dp).background(if (done) Lime else c.neutralSoft, CircleShape), contentAlignment = Alignment.Center) {
                            if (done) Icon(IYoungIcons.Check, null, Modifier.size(13.dp), tint = Color.Black)
                            else Text((i + 1).toString(), style = IYoungType.Hint, color = c.ink2)
                        }
                        Text(label, style = if (i == card.completed) IYoungType.BodyStrong else IYoungType.Body, color = if (i > card.completed) c.ink3 else c.ink)
                    }
                }
            }
            "Data" -> {
                val max = card.values.maxOf { abs(it) }.takeIf { it > 0 } ?: 1.0
                card.labels.forEachIndexed { i, label ->
                    Column(verticalArrangement = Arrangement.spacedBy(5.dp)) {
                        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                            Text(label, Modifier.weight(1f), style = IYoungType.Caption, color = c.ink2)
                            Text(card.value(i), Modifier.widthIn(max = 155.dp), style = IYoungType.BodyStrong, color = c.ink)
                        }
                        Meter((abs(card.values[i]) / max).toFloat(), card.values[i] < 0)
                    }
                }
            }
            "Delivery" -> if (files != null) files() else Text(AttachCopy.GONE, style = IYoungType.Caption, color = c.ink3)
            else -> Decision(card, interaction)
        }
    }
}

private val Lime = Color(0xffa9ea6a)

@Composable
private fun Meter(value: Float, negative: Boolean = false) {
    val c = IYoungTheme.colors
    Box(Modifier.fillMaxWidth().height(7.dp).background(c.neutralSoft, CircleShape)) {
        Box(Modifier.fillMaxWidth(value).fillMaxHeight().background(if (negative) c.warn else Lime, CircleShape))
    }
}

@Composable
private fun Decision(card: MobileCard, interaction: CardInteraction) {
    val c = IYoungTheme.colors
    val locked = interaction.send == null
    var bits by rememberSaveable(card) { mutableIntStateOf(0) }
    val selected = if (locked) card.selected(interaction.next) else card.labels.indices.filter { bits and (1 shl it) != 0 }.toSet()
    card.labels.forEachIndexed { index, label ->
        val chosen = index in selected
        val shape = RoundedCornerShape(12.dp)
        val mask = 1 shl index
        val action = if (card.multiple) {
            Modifier.toggleable(chosen, enabled = !locked, role = Role.Checkbox) { bits = bits xor mask }
        } else {
            Modifier.selectable(chosen, enabled = !locked, role = Role.RadioButton) { bits = mask }
        }
        Row(
            Modifier.fillMaxWidth().heightIn(min = 46.dp).background(if (chosen) Lime.copy(alpha = .17f) else c.neutralSoft, shape)
                .testTag("a2ui-option-$index").then(action).padding(horizontal = 12.dp, vertical = 9.dp),
            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            val marker = if (card.multiple) RoundedCornerShape(5.dp) else CircleShape
            Box(Modifier.size(19.dp).background(if (chosen) Lime else Color.Transparent, marker)
                .border(1.dp, if (chosen) Lime else c.ink3, marker), contentAlignment = Alignment.Center) {
                if (chosen) Icon(IYoungIcons.Check, null, Modifier.size(13.dp), tint = Color.Black)
            }
            Text(label, style = IYoungType.Body, color = if (locked && !chosen) c.ink3 else c.ink)
        }
    }
    if (!locked) Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.End) {
        TextButton(onClick = { interaction.send?.invoke(card.reply(selected)) }, enabled = selected.isNotEmpty(),
            modifier = Modifier.testTag("a2ui-send")) {
            Text(stringResource(R.string.chat_send), style = IYoungType.BodyStrong, color = if (selected.isEmpty()) c.ink3 else c.ink)
        }
    }
}

internal fun ChatUi.canSendCardReply(): Boolean = composer == ComposerMode.Idle && editing == null &&
    input.isEmpty() && attachments.isEmpty() && quote == null && !importing && sharedDraft == null && pendingSharedDraft == null &&
    exchanges.lastOrNull()?.status is ExchangeStatus.Done
