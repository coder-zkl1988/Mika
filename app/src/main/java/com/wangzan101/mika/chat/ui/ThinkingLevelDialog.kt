package com.wangzan101.mika.chat.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Icon
import androidx.compose.ui.Alignment
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.text.style.TextOverflow
import com.wangzan101.mika.ui.theme.IYoungIcons
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.wangzan101.mika.R
import com.wangzan101.mika.settings.ui.models.reasoningLabel
import com.wangzan101.mika.ui.components.IYoungDialog
import com.wangzan101.mika.ui.components.RadioRow
import com.wangzan101.mika.ui.theme.IYoungShapes
import com.wangzan101.mika.ui.theme.IYoungTheme
import com.wangzan101.mika.ui.theme.IYoungType

/** 跟随设置时写「默认 · 设置里的档位」。 */
@Composable
internal fun thinkingLevelText(ui: MainModelUi): String = when (val effort = ui.effort) {
    null -> stringResource(R.string.chat_model_chip_follow) + (ui.globalEffort?.let { " · " + reasoningLabel(it) } ?: "")
    else -> reasoningLabel(effort)
}

@Composable
internal fun ThinkingLevelShortcut(ui: MainModelUi, onClick: () -> Unit, modifier: Modifier = Modifier) {
    val c = IYoungTheme.colors
    val stale = ui.effort != null && ui.effort !in ui.efforts
    val tint = if (stale) c.warn else c.ink2
    Row(
        modifier.testTag("composer-thinking").heightIn(min = 44.dp)
            .clickable(onClickLabel = stringResource(R.string.chat_thinking_title), onClick = onClick)
            .padding(vertical = 7.dp).clip(CircleShape).background(c.neutralSoft)
            .padding(horizontal = 11.dp, vertical = 6.dp),
        horizontalArrangement = Arrangement.spacedBy(5.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(IYoungIcons.Sliders, null, Modifier.size(14.dp), tint = tint)
        Text(
            stringResource(R.string.models_advanced_reasoning) + " · " + thinkingLevelText(ui),
            Modifier.weight(1f, fill = false), maxLines = 1, overflow = TextOverflow.Ellipsis,
            style = IYoungType.Caption, color = tint,
        )
        Icon(IYoungIcons.Chevron, null, Modifier.size(12.dp).rotate(90f), tint = tint)
    }
}

/** 这个对话的思考档位：「默认」跟随设置里主模型的档位，其余是当前主模型能选的档位。 */
@Composable
internal fun ThinkingLevelDialog(ui: MainModelUi, onPick: (String?) -> Unit, onDismiss: () -> Unit) {
    IYoungDialog(
        onDismissRequest = onDismiss,
        title = { Text(stringResource(R.string.chat_thinking_title)) },
        text = {
            val c = IYoungTheme.colors
            Column(Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                Column(Modifier.fillMaxWidth().clip(IYoungShapes.Button).background(c.fill)) {
                    val follow = stringResource(R.string.chat_model_chip_follow) +
                        (ui.globalEffort?.let { " · " + reasoningLabel(it) } ?: "")
                    (listOf<String?>(null) + ui.efforts).forEachIndexed { i, effort ->
                        RadioRow(effort?.let { reasoningLabel(it) } ?: follow, ui.effort == effort, {
                            onPick(effort)
                            onDismiss()
                        }, first = i == 0, modifier = Modifier.testTag("thinking-option-${effort ?: "default"}"))
                    }
                }
                if (ui.effort != null && ui.effort !in ui.efforts) {
                    Text(stringResource(R.string.model_reasoning_unavailable), style = IYoungType.Hint, color = c.warn)
                }
                Text(stringResource(R.string.chat_thinking_note), style = IYoungType.Hint, color = c.ink3)
            }
        },
        confirmButton = { TextButton(onClick = onDismiss) { Text(stringResource(R.string.cancel)) } },
    )
}
