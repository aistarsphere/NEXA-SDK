package com.nexa.assistant

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** Every incoming call ends in exactly one state. */
class IncomingCallBookTest {
    @Test
    fun `a repeated invite is ignored`() {
        val b = IncomingCallBook()
        assertTrue(b.offer("c1"))
        assertFalse(b.offer("c1"))
        assertEquals(IncomingCallState.RINGING, b.state("c1"))
    }

    @Test
    fun `a decided call never changes again`() {
        for (first in listOf(IncomingCallState.DECLINED, IncomingCallState.MISSED, IncomingCallState.CANCELLED)) {
            val b = IncomingCallBook()
            b.offer("c1")
            assertTrue(b.move("c1", first))
            for (later in IncomingCallState.entries) assertFalse(b.move("c1", later), "$first -> $later")
            assertEquals(first, b.state("c1"))
            assertFalse(b.offer("c1"), "a late repeat of the invite does not ring again")
        }
    }

    @Test
    fun `an answered call can only end`() {
        val b = IncomingCallBook()
        b.offer("c1")
        assertFalse(b.move("c1", IncomingCallState.ENDED), "a ringing call is not ended")
        assertTrue(b.move("c1", IncomingCallState.ANSWERED))
        assertFalse(b.move("c1", IncomingCallState.MISSED), "a late expiry")
        assertFalse(b.move("c1", IncomingCallState.CANCELLED), "a late cancel")
        assertTrue(b.move("c1", IncomingCallState.ENDED))
        assertFalse(b.move("c1", IncomingCallState.ENDED))
    }

    @Test
    fun `unknown calls are refused and expired arrivals are remembered`() {
        val b = IncomingCallBook()
        assertFalse(b.move("x", IncomingCallState.ANSWERED))
        assertNull(b.state("x"))
        assertTrue(b.missedUnrung("c2"))
        assertFalse(b.offer("c2"))
        assertFalse(b.missedUnrung("c2"))
    }

    @Test
    fun `old decided calls are forgotten, ringing ones kept`() {
        val b = IncomingCallBook(remember = 2)
        b.offer("ring")
        b.offer("a"); b.move("a", IncomingCallState.DECLINED)
        b.offer("b")
        assertNull(b.state("a"))
        assertEquals(IncomingCallState.RINGING, b.state("ring"))
        assertEquals(IncomingCallState.RINGING, b.state("b"))
    }
}
