package com.wangzan101.mika.about.ui

import android.os.Build
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.BlurEffect
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.TileMode
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.layer.drawLayer
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionInRoot
import androidx.compose.ui.unit.dp
import com.wangzan101.mika.ui.components.GlassBackdrop
import com.wangzan101.mika.ui.components.GlassLens
import com.wangzan101.mika.ui.components.refractedEffect
import com.wangzan101.mika.ui.theme.IYoungTheme

/** 由调样台导出的参数。网页像素在安卓布局里按 dp 使用。 */
internal enum class UpdateGlassMaterial(
    val width: Int,
    val height: Int,
    val lens: GlassLens,
    val tint: Float,
    val shadow: Float,
    val darkBackdrop: Color,
    val scrim: Float = 0f,
) {
    Capsule(207, 48, GlassLens(40.dp, 4.dp, 20.dp, 1.35f, 0.18f, 1.45f, 1.08f), 0.42f, 0.30f, Color(0xFF172C29)),
    Confirmation(236, 178, GlassLens(35.dp, 12.dp, 31.dp, 1.40f, 0.17f, 1.40f, 1.06f), 0.55f, 0.35f, Color(0xFF202D35), 0.28f),
}

internal val UpdateGlassInk: Color
    @Composable get() = if (IYoungTheme.colors.isDark) Color.White.copy(alpha = 0.94f) else IYoungTheme.colors.ink
internal val UpdateGlassSecondaryInk: Color
    @Composable get() = if (IYoungTheme.colors.isDark) Color(0xFFEBEBF5).copy(alpha = 0.62f) else IYoungTheme.colors.ink2
internal val UpdateGlassScrim = Color(0xFF16221B)
private val NightTint = Color(0xFF0C1028)

@Composable
internal fun UpdateGlassSurface(
    material: UpdateGlassMaterial,
    backdrop: GlassBackdrop?,
    modifier: Modifier = Modifier,
    content: @Composable BoxScope.() -> Unit,
) {
    val dark = IYoungTheme.colors.isDark
    val base = if (dark) material.darkBackdrop else Color(0xFFE9F1E6)
    val tint = if (dark) NightTint else Color.White
    val shape = RoundedCornerShape(material.lens.radius)
    var origin by remember { mutableStateOf(Offset.Zero) }
    Box(
        modifier.shadow(20.dp, shape, clip = false,
            ambientColor = Color.Black.copy(alpha = material.shadow),
            spotColor = Color.Black.copy(alpha = material.shadow * 2f))
            .clip(shape)
            .onGloballyPositioned { origin = it.positionInRoot() }
            .border(1.dp, Brush.linearGradient(listOf(
                Color.White.copy(alpha = if (dark) 0.52f else 0.96f),
                Color.White.copy(alpha = 0.09f),
                if (dark) Color.White.copy(alpha = 0.21f) else Color.Black.copy(alpha = 0.11f),
            )), shape),
    ) {
        if (backdrop != null) {
            Box(Modifier.matchParentSize()
                .graphicsLayer {
                    renderEffect = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU && size.width > 0f && size.height > 0f) {
                        material.lens.refractedEffect(size.width, size.height, density, base, if (dark) 0.095f else 0.33f)
                    } else {
                        val blur = material.lens.blur.toPx()
                        BlurEffect(blur, blur, TileMode.Clamp)
                    }
                    clip = true
                }
                .drawBehind {
                    val delta = backdrop.origin - origin
                    translate(delta.x, delta.y) { drawLayer(backdrop.layer) }
                    if (material.scrim > 0f) drawRect(UpdateGlassScrim.copy(alpha = material.scrim))
                    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
                        drawRect(base.copy(alpha = if (dark) 0.90f else 0.67f))
                    }
                })
        }
        Box(Modifier.matchParentSize().background(if (backdrop != null) tint.copy(alpha = material.tint) else base))
        Box(Modifier.matchParentSize().drawBehind {
            drawRect(Brush.radialGradient(listOf(Color.White.copy(alpha = 0.23f), Color.Transparent),
                center = Offset.Zero, radius = size.width * 0.82f))
        })
        content()
    }
}
