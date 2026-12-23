package com.wangzan101.mika.chat.ui

import com.wangzan101.mika.core.frontdesk.DeskTaskPhase
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.sin

/** Only work in the visible conversation can trigger a completion reaction. */
internal enum class PetJob {
    Idle, Queued, Thinking, Writing, Acting, Waiting, Done, Failed, Stopped;

    val active: Boolean get() = when (this) {
        Queued, Thinking, Writing, Acting, Waiting -> true
        Idle, Done, Failed, Stopped -> false
    }
}

/** A question takes priority over other work. Partial replies never count as a finished turn. */
internal fun ChatUi.petJob(): PetJob {
    if (composer == ComposerMode.Answer || (pip.visible && pip.mode == PipMode.NeedsYou) ||
        deskTasks.any { it.state == DeskTaskPhase.NeedsYou }) return PetJob.Waiting
    val turn = exchanges.lastOrNull()
    val status = turn?.status
    if (status != null && ChatReduce.run { status.needsUser() }) return PetJob.Waiting
    if (status == ExchangeStatus.WaitingUnlock) return PetJob.Waiting
    if (deskTasks.any { it.state == DeskTaskPhase.Running }) return PetJob.Acting
    val live = exchanges.lastOrNull { it.status == ExchangeStatus.Working }
    if (live != null) return when {
        live.deskTool != null || live.steps.lastOrNull()?.state == StepState.Run -> PetJob.Acting
        !live.deskReply.isNullOrBlank() || !live.draft.isNullOrBlank() -> PetJob.Writing
        live.waitingForModel || live.deskReply != null || live.steps.isEmpty() -> PetJob.Thinking
        else -> PetJob.Acting
    }
    if (status is ExchangeStatus.Queued || deskTasks.any { it.state == DeskTaskPhase.Queued }) return PetJob.Queued
    if (composer == ComposerMode.Busy) return PetJob.Thinking
    return when (status) {
        is ExchangeStatus.Failed -> PetJob.Failed
        is ExchangeStatus.Cancelled -> PetJob.Stopped
        is ExchangeStatus.Done -> {
            val tasks = if (turn.deskTasks.isEmpty()) emptyList() else deskTasks.filter { it.taskId in turn.deskTasks }
            when {
                tasks.any { it.state == DeskTaskPhase.Failed } -> PetJob.Failed
                tasks.any { it.state == DeskTaskPhase.Cancelled } -> PetJob.Stopped
                !status.verified -> PetJob.Idle
                else -> PetJob.Done
            }
        }
        else -> PetJob.Idle
    }
}

internal enum class PetMood { Idle, Typing, Listening, Thinking, Writing, Acting, Waiting, Queued, Success, Oops, Affection }
internal enum class PetDetail { None, Sprout, Sleep, Bubbles, Pencil, Gear, Question, Clock, Waves, Stars, Drop, Heart }
internal enum class PetEyes { Open, Wink, Happy, Sleep }

internal fun PetJob.reactionAfter(previous: PetJob): PetMood? = when {
    !previous.active -> null
    this == PetJob.Done -> PetMood.Success
    this == PetJob.Failed -> PetMood.Oops
    else -> null
}

internal fun PetJob.mood(listening: Boolean, preparing: Boolean, typing: Boolean): PetMood = when {
    listening -> PetMood.Listening
    this == PetJob.Waiting -> PetMood.Waiting
    this == PetJob.Acting || preparing -> PetMood.Acting
    this == PetJob.Writing -> PetMood.Writing
    this == PetJob.Thinking -> PetMood.Thinking
    this == PetJob.Queued -> PetMood.Queued
    typing -> PetMood.Typing
    else -> PetMood.Idle
}

internal data class PetPose(
    val lift: Float = 0f, val pressure: Float = 0f,
    val gaze: Float = 0f, val lookY: Float = 0f, val tilt: Float = 0f, val blink: Float = 1f,
    val eyes: PetEyes = PetEyes.Open, val cheeks: Float = 0f,
    val detail: PetDetail = PetDetail.None, val amount: Float = 1f, val phase: Float = 0f,
)

/** Local time starts when the mood changes. All geometry is in dp relative to the foot. */
internal fun petPose(mood: PetMood, seconds: Double, reduced: Boolean = false): PetPose {
    if (reduced) return PetPose(detail = when (mood) {
        PetMood.Waiting -> PetDetail.Question
        PetMood.Queued -> PetDetail.Clock
        PetMood.Listening -> PetDetail.Waves
        PetMood.Thinking -> PetDetail.Bubbles
        PetMood.Writing -> PetDetail.Pencil
        PetMood.Acting -> PetDetail.Gear
        else -> PetDetail.None
    })
    val t = (seconds % 42).toFloat()
    fun wave(period: Float) = sin(seconds * 2 * PI / period).toFloat()
    fun pulse(period: Float) = ((1 - cos(seconds * 2 * PI / period)) / 2).toFloat()
    fun window(start: Float, end: Float, ramp: Float): Float {
        val x = (minOf(t - start, end - t) / ramp).coerceIn(0f, 1f)
        return x * x * (3 - 2 * x)
    }
    fun bounce(start: Float, strength: Float): PetPose {
        val age = t - start
        val f = ((age - .10f) / .40f).coerceIn(0f, 1f)
        val jump = 4 * f * (1 - f)
        val squash = maxOf(0f, 1 - abs(age - .1f) / .1f) + maxOf(0f, 1 - abs(age - .5f) / .1f)
        return PetPose(lift = strength * jump, pressure = .11f * squash - .04f * jump)
    }
    val breath = pulse(3.8f)
    val blink = (abs(t % 4.8f - 2.1f) / .11f).coerceIn(.08f, 1f)
    val rest = PetPose(pressure = .028f * breath, blink = blink)
    return when (mood) {
        PetMood.Idle -> {
            val peek = window(1f, 4.2f, .8f) - window(18f, 21.5f, .9f)
            val wink = window(4.4f, 5.9f, .3f)
            val leaves = window(7.5f, 12f, 1f)
            val sleep = window(26f, 35f, 1.3f)
            val hop = bounce(14f, 5f)
            rest.copy(
                lift = hop.lift, pressure = rest.pressure + hop.pressure + sleep * .09f,
                gaze = peek * 2.8f, lookY = -leaves * 2 + sleep * 2,
                tilt = 12 * peek - 10 * wink + 14 * sleep, cheeks = wink,
                eyes = when {
                    sleep > .45f -> PetEyes.Sleep
                    t in 4.85f..5.32f -> PetEyes.Wink
                    hop.lift > 2 -> PetEyes.Happy
                    else -> PetEyes.Open
                },
                detail = when {
                    leaves > 0 -> PetDetail.Sprout
                    sleep > 0 -> PetDetail.Sleep
                    else -> PetDetail.None
                },
                amount = maxOf(leaves, sleep), phase = t % 2 / 2,
            )
        }
        PetMood.Typing -> rest.copy(lookY = 3f, gaze = 2.3f * wave(3.2f), tilt = 4f)
        PetMood.Thinking -> rest.copy(gaze = 2f, lookY = -2f, tilt = -7f + 3 * wave(3f),
            detail = PetDetail.Bubbles, phase = t % 1.8f / 1.8f)
        PetMood.Writing -> rest.copy(lookY = 2.7f, gaze = 2 * wave(1.9f),
            detail = PetDetail.Pencil, phase = wave(.68f))
        PetMood.Acting -> rest.copy(pressure = .055f * pulse(1.2f), tilt = 6 * wave(1.8f),
            detail = PetDetail.Gear, phase = t % 3 / 3)
        PetMood.Waiting -> rest.copy(tilt = 15f, gaze = 2f, lookY = -1f,
            detail = PetDetail.Question, phase = pulse(2.5f))
        PetMood.Queued -> rest.copy(lookY = 1f, detail = PetDetail.Clock, phase = t % 5 / 5)
        PetMood.Listening -> rest.copy(tilt = -8f, gaze = -2.5f, detail = PetDetail.Waves, phase = t % .9f / .9f)
        PetMood.Success, PetMood.Affection -> {
            val amount = window(0f, 1.6f, .28f)
            val hop = if (mood == PetMood.Success && t > .61f) bounce(.61f, 4f) else bounce(0f, 8f)
            hop.copy(eyes = if (amount > .35f) PetEyes.Happy else PetEyes.Open, cheeks = amount,
                detail = if (mood == PetMood.Success) PetDetail.Stars else PetDetail.Heart,
                amount = amount, phase = t / 1.6f)
        }
        PetMood.Oops -> {
            val amount = window(0f, 1.6f, .32f)
            rest.copy(pressure = .09f * amount, tilt = -12 * amount, lookY = 2 * amount,
                detail = PetDetail.Drop, amount = amount, phase = t / 1.6f)
        }
    }
}
