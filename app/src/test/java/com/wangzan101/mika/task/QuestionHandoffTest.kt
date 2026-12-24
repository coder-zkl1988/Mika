package com.wangzan101.mika.task

import java.util.concurrent.CyclicBarrier
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import org.junit.Assert.*
import org.junit.Test

class QuestionHandoffTest {
    private var now = 100L
    private val visible = mutableListOf<Boolean>()
    private val gate = QuestionHandoff(Any(), { now }) { visible += it }.apply { publish("first") }
    private fun claim() = gate.claim("first", "desktop", 0, 1000)

    @Test fun staleEventsCannotConsumeOrHideTheNextQuestion() {
        assertEquals(1L, claim()!!.epoch)
        assertTrue(gate.publish("first"))
        assertFalse(gate.take("first", null))
        assertFalse(gate.take("first", "another", 1))
        assertFalse(gate.take("first", "desktop", 0))
        assertTrue(gate.take("first", "desktop", 1))
        assertFalse(gate.take("first", "desktop", 1))
        gate.publish("second")
        assertNotNull(gate.claim("second", "desktop", 0, 1000))
        assertFalse(gate.release("first", "desktop", 1))
        assertFalse(gate.take("first", "desktop", 1))
        assertTrue(gate.take("second", "desktop", 1))
        assertEquals(listOf(true, true), visible)
    }

    @Test fun returnIsFinalAndAnOldNotificationCannotAnswer() {
        claim()
        assertTrue(gate.reclaim("first", 1))
        assertNull(claim())
        assertFalse(gate.take("first", "desktop", 1))
        assertFalse(gate.take("first", null, 0))
        assertTrue(gate.take("first", null, 2))
        assertNull(gate.snapshot("first", 1000))
    }

    @Test fun onlyCurrentMonotoneHeartbeatsRenew() {
        claim()
        now += 9000
        assertTrue(gate.renew("first", "desktop", 1, 2))
        now += 9000
        assertFalse(gate.renew("first", "other", 1, 3))
        assertFalse(gate.renew("first", "desktop", 1, 2))
        assertFalse(gate.renew("first", "desktop", 1, 1))
        now += 1000
        assertFalse(gate.renew("first", "desktop", 1, 3))
        assertFalse(gate.take("first", "desktop", 1))
        assertNull(claim())
        assertTrue(gate.take("first", null, 2))
    }

    @Test fun lateRenderAndDisconnectionFallBackToPhone() {
        now += 1000
        assertNull(claim())
        assertTrue(gate.take("first", null))
        gate.publish("next")
        assertNotNull(gate.claim("next", "desk", 0, 1000))
        gate.disconnect("desk")
        assertFalse(gate.take("next", "desk", 1))
        assertTrue(gate.take("next", null))
    }

    @Test fun racingPhoneReclaimAndAnswerHaveExactlyOneWinner() {
        val executor = Executors.newFixedThreadPool(2)
        try {
            repeat(50) { index ->
                val ask = "round-$index"
                gate.publish(ask)
                assertNotNull(gate.claim(ask, "desk", 0, 1000))
                val ready = CyclicBarrier(2)
                val desktop = executor.submit<Boolean> {
                    ready.await(5, TimeUnit.SECONDS)
                    gate.take(ask, "desk", 1)
                }
                val phone = executor.submit<Boolean> {
                    ready.await(5, TimeUnit.SECONDS)
                    gate.reclaim(ask, 1)
                }
                val desktopWon = desktop.get(6, TimeUnit.SECONDS)
                val phoneWon = phone.get(6, TimeUnit.SECONDS)
                assertTrue(desktopWon xor phoneWon)
                assertEquals(phoneWon, gate.take(ask, null, 2))
                assertFalse(gate.take(ask, "desk", 1))
            }
        } finally {
            executor.shutdownNow()
            assertTrue(executor.awaitTermination(5, TimeUnit.SECONDS))
        }
    }
}
