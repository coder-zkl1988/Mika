package com.wangzan101.mika.chat.ui


import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.runtime.Composable
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.graphics.Outline
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.LayoutDirection
import com.wangzan101.mika.ui.theme.IYoungType
import com.wangzan101.mika.ui.theme.IYoungShapes

internal const val MENU_IN_MS = 200
internal const val MENU_OUT_MS = 140
internal val DrawerWidth = 304.dp

/** Keep enough of the chat visible to dismiss the drawer. Wide layouts have their own permanent rail. */
internal fun compactDrawerWidth(available: Dp): Dp = minOf(
    (available * 0.74f).coerceIn(248.dp, DrawerWidth),
    (available - 64.dp).coerceAtLeast(0.dp),
)

/** 卡片先纵向缩短,轮廓在屏幕上仍保持圆弧,不把上下角压成椭圆。 */
internal class DrawerCardShape(private val progress: Float) : Shape {
    override fun createOutline(size: androidx.compose.ui.geometry.Size, layoutDirection: LayoutDirection, density: Density): Outline {
        val radius = with(density) { 32.dp.toPx() } * progress
        return Outline.Rounded(RoundRect(
            rect = Rect(Offset.Zero, size),
            cornerRadius = CornerRadius(radius, radius / (1f - 0.04f * progress)),
        ))
    }
}
internal val NavShape = IYoungShapes.Chip

// 侧栏的尺寸都从这里取。左边两条线:24 放图标列、段标题、普通对话;60 放导航文字、项目名、项目里的对话、搜索提示。
// 右边一条线:离右边 24,齿轮、›、新建、+、时间都收在这里。
internal val DrawerEdge = 24.dp
internal val DrawerTextLine = 60.dp
/** 图标列宽度;图标放在 [DrawerEdge] 起的这一列里,文字从 [DrawerTextLine] 起。 */
internal val DrawerIconColumn = 20.dp
// Compose rounds each node separately. Resolve the remaining gap from pixel positions so
// navigation labels, project names and indented conversations still line up on fractional densities.
internal val DrawerIconGap: Dp
    @Composable get() = with(LocalDensity.current) {
        (DrawerTextLine.roundToPx() - DrawerEdge.roundToPx() - DrawerIconColumn.roundToPx()).toDp()
    }
// 一行的浅灰底离侧栏边 12,里面再留 12,内容正好落在 24
internal val DrawerRowOuter = 12.dp
internal val DrawerRowInner: Dp
    @Composable get() = with(LocalDensity.current) { (DrawerEdge.roundToPx() - DrawerRowOuter.roundToPx()).toDp() }
// Give every navigation action a 48dp hit target. Center the tile over the shared icon column.
internal val DrawerNavRowHeight: Dp
    @Composable get() = with(LocalDensity.current) { maxOf(48.dp, DrawerNavText.lineHeight.toDp() * 2 + 8.dp) }
internal val DrawerTileSize = 32.dp
internal val DrawerTileInset = DrawerEdge - DrawerRowOuter - (DrawerTileSize - DrawerIconColumn) / 2
internal val DrawerTileGap: Dp
    @Composable get() = with(LocalDensity.current) {
        (DrawerTextLine.roundToPx() - DrawerRowOuter.roundToPx() - DrawerTileInset.roundToPx() - DrawerTileSize.roundToPx()).toDp()
    }
internal val DrawerNavText = IYoungType.Body.copy(fontWeight = FontWeight.Medium, lineHeight = 20.sp)
internal val DrawerRowHeight = 44.dp
internal val DrawerSectionTop = 18.dp
internal val DrawerBottomHeight = 48.dp
/** 项目里的对话整行往右缩这么多,标题正好对齐项目名;「暂无对话」也对齐到这条线。 */
internal val ProjectRowIndent: Dp
    @Composable get() = with(LocalDensity.current) { (DrawerTextLine.roundToPx() - DrawerEdge.roundToPx()).toDp() }
internal val ProjectContentStart = DrawerTextLine
internal val SectionText = IYoungType.Label
// 标题用常规字重,一列看下来不发黑;只有当前对话加粗
internal val ConversationTitle = IYoungType.Body.copy(fontSize = 14.5.sp, letterSpacing = 0.sp)
internal val ConversationTitleCurrent = ConversationTitle.copy(fontWeight = FontWeight.Medium)
internal val ConversationTime = IYoungType.Hint.copy(fontFeatureSettings = "tnum")
internal val ConversationTag = IYoungType.Micro.copy(fontWeight = FontWeight.Medium)
