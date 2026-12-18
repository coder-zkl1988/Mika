package com.wangzan101.mika.chat.ui

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.interaction.InteractionSource
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.compositeOver
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.wangzan101.mika.R
import com.wangzan101.mika.ui.theme.IYoungTheme
import com.wangzan101.mika.ui.theme.IYoungType

internal val DrawerControlShape = RoundedCornerShape(15.dp)

/** Search and settings stay available without covering any conversation rows. */
@Composable
internal fun DrawerBottomBar(
    searching: Boolean,
    canSearch: Boolean,
    query: String,
    onQueryChange: (String) -> Unit,
    onFocusChange: (Boolean) -> Unit,
    onCancel: () -> Unit,
    settingsDot: Boolean,
    onSettings: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val c = IYoungTheme.colors
    Row(
        modifier.fillMaxWidth()
            .then(if (searching) Modifier.background(c.bg) else Modifier)
            // 搜索框和设置的外沿和当前对话的浅灰底一样宽
            .padding(start = DrawerRowOuter, end = DrawerRowOuter, top = 8.dp, bottom = 12.dp)
            .testTag("drawer-bottom"),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp, Alignment.End),
    ) {
        if (canSearch) {
            val source = remember { MutableInteractionSource() }
            DrawerSearchField(
                query, onQueryChange,
                Modifier.weight(1f).then(
                    if (searching) Modifier.clip(DrawerControlShape).background(c.fill).border(1.dp, c.edge, DrawerControlShape) else Modifier.drawerControl(source),
                ),
                onFocusChange = onFocusChange,
                interactionSource = source,
            )
        }
        if (searching) {
            TextButton(onClick = onCancel, modifier = Modifier.testTag("drawer-search-cancel")) {
                Text(stringResource(R.string.cancel), style = IYoungType.Body, color = c.ink)
            }
        } else {
            // 设置在右下角:用得最少,但习惯在底部找它
            SettingsButton(dot = settingsDot, onClick = onSettings)
        }
    }
}

@Composable
internal fun Modifier.drawerControl(interaction: InteractionSource): Modifier {
    val c = IYoungTheme.colors
    val pressed by interaction.collectIsPressedAsState()
    val scale by animateFloatAsState(
        if (pressed) 0.97f else 1f, spring(dampingRatio = 0.8f, stiffness = 650f), label = "drawer-control-press",
    )
    val tint = c.ink.copy(alpha = if (c.isDark) 0.095f else 0.05f).compositeOver(c.bg)
    return graphicsLayer {
        scaleX = scale
        scaleY = scale
    }.clip(DrawerControlShape).background(tint)
}
