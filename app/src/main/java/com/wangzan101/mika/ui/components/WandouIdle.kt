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

/** Desktop renderer/wandou.css idle, headTurn, glance, eyeBlink. Times are percentages of its 30 s cycle. */
internal object WandouIdle {
    private val ease = CubicBezierEasing(.42f, 0f, .58f, 1f)
    private val lift = CubicBezierEasing(0f, 0f, .58f, 1f)
    private val land = CubicBezierEasing(.42f, 0f, 1f, 1f)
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
    private val turn = Track(
        0f,0f, 6f,0f, 8f,-13f, 12f,-13f, 15f,0f, 38f,0f, 40f,14f, 44f,14f, 47f,0f,
        55f,0f, 57f,-18f, 60f,-18f, 63f,0f, 74f,0f, 77f,9f, 85f,9f, 87f,0f,
    )
    private val lookX = Track(0f,0f, 5f,0f, 7f,-8f, 12f,-8f, 14f,0f, 37f,0f, 39f,8f, 44f,8f, 46f,0f)
    private val lookY = Track(
        0f,0f, 20f,0f, 21.5f,-4f, 22.2f,-4f, 24f,0f, 55f,0f, 57f,-5f, 60f,-5f, 63f,0f,
        73f,0f, 76f,8f, 86f,8f, 87.5f,-3f, 90f,0f,
    )
    private val foreshorten = Track(0f,1f, 5f,1f, 7f,.86f, 12f,.86f, 14f,1f, 37f,1f, 39f,.86f, 44f,.86f, 46f,1f)
    private val blink = Track(
        0f,1f, 4f,1f, 4.25f,.1f, 4.5f,1f, 16f,1f, 16.25f,.1f, 16.5f,1f, 17f,1f, 17.25f,.1f,
        17.5f,1f, 32f,1f, 32.25f,.1f, 32.5f,1f, 48f,1f, 48.25f,.1f, 48.5f,1f, 64f,1f, 64.25f,.1f,
        64.5f,1f, 73f,1f, 75f,.2f, 86f,.2f, 86.6f,1f, 95f,1f, 95.25f,.1f, 95.5f,1f,
    )
    private val breathing = Track(0f,0f, 50f,1f, 100f,0f)

    internal data class Pose(
        val x: Float, val y: Float, val scaleX: Float, val scaleY: Float, val rotation: Float,
        val eyeX: Float, val eyeY: Float, val eyeWidth: Float, val eyeHeight: Float,
    )

    fun pose(t: Float, breathTime: Float): Pose {
        val air = breathing.at(breathTime)
        return Pose(
            drift.at(t), leap.at(t) - 2f * air * height.at(t),
            width.at(t) * (1f - .01f * air), height.at(t) * (1f + .01f * air),
            turn.at(t), lookX.at(t), lookY.at(t), foreshorten.at(t), blink.at(t),
        )
    }
}

/** The dot of the original 674-unit mark is centred at (491,144), radius 96. */
private fun DrawScope.pea(pose: WandouIdle.Pose) {
    val unit = size.minDimension / 674f
    val px = unit * 96f / 30f
    withTransform({
        // Pivot the squash and stretch at the same contact point as the desktop pet.
        translate(491f * unit + pose.x * px, 240f * unit + pose.y * px)
        scale(px * pose.scaleX, px * pose.scaleY, Offset.Zero)
        translate(0f, -30f)
    }) {
        drawCircle(HarnessLime, radius = 30f, center = Offset.Zero)
        withTransform({
            rotate(pose.rotation, Offset.Zero)
            translate(pose.eyeX, pose.eyeY - 7f)
            scale(pose.eyeWidth, pose.eyeHeight, Offset.Zero)
        }) {
            drawCircle(Color(0xFF171717), radius = 4f, center = Offset(-11f, 0f))
            drawCircle(Color(0xFF171717), radius = 4f, center = Offset(11f, 0f))
        }
    }
}

/** Same face as the home mark, at chat byline size. */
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
        // The dot sits wholly in this clear quadrant. Clip it out so a jump never reveals a second dot.
        Image(painterResource(if (IYoungTheme.colors.isDark) R.drawable.iyoung_mark_dark else R.drawable.iyoung_mark_light),
            contentDescription = null, modifier = Modifier.matchParentSize().drawWithContent {
                clipRect(left = this.size.width * .56f, bottom = this.size.height * .38f, clipOp = ClipOp.Difference) {
                    this@drawWithContent.drawContent()
                }
            })
        // Read the clocks in the draw phase. No per-frame layout or recomposition of the conversation.
        Canvas(Modifier.matchParentSize()) { pea(WandouIdle.pose(time?.value ?: 0f, breath?.value ?: 0f)) }
    }
}
