package com.wangzan101.mika.ui.components

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Text
import androidx.compose.ui.Alignment
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.unit.dp
import androidx.compose.ui.res.stringResource
import com.wangzan101.mika.ui.theme.IYoungTheme
import com.wangzan101.mika.ui.theme.IYoungType
import androidx.compose.foundation.Image
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Outline
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.LayoutDirection
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.pow
import kotlin.math.sign
import kotlin.math.sin
import androidx.compose.ui.graphics.painter.BitmapPainter
import androidx.compose.ui.graphics.painter.Painter
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.layout.layout
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.Dp
import kotlin.math.roundToInt
import com.wangzan101.mika.R
import com.wangzan101.mika.settings.FeatureFlags
import com.wangzan101.mika.ui.theme.LogoImage
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/** iYoung 的标志:圆角方块里的图标画。圆角默认按边长的 0.28(36dp 约 10,76dp 约 22)。用户换过 logo 就画用户的图。 */
@Composable
fun IYoungLogo(size: Dp, modifier: Modifier = Modifier, corner: Dp = size * 0.28f, shape: Shape = RoundedCornerShape(corner)) {
    Image(
        rememberIYoungLogoPainter(), contentDescription = null,
        modifier.size(size).clip(shape),
        contentScale = ContentScale.Crop,
    )
}

/** 此刻的 logo:用户在设置里换过就是那张图,否则是原 logo。换图或恢复默认时当场跟着变。关于页不用它,始终原 logo。 */
@Composable
internal fun rememberCustomLogoPainter(): Painter? {
    val context = LocalContext.current
    val flags = remember(context) { FeatureFlags.get(context) }
    val version by remember(flags) { flags.logoVersionChanges() }.collectAsState(flags.logoVersion())
    val image by produceState(LogoImage.cachedFor(version), version) {
        value = withContext(Dispatchers.IO) { LogoImage.load(context, version) }
    }
    return remember(image) { image?.let { BitmapPainter(it) } }
}

@Composable
fun rememberIYoungLogoPainter(bare: Boolean = false): Painter {
    val custom = rememberCustomLogoPainter()
    return custom ?: painterResource(when {
        !bare -> R.drawable.iyoung_launcher_art
        IYoungTheme.colors.isDark -> R.drawable.iyoung_mark_dark
        else -> R.drawable.iyoung_mark_light
    })
}

/**
 * 超椭圆(|x|^5 + |y|^5 = 1):曲率连续变化,角比普通圆角饱满、边更挺,和系统图标一个语言。
 * 侧栏刊头的 logo 用它;用户换成自己的图也裁成这个形状。
 */
object SquircleShape : Shape {
    override fun createOutline(size: Size, layoutDirection: LayoutDirection, density: Density): Outline {
        val path = Path()
        val rx = size.width / 2
        val ry = size.height / 2
        val steps = 96
        for (i in 0 until steps) {
            val t = 2 * Math.PI * i / steps
            val c = cos(t)
            val s = sin(t)
            val x = rx + rx * sign(c) * abs(c).pow(2.0 / 5)
            val y = ry + ry * sign(s) * abs(s).pow(2.0 / 5)
            if (i == 0) path.moveTo(x.toFloat(), y.toFloat()) else path.lineTo(x.toFloat(), y.toFloat())
        }
        path.close()
        return Outline.Generic(path)
    }
}

/** Only the dot uses the light green. Text and primary actions follow the Harness ink palette. */
internal val HarnessLime = Color(0xFFA9EA6A)

@Composable
fun IYoungMark(size: Dp, modifier: Modifier = Modifier) {
    Image(
        rememberIYoungLogoPainter(bare = true), contentDescription = null,
        modifier.size(size).clip(SquircleShape), contentScale = ContentScale.Crop,
    )
}

/** The localized title follows the app language independently of the drawer artwork. */
@Composable
fun IYoungTitle(modifier: Modifier = Modifier) {
    val name = stringResource(R.string.iyoung_name)
    Text(
        name, modifier.fitWordmarkWidth().clearAndSetSemantics { contentDescription = name },
        style = IYoungType.Wordmark, color = IYoungTheme.colors.ink, maxLines = 1,
    )
}

/** Expose the complete name as one accessible label in every layout direction. */
@Composable
fun IYoungWordmark(modifier: Modifier = Modifier, large: Boolean = false, drawer: Boolean = false) {
    val c = IYoungTheme.colors
    val name = stringResource(R.string.iyoung_wordmark_suffix)
    val badge = stringResource(R.string.harness_badge)
    CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr) {
        Row(
            modifier
                .fitWordmarkWidth()
                .clearAndSetSemantics { contentDescription = "$name $badge" },
            verticalAlignment = Alignment.Top,
        ) {
            val size = if (large) 38.dp else 30.dp
            if (large) {
                Image(
                    painterResource(if (c.isDark) R.drawable.iyoung_mark_dark else R.drawable.iyoung_mark_light),
                    contentDescription = null, modifier = Modifier.size(size),
                )
            } else IYoungMark(size)
            // The top 32 units of the 40-unit wordmark align capital Y with the mark.
            // Resolve the mark to pixels first, so fractional densities share one baseline.
            val fullHeight = with(LocalDensity.current) { (size.roundToPx() * 1.25f).toDp() }
            val letters = painterResource(R.drawable.soyoung_letters)
            Image(
                letters, contentDescription = name,
                modifier = Modifier.height(fullHeight).aspectRatio(letters.intrinsicSize.width / letters.intrinsicSize.height),
                contentScale = ContentScale.FillHeight,
                colorFilter = if (c.isDark) ColorFilter.tint(Color(0xFFF7F7F7)) else null,
            )
            Box(Modifier.height(if (drawer) fullHeight else size).padding(start = if (large) 9.dp else 7.dp), contentAlignment = Alignment.Center) {
                Text(
                    badge,
                    Modifier.background(c.ink, RoundedCornerShape(5.dp)).padding(horizontal = 5.dp, vertical = 2.dp),
                    style = IYoungType.Badge, color = c.surface, maxLines = 1,
                )
            }
        }
    }
}

/** Scale the lockup down uniformly if a narrow container or large font scale would clip it. */
private fun Modifier.fitWordmarkWidth() = layout { measurable, constraints ->
    val mark = measurable.measure(constraints.copy(minWidth = 0, maxWidth = Constraints.Infinity))
    val scale = if (constraints.hasBoundedWidth && mark.width > constraints.maxWidth) {
        constraints.maxWidth.toFloat() / mark.width.coerceAtLeast(1)
    } else 1f
    val width = (mark.width * scale).roundToInt().coerceIn(constraints.minWidth, constraints.maxWidth)
    val height = (mark.height * scale).roundToInt().coerceIn(constraints.minHeight, constraints.maxHeight)
    layout(width, height) {
        if (scale < 1f) {
            mark.placeWithLayer(0, 0) {
                transformOrigin = TransformOrigin(0f, 0f)
                scaleX = scale
                scaleY = scale
            }
        } else {
            mark.place(0, 0)
        }
    }
}
