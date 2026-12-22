package com.wangzan101.mika.chat.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.rememberScrollState
import com.wangzan101.mika.ui.components.WandouHomeMark
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.text.rememberTextMeasurer
import com.wangzan101.mika.ui.theme.IYoungType
import com.wangzan101.mika.ui.theme.IYoungIcons
import com.wangzan101.mika.ui.theme.IYoungShapes
import androidx.compose.foundation.layout.height
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.sp
import com.wangzan101.mika.R
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.EnterTransition
import androidx.compose.animation.ExitTransition
import androidx.compose.animation.core.tween
import androidx.compose.animation.expandVertically
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.shrinkVertically
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imeAnimationTarget
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.wangzan101.mika.settings.RecommendedTask
import com.wangzan101.mika.ui.theme.IYoungMotion
import com.wangzan101.mika.ui.theme.IYoungTheme
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.time.LocalTime

/** 空对话采用 Harness 标志与三条可编辑的任务示例。键盘展开后收起示例。 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun EmptyState(
    conversation: String?,
    modifier: Modifier = Modifier,
    reduceMotion: Boolean = false,
    /** 输入框此刻有焦点:失焦的那一刻示例就回来,不等收键盘的动画放完。 */
    fieldFocused: Boolean = false,
    showSuggestions: Boolean = true,
    onSkydive: (() -> Unit)? = null,
    onPick: (RecommendedTask) -> Unit,
) {
    val c = IYoungTheme.colors
    val context = LocalContext.current
    val hour = remember(conversation) { LocalTime.now().hour }
    // 每次打开一个空对话换一组
    val seed = remember(conversation) { System.nanoTime() }
    val ideas by produceState(emptyList<Idea>(), seed) {
        value = withContext(Dispatchers.IO) { loadEmptyIdeas(context, kotlin.random.Random(seed)) }
    }
    // 键盘动画的目标高度:开始收起时它先变 0(焦点还在),示例跟着这一刻回来,和收键盘的动画一起放
    val keyboardStaying = WindowInsets.imeAnimationTarget.getBottom(LocalDensity.current) > 0
    val typing = fieldFocused && keyboardStaying
    if (!showSuggestions) {
        BoxWithConstraints(modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
            val availableHeight = maxHeight
            if (availableHeight >= 54.dp) {
                Column(horizontalAlignment = Alignment.CenterHorizontally) {
                    WandouHomeMark(minOf(112.dp, availableHeight * .5f), reduceMotion || IYoungTheme.reduceMotion)
                    if (availableHeight >= 220.dp * LocalDensity.current.fontScale) {
                        Spacer(Modifier.size(18.dp))
                        HomeGreeting(hour)
                    }
                }
            }
        }
        return
    }
    Column(
        modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = 24.dp, vertical = 8.dp),
        verticalArrangement = Arrangement.Center,
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        if (!typing) WandouHomeMark(112.dp, reduceMotion || IYoungTheme.reduceMotion, Modifier.padding(bottom = 18.dp))
        HomeGreeting(hour)
        AnimatedVisibility(
            visible = !typing && ideas.isNotEmpty(),
            enter = if (reduceMotion) EnterTransition.None else fadeIn(tween(240, easing = IYoungMotion.Decelerate)) + expandVertically(tween(320, easing = IYoungMotion.Decelerate)),
            exit = if (reduceMotion) ExitTransition.None else fadeOut(tween(160)) + shrinkVertically(tween(320, easing = IYoungMotion.Decelerate)),
        ) {
            Column(
                Modifier.widthIn(max = 340.dp).fillMaxWidth().padding(top = 28.dp),
                verticalArrangement = Arrangement.spacedBy(8.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                ideas.forEach { idea ->
                    IdeaChip(idea) {
                        idea.promoId?.let { PromoSeen.mark(context, it) }
                        onPick(idea.task)
                    }
                }
                if (onSkydive != null) {
                    val fresh = remember(conversation) { SKYDIVE_PROMO !in PromoSeen.all(context) }
                    Spacer(Modifier.height(8.dp))
                    SkydiveChip(fresh) {
                        PromoSeen.mark(context, SKYDIVE_PROMO)
                        onSkydive()
                    }
                }
            }
        }
    }
}

/** Fit the greeting and question on one line when possible. Allow wrapping for accessibility text sizes. */
@Composable
private fun HomeGreeting(hour: Int) {
    val text = ChatCopy.homeGreeting(ChatCopy.greeting(hour), ChatCopy.EMPTY_PROMPT, LocalConfiguration.current.locales[0].language)
    val measurer = rememberTextMeasurer()
    val color = IYoungTheme.colors.ink
    BoxWithConstraints(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
        val style = EmptyGreeting
        val width = measurer.measure(text, style = style, softWrap = false).size.width.coerceAtLeast(1)
        val scale = (constraints.maxWidth.toFloat() / width).coerceIn(.74f, 1f)
        Text(text, Modifier.fillMaxWidth().testTag("empty-greeting"), color = color,
            style = style.copy(fontSize = style.fontSize * scale, lineHeight = style.lineHeight * scale), textAlign = TextAlign.Center)
    }
}

/** 选择示例后只填写草稿，仍由用户决定是否发送。 */
@Composable
private fun IdeaChip(idea: Idea, onClick: () -> Unit) {
    val c = IYoungTheme.colors
    val shape = IYoungShapes.Card
    Row(
        Modifier.fillMaxWidth().heightIn(min = 50.dp).clip(shape).background(c.surface)
            .border(0.75.dp, c.edge, shape)
            .clickable(role = Role.Button, onClick = onClick)
            .padding(horizontal = 16.dp, vertical = 10.dp)
            .testTag("empty-idea"),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(idea.icon, null, Modifier.size(19.dp), tint = c.ink2)
        Spacer(Modifier.width(12.dp))
        Text(idea.task.title, Modifier.weight(1f), style = EmptyIdeaText, color = c.ink, maxLines = 2, overflow = TextOverflow.Ellipsis)
        Icon(IYoungIcons.Arrow, null, Modifier.padding(start = 8.dp).size(16.dp), tint = c.ink3)
    }
}

private const val SKYDIVE_PROMO = "skydive-entry"

/** Skydive 入口:黑底白字的实心胶囊,左边手指图标,没点过时末尾一个小「新」字。 */
@Composable
private fun SkydiveChip(fresh: Boolean, onClick: () -> Unit) {
    val c = IYoungTheme.colors
    val shape = RoundedCornerShape(20.dp)
    Row(
        Modifier.widthIn(max = 340.dp).heightIn(min = 40.dp)
            .shadow(8.dp, shape, ambientColor = Color.Black.copy(alpha = 0.10f), spotColor = Color.Black.copy(alpha = 0.14f))
            .clip(shape).background(c.ink)
            .clickable(role = Role.Button, onClick = onClick)
            .padding(start = 13.dp, end = 16.dp, top = 9.dp, bottom = 9.dp)
            .testTag("empty-skydive"),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(IYoungIcons.TouchControl, null, Modifier.size(17.dp), tint = c.bg)
        Spacer(Modifier.width(8.dp))
        Text(stringResource(R.string.skydive_entry), style = EmptyIdeaText.copy(fontWeight = FontWeight.Medium), color = c.bg,
            maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f, fill = false))
        if (fresh) {
            Spacer(Modifier.width(7.dp))
            Text(stringResource(R.string.skydive_entry_new), style = IYoungType.Hint.copy(fontSize = 10.sp, lineHeight = 13.sp, fontWeight = FontWeight.SemiBold),
                color = c.ink, modifier = Modifier.clip(RoundedCornerShape(6.dp)).background(c.bg).padding(horizontal = 5.dp, vertical = 1.dp))
        }
    }
}

// ---------- 一问一答 ----------
