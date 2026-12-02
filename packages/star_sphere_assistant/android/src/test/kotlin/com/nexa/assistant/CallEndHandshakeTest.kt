package com.nexa.assistant

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

/**
 * Ending the call from outside the app (the notification's "End call", the
 * task swiped away): the call lives in Flutter, so the service tells it and
 * stays up until Flutter confirmed the end, or a bounded time passed.
 */
class CallEndHandshakeTest {
    private class Scheduler {
        val pending = mutableListOf<Pair<Long, () -> Unit>>()
        var cancelled = 0

        val schedule: (Long, () -> Unit) -> () -> Unit = { delay, run ->
            val entry = delay to run
            pending.add(entry)
            val cancel: () -> Unit = {
                if (pending.remove(entry)) cancelled++
            }
            cancel
        }

        /** The time passed: run what is still scheduled. */
        fun fire() {
            val due = pending.toList()
            pending.clear()
            due.forEach { it.second() }
        }
    }

    private val scheduler = Scheduler()
    private var stops = 0
    private val told = mutableListOf<String>()
    private val handshake = CallEndHandshake(
        schedule = scheduler.schedule,
        stop = { stops++ },
        timeoutMs = 4000,
    )

    @Test
    fun `task removed with Flutter listening - Flutter is told and the service waits`() {
        handshake.request("task_removed") { told.add(it) }

        assertEquals(listOf("task_removed"), told)
        assertEquals(0, stops, "stopping now would let the process die before the call is ended")
        assertEquals(listOf(4000L), scheduler.pending.map { it.first })
        assertTrue(handshake.pending)
    }

    @Test
    fun `Flutter confirms the end - the service stops once and the timeout is dropped`() {
        handshake.request("task_removed") { told.add(it) }
        handshake.confirmed()

        assertEquals(1, stops)
        assertEquals(1, scheduler.cancelled)
        assertFalse(handshake.pending)
        scheduler.fire()
        assertEquals(1, stops)
    }

    @Test
    fun `Flutter never confirms - the service stops when the bounded time passed`() {
        handshake.request("task_removed") { told.add(it) }
        scheduler.fire()

        assertEquals(1, stops)
        assertFalse(handshake.pending)
        // A late confirmation changes nothing.
        handshake.confirmed()
        assertEquals(1, stops)
    }

    @Test
    fun `no Flutter engine to tell - the service stops at once`() {
        handshake.request("task_removed", null)

        assertEquals(1, stops)
        assertTrue(scheduler.pending.isEmpty())
        assertFalse(handshake.pending)
    }

    @Test
    fun `a second request while one waits is not repeated`() {
        handshake.request("notification") { told.add(it) }
        handshake.request("task_removed") { told.add(it) }

        assertEquals(listOf("notification"), told)
        assertEquals(1, scheduler.pending.size)
        assertEquals(0, stops)
    }

    @Test
    fun `the service is destroyed while it waits - nothing runs later`() {
        handshake.request("task_removed") { told.add(it) }
        handshake.cancel()

        assertTrue(scheduler.pending.isEmpty())
        scheduler.fire()
        assertEquals(0, stops)
        assertFalse(handshake.pending)
    }

    @Test
    fun `a listener that throws still lets the service stop in time`() {
        handshake.request("task_removed") { throw IllegalStateException("engine gone") }

        assertEquals(1, stops)
        assertFalse(handshake.pending)
    }

    @Test
    fun `confirmed with no request stops nothing by itself`() {
        handshake.confirmed()
        assertEquals(0, stops)
    }
}
