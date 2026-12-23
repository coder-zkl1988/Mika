package com.wangzan101.mika.chat.ui

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.absoluteOffset
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameMillis
import androidx.compose.ui.AbsoluteAlignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.rotate
import androidx.compose.ui.graphics.drawscope.withTransform
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.LifecycleResumeEffect
import com.wangzan101.mika.ui.components.HarnessLime
import com.wangzan101.mika.ui.components.keepsKeyboard
import kotlinx.coroutines.delay
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.sin

/** Keep a 30 dp pea clear of the two rounded ends, including after rotation. */
internal fun petCenter(width: Float, fraction: Float): Float {
    val inset = minOf(31f, width / 2)
    return (width * fraction).coerceIn(inset, width - inset)
}

@Composable
internal fun ComposerPet(job: PetJob, mood: PetMood, conversation: String?, reduceMotion: Boolean) {
    var position by rememberSaveable { mutableFloatStateOf(.25f) }
    var resumed by remember { mutableStateOf(false) }
    var previous by remember(conversation) { mutableStateOf(job) }
    var reaction by remember(conversation, resumed, reduceMotion) { mutableStateOf<PetMood?>(null) }
    var tap by remember { mutableIntStateOf(0) }
    LifecycleResumeEffect(Unit) {
        resumed = true
        onPauseOrDispose { resumed = false }
    }
    LaunchedEffect(job, mood, conversation) {
        reaction = if (resumed && !reduceMotion && mood == PetMood.Idle) job.reactionAfter(previous) else null
        previous = job
    }
    val shown = reaction ?: mood
    var millis by remember(shown, tap, conversation, resumed, reduceMotion) { mutableLongStateOf(0L) }
    LaunchedEffect(shown, tap, conversation, resumed, reduceMotion) {
        if (!resumed || reduceMotion) return@LaunchedEffect
        val start = withFrameMillis { it }
        while (true) {
            val age = withFrameMillis { it - start }
            if (reaction != null && age >= 1600) {
                reaction = null
                break
            }
            millis = age
            delay(25)
        }
    }

    BoxWithConstraints(Modifier.fillMaxWidth().height(40.dp), contentAlignment = AbsoluteAlignment.BottomLeft) {
        val width = maxWidth.value
        val density = LocalDensity.current
        Canvas(
            Modifier.absoluteOffset { IntOffset((petCenter(width, position) - 22).dp.roundToPx(), 0) }
                .size(44.dp, 40.dp).keepsKeyboard().testTag("composer-pet")
                .pointerInput(reduceMotion, conversation, resumed) {
                    detectTapGestures {
                        if (!reduceMotion) {
                            tap++
                            reaction = PetMood.Affection
                        }
                    }
                }
                .pointerInput(width, density) {
                    detectHorizontalDragGestures { change, dx ->
                        change.consume()
                        if (width > 0) position = petCenter(width, position + dx / density.density / width) / width
                    }
                },
        ) {
            drawComposerPet(petPose(shown, millis / 1000.0, reduceMotion))
        }
    }
}

private val EyeInk = Color(0xFF171717)
private val Leaf = Color(0xFF70B437)
private val Amber = Color(0xFFF3A42C)
private val Sky = Color(0xFF62ACEE)

/** Draw in dp, around a fixed contact point on the input border. */
internal fun DrawScope.drawComposerPet(pose: PetPose) {
    val unit = 1.dp.toPx()
    withTransform({
        translate(size.width / 2, size.height)
        scale(unit, unit, Offset.Zero)
    }) {
        val center = -pose.lift - 15 * (1 - pose.pressure)
        withTransform({
            translate(0f, center)
            scale(1 + pose.pressure, 1 - pose.pressure, Offset.Zero)
        }) {
            drawCircle(HarnessLime, 15f, Offset.Zero)
            withTransform({
                rotate(pose.tilt, Offset.Zero)
                translate(pose.gaze, -3.5f + pose.lookY)
            }) {
                for (sign in intArrayOf(-1, 1)) {
                    val x = sign * 5.5f
                    when {
                        pose.eyes == PetEyes.Happy -> drawArc(EyeInk, 192f, 156f, false,
                            Offset(x - 2.3f, -.9f), Size(4.6f, 4.6f), style = Stroke(1.65f, cap = StrokeCap.Round))
                        pose.eyes == PetEyes.Sleep || (pose.eyes == PetEyes.Wink && sign > 0) ->
                            drawLine(EyeInk, Offset(x - 1.8f, 0f), Offset(x + 1.8f, 0f), 1.45f, StrokeCap.Round)
                        else -> drawOval(EyeInk, Offset(x - 2, -2 * pose.blink), Size(4f, 4 * pose.blink))
                    }
                    if (pose.cheeks > 0) drawOval(Color(0xFFFF9485).copy(alpha = .8f * pose.cheeks),
                        Offset(sign * 8f - 2.55f, 3.5f), Size(5.1f, 2.7f))
                }
            }
        }
        drawPetDetail(pose, center)
    }
}

private fun DrawScope.drawPetDetail(p: PetPose, center: Float) {
    val t = p.phase
    val a = p.amount
    fun line(c: Color, x: Float, y: Float, x2: Float, y2: Float, w: Float = 1.7f) =
        drawLine(c, Offset(x, y), Offset(x2, y2), w, StrokeCap.Round)
    fun spark(x: Float, y: Float, length: Float) {
        line(Amber, x - length, y, x + length, y)
        line(Amber, x, y - length, x, y + length)
    }
    when (p.detail) {
        PetDetail.None -> Unit
        PetDetail.Sprout -> if (a > 0) withTransform({
            translate(0f, center - 14f)
            scale(a, a, Offset.Zero)
        }) {
            line(Leaf, 0f, 0f, 0f, -4f)
            rotate(-31f, Offset(3f, -6f)) { drawOval(Leaf, Offset(-1f, -8f), Size(8f, 4f)) }
            rotate(28f, Offset(-3f, -5f)) { drawOval(Leaf, Offset(-6.4f, -6.9f), Size(6.8f, 3.8f)) }
        }
        PetDetail.Sleep -> {
            val y = -28f - 5 * t
            val c = Sky.copy(alpha = a * sin(PI * t).toFloat())
            line(c, 13f, y, 18f, y)
            line(c, 18f, y, 13f, y + 5)
            line(c, 13f, y + 5, 18f, y + 5)
        }
        PetDetail.Bubbles -> repeat(3) { i ->
            val glow = (1 + sin((t * 2 - i * .38) * PI).toFloat()) / 2
            drawCircle(Leaf.copy(alpha = .6f + .4f * glow), 1.45f + .62f * glow, Offset(8f + 5 * i, -32f - i - glow))
        }
        PetDetail.Pencil -> {
            val x = 14 + t
            line(Amber, x, -9f, x + 5, -17f, 3.3f)
            line(EyeInk, x - 1, -7f, x, -8.5f)
            line(Leaf, 10f, -4f, 16f + t, -4f, 1.4f)
        }
        PetDetail.Gear, PetDetail.Clock, PetDetail.Question -> {
            val pos = Offset(15f, -29f - if (p.detail == PetDetail.Question) 2 * t else 0f)
            withTransform({ translate(pos.x, pos.y) }) {
                when (p.detail) {
                    PetDetail.Gear -> {
                        repeat(6) { i -> rotate(60f * i + 360 * t, Offset.Zero) { line(Leaf, 0f, -5.4f, 0f, -3f, 2.45f) } }
                        drawCircle(Leaf, 4.35f, Offset.Zero)
                        drawCircle(Color.White, 1.6f, Offset.Zero)
                    }
                    PetDetail.Clock -> {
                        drawCircle(Sky, 5.75f, Offset.Zero)
                        line(Color.White, 0f, 0f, 2.4f, 1.5f, 1.35f)
                        rotate(360 * t, Offset.Zero) { line(Color.White, 0f, 0f, 0f, -3.6f, 1.35f) }
                    }
                    else -> {
                        drawCircle(Amber, 6.5f, Offset.Zero)
                        drawPath(Path().apply {
                            moveTo(-2f, -2f); cubicTo(-1.5f, -5.2f, 4.2f, -3.7f, 1.5f, -.8f)
                            lineTo(0f, .6f); lineTo(0f, 1.1f)
                        }, Color.White, style = Stroke(1.55f, cap = StrokeCap.Round))
                        drawCircle(Color.White, .94f, Offset(0f, 3.45f))
                    }
                }
            }
        }
        PetDetail.Waves -> repeat(3) { i ->
            val h = 1.5f + 3 * abs(sin(PI * (t * 2 - i * .37))).toFloat()
            line(Leaf, -20f + 3 * i, -24 - h, -20f + 3 * i, -24 + h)
        }
        PetDetail.Stars -> {
            spark(-17f, -24f - 8 * t, 2.8f * a)
            spark(16f, -29f - 6 * t, 3.6f * a)
        }
        PetDetail.Drop -> if (a > 0) withTransform({ translate(15f, -31f + 10 * t); scale(a, a, Offset.Zero) }) {
            drawPath(Path().apply { moveTo(0f, -5f); cubicTo(12f, 8f, -12f, 8f, 0f, -5f) }, Sky)
        }
        PetDetail.Heart -> if (a > 0) withTransform({ translate(15f, -25f - 9 * t); scale(a, a, Offset.Zero) }) {
            drawPath(Path().apply {
                moveTo(0f, 4f); cubicTo(-11f, -3f, -3f, -8f, 0f, -3f)
                cubicTo(3f, -8f, 11f, -3f, 0f, 4f)
            }, Color(0xFFFF7E88))
        }
    }
}
