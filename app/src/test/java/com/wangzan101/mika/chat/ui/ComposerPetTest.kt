package com.wangzan101.mika.chat.ui

import com.wangzan101.mika.core.frontdesk.DeskTaskPhase
import com.wangzan101.mika.core.frontdesk.DeskTaskView
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class ComposerPetTest {
    private fun turn(status: ExchangeStatus) = Exchange("test", emptyList(), status, true)
    private fun task(phase: DeskTaskPhase) = DeskTaskView("task", "test", phase, null, null)

    @Test fun positionFollowsTheInputWidthAndAvoidsTheCorners() {
        assertEquals(80f, petCenter(320f, .25f), .01f)
        assertEquals(31f, petCenter(320f, -1f), .01f)
        assertEquals(249f, petCenter(280f, 3f), .01f)
        assertEquals(23f, petCenter(46f, .25f), .01f)
    }

    @Test fun followTheCurrentReplyAndLetARequestForInputTakePriority() {
        val thinking = turn(ExchangeStatus.Working).copy(deskReply = "")
        val ui = ChatUi(exchanges = listOf(thinking))
        assertEquals(PetJob.Thinking, ui.petJob())
        assertEquals(PetJob.Writing, ui.copy(exchanges = listOf(thinking.copy(deskReply = "Hello"))).petJob())
        assertEquals(PetJob.Writing, ui.copy(exchanges = listOf(thinking.copy(draft = "Reply"))).petJob())
        assertEquals(PetJob.Acting, ui.copy(deskTasks = listOf(task(DeskTaskPhase.Running))).petJob())
        assertEquals(PetJob.Waiting, ui.copy(deskTasks = listOf(task(DeskTaskPhase.Running), task(DeskTaskPhase.NeedsYou))).petJob())
        assertEquals(PetJob.Waiting, ui.copy(composer = ComposerMode.Answer).petJob())
        assertEquals(PetJob.Waiting, ChatUi(exchanges = listOf(turn(ExchangeStatus.NeedsConfirmation("confirm", "", 1)))).petJob())
        assertEquals(PetJob.Queued, ChatUi(deskTasks = listOf(task(DeskTaskPhase.Queued))).petJob())
        assertEquals(PetMood.Listening, PetJob.Acting.mood(listening = true, preparing = false, typing = true))
        assertEquals(PetMood.Acting, PetJob.Idle.mood(listening = false, preparing = true, typing = false))
        assertEquals(PetMood.Typing, PetJob.Idle.mood(listening = false, preparing = false, typing = true))
    }

    @Test fun celebrateOnlyFreshSuccessAndDoNotCelebrateFailureOrCancellation() {
        val done = turn(ExchangeStatus.Done("ok", null)).copy(deskTasks = listOf("task"))
        val ui = ChatUi(exchanges = listOf(done))
        assertNull(ui.petJob().reactionAfter(PetJob.Idle))
        assertNull(ui.petJob().reactionAfter(PetJob.Done))
        assertEquals(PetMood.Success, ui.petJob().reactionAfter(PetJob.Writing))
        assertEquals(PetMood.Oops, ui.copy(deskTasks = listOf(task(DeskTaskPhase.Failed))).petJob().reactionAfter(PetJob.Acting))
        assertNull(ui.copy(deskTasks = listOf(task(DeskTaskPhase.Cancelled))).petJob().reactionAfter(PetJob.Acting))
        assertNull(ui.copy(exchanges = listOf(turn(ExchangeStatus.Cancelled()))).petJob().reactionAfter(PetJob.Thinking))
        assertNull(ui.copy(exchanges = listOf(turn(ExchangeStatus.Done("", null, verified = false)))).petJob().reactionAfter(PetJob.Acting))
        assertEquals(PetMood.Oops, ui.copy(exchanges = listOf(turn(ExchangeStatus.Failed("offline")))).petJob().reactionAfter(PetJob.Thinking))
    }

    @Test fun idleGesturesGiveWayToTypingAndWork() {
        assertEquals(PetEyes.Wink, petPose(PetMood.Idle, 5.0).eyes)
        assertEquals(PetDetail.Sprout, petPose(PetMood.Idle, 9.0).detail)
        assertEquals(PetEyes.Sleep, petPose(PetMood.Idle, 30.0).eyes)
        assertEquals(PetDetail.None, petPose(PetMood.Typing, 9.0).detail)
        assertEquals(PetDetail.Heart, petPose(PetMood.Affection, .4).detail)
        assertEquals(PetDetail.Stars, petPose(PetMood.Success, .4).detail)
        assertEquals(PetDetail.Bubbles, petPose(PetMood.Thinking, 9.0).detail)
        assertEquals(PetDetail.Pencil, petPose(PetMood.Writing, 9.0).detail)
        assertEquals(PetDetail.Question, petPose(PetMood.Waiting, 9.0).detail)
    }

    @Test fun thePeaStaysInTheFortyDpStripAndReducedMotionDoesNotTick() {
        for (mode in PetMood.entries) {
            assertEquals(petPose(mode, .3, reduced = true), petPose(mode, 11.0, reduced = true))
            for (frame in 0..4200) {
                val pose = petPose(mode, frame / 100.0)
                assertTrue(pose.lift >= 0f && pose.lift + 30f * (1 - pose.pressure) <= 40f)
                assertTrue(pose.amount in 0f..1f)
            }
        }
    }
}
