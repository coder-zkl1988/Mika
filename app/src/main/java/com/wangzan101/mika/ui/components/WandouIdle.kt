package com.wangzan101.mika.ui.components

import androidx.compose.animation.core.CubicBezierEasing
import androidx.compose.animation.core.Easing
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.runtime.State
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.ClipOp
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.graphics.drawscope.withTransform
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.LifecycleResumeEffect
import com.wangzan101.mika.R
import com.wangzan101.mika.ui.theme.IYoungTheme

/** The green dot drifts and hops on a 30-second cycle, breathing independently. */
internal object WandouIdle {
    private val ease = CubicBezierEasing(.42f, 0f, .58f, 1f)
    private val lift = CubicBezierEasing(0f, 0f, .58f, 1f)
    private val land = CubicBezierEasing(.42f, 0f, 1f, 1f)
    const val MARK_SIZE = 660f
    const val PEA_RADIUS = 29f
    const val PEA_X = 260f
    const val PEA_Y = 306f
    const val CYCLE = 30_000
    const val BREATH = 3_800

    private class Track(vararg val points: Float, private val jumping: Boolean = false) {
        fun at(t: Float): Float {
            for (i in 2 until points.size step 2) {
                if (t > points[i]) continue
                val start = points[i - 2]
                val from = points[i - 1]
                val to = points[i + 1]
                if (from == to) return from
                val timing: Easing = when {
                    jumping && start == 21.5f -> lift
                    jumping && start == 22.2f -> land
                    else -> ease
                }
                return from + (to - from) * timing.transform(((t - start) / (points[i] - start)).coerceIn(0f, 1f))
            }
            return points.last()
        }
    }

    private val drift = Track(0f,0f, 6f,0f, 8f,-5f, 12f,-5f, 15f,0f, 38f,0f, 40f,6f, 44f,6f, 47f,0f)
    private val leap = Track(0f,0f, 21.5f,0f, 22.2f,-10f, 22.9f,0f, jumping = true)
    private val width = Track(
        0f,1f, 21f,1f, 21.5f,1.07f, 22.2f,.98f, 22.9f,1.09f, 23.4f,.99f, 24f,1f,
        74f,1f, 77f,1.055f, 86f,1.055f, 87f,.96f, 88f,1.02f, 90f,1f, jumping = true,
    )
    private val height = Track(
        0f,1f, 21f,1f, 21.5f,.9f, 22.2f,1.02f, 22.9f,.91f, 23.4f,1.01f, 24f,1f,
        74f,1f, 77f,.9f, 86f,.9f, 87f,1.05f, 88f,.98f, 90f,1f, jumping = true,
    )
    private val breathing = Track(0f,0f, 50f,1f, 100f,0f)

    internal data class Pose(
        val x: Float, val y: Float, val scaleX: Float, val scaleY: Float,
    )

    fun pose(t: Float, breathTime: Float): Pose {
        val air = breathing.at(breathTime)
        return Pose(
            drift.at(t), leap.at(t) - 2f * air * height.at(t),
            width.at(t) * (1f - .01f * air), height.at(t) * (1f + .01f * air),
        )
    }
}

/** The mobile animation pivots at the bottom edge of the leftmost pea. */
private fun DrawScope.pea(pose: WandouIdle.Pose) {
    val unit = size.minDimension / WandouIdle.MARK_SIZE
    val px = unit * WandouIdle.PEA_RADIUS / 30f
    withTransform({
        // Pivot the squash and stretch at the same contact point as the desktop pet.
        translate(WandouIdle.PEA_X * unit + pose.x * px, (WandouIdle.PEA_Y + WandouIdle.PEA_RADIUS) * unit + pose.y * px)
        scale(px * pose.scaleX, px * pose.scaleY, Offset.Zero)
        translate(0f, -30f)
    }) {
        drawCircle(HarnessLime, radius = 30f, center = Offset.Zero)
    }
}

/** The reply avatar shares the composer companion’s eyes. The brand mark stays plain. */
@Composable
internal fun WandouReplyAvatar() {
    Canvas(Modifier.size(22.dp)) {
        val unit = size.minDimension / 24f
        drawCircle(HarnessLime, 11f * unit)
        for (x in listOf(8f, 16f)) drawCircle(Color(0xFF171717), 1.48f * unit, Offset(x * unit, 9.5f * unit))
    }
}

/** Only the home illustration moves. A user-supplied logo always wins, unchanged. */
@Composable
internal fun WandouHomeMark(size: Dp, reduceMotion: Boolean, modifier: Modifier = Modifier) {
    val custom = rememberCustomLogoPainter()
    if (custom != null) {
        Image(custom, null, modifier.size(size).clip(SquircleShape), contentScale = androidx.compose.ui.layout.ContentScale.Crop)
        return
    }
    var resumed by remember { mutableStateOf(false) }
    LifecycleResumeEffect(Unit) {
        resumed = true
        onPauseOrDispose { resumed = false }
    }
    val time: State<Float>?
    val breath: State<Float>?
    if (resumed && !reduceMotion) {
        val animation = rememberInfiniteTransition(label = "Wandou")
        time = animation.animateFloat(0f, 100f, infiniteRepeatable(tween(WandouIdle.CYCLE, easing = LinearEasing)), label = "idle")
        breath = animation.animateFloat(0f, 100f, infiniteRepeatable(tween(WandouIdle.BREATH, easing = LinearEasing)), label = "breathing")
    } else {
        time = null
        breath = null
    }
    Box(modifier.size(size).testTag("empty-wandou")) {
        // Hide only the fixed green disc. The two companion dots and the tail stay still.
        Image(painterResource(if (IYoungTheme.colors.isDark) R.drawable.iyoung_mark_dark else R.drawable.iyoung_mark_light),
            contentDescription = null, modifier = Modifier.matchParentSize().drawWithContent {
                val unit = this.size.minDimension / WandouIdle.MARK_SIZE
                val x = WandouIdle.PEA_X * unit
                val y = WandouIdle.PEA_Y * unit
                val r = (WandouIdle.PEA_RADIUS + 6f) * unit
                clipRect(x - r, y - r, x + r, y + r, ClipOp.Difference) {
                    this@drawWithContent.drawContent()
                }
            })
        // Read the clocks in the draw phase. No per-frame layout or recomposition of the conversation.
        Canvas(Modifier.matchParentSize()) { pea(WandouIdle.pose(time?.value ?: 0f, breath?.value ?: 0f)) }
    }
}
