package com.nexa.assistant

import kotlin.test.Test
import kotlin.test.assertEquals

/** Incoming-call pushes: what rings, what is refused, what is not ours. */
class IncomingCallPayloadTest {
    private val now = 1_000_000L
    private fun parse(vararg kv: Pair<String, String?>) = IncomingCallPayload.parse(mapOf(*kv), now)

    @Test
    fun `other pushes are not calls`() {
        assertEquals(IncomingCallParse.NotACall, parse("type" to "order.status"))
        assertEquals(IncomingCallParse.NotACall, parse("ss_kind" to "notice"))
    }

    @Test
    fun `an invite rings until its expiry, capped at 60 s`() {
        assertEquals(
            IncomingCallParse.Ok(IncomingCallPush.Invite("c1", "conv", "Agent", now + 30_000)),
            parse("ss_kind" to "call.invite", "call_id" to "c1", "conversation_id" to "conv",
                "caller_name" to " Agent ", "expires_at" to "${now + 30_000}"),
        )
        assertEquals(
            IncomingCallParse.Ok(IncomingCallPush.Invite("c1", null, null, now + 60_000)),
            parse("ss_kind" to "call.invite", "call_id" to "c1", "expires_at" to "${now + 600_000}"),
        )
    }

    @Test
    fun `an invite that arrives expired is missed, not rung`() {
        assertEquals(
            IncomingCallParse.Expired("c1", "conv"),
            parse("ss_kind" to "call.invite", "call_id" to "c1", "conversation_id" to "conv", "expires_at" to "$now"),
        )
    }

    @Test
    fun `a cancel names its call`() {
        assertEquals(
            IncomingCallParse.Ok(IncomingCallPush.Cancel("c1")),
            parse("ss_kind" to "call.cancel", "call_id" to "c1"),
        )
    }

    @Test
    fun `unusable call messages are refused with a reason`() {
        assertEquals(IncomingCallParse.Invalid("call_id"), parse("ss_kind" to "call.invite", "expires_at" to "${now + 1}"))
        assertEquals(IncomingCallParse.Invalid("call_id"), parse("ss_kind" to "call.cancel", "call_id" to " "))
        assertEquals(IncomingCallParse.Invalid("call_id"), parse("ss_kind" to "call.cancel", "call_id" to "x".repeat(129)))
        assertEquals(IncomingCallParse.Invalid("expires_at"), parse("ss_kind" to "call.invite", "call_id" to "c1"))
        assertEquals(IncomingCallParse.Invalid("expires_at"), parse("ss_kind" to "call.invite", "call_id" to "c1", "expires_at" to "2026-12-09T10:00:00Z"))
        assertEquals(IncomingCallParse.Invalid("unknown_kind"), parse("ss_kind" to "call.transfer", "call_id" to "c1"))
    }

    /** The Engine's voice-calls/v1 fixtures (draft.4, 869e43f): push-data.fcm-invite / fcm-cancel. */
    @Test
    fun `the Engine's FCM invite and cancel fixtures parse`() {
        val expires = now + 30_000
        assertEquals(
            IncomingCallParse.Ok(
                IncomingCallPush.Invite("call_7Qm2xK9pLr4sT1vW8yZ0aB", "cv_Q2m9xK4pLr7sT1vW", "AMEER", expires),
            ),
            parse(
                "ss_kind" to "call.invite", "call_id" to "call_7Qm2xK9pLr4sT1vW8yZ0aB",
                "conversation_id" to "cv_Q2m9xK4pLr7sT1vW", "caller_name" to "AMEER",
                "expires_at" to "$expires", "reason_kind" to "order.delivered",
            ),
        )
        assertEquals(
            IncomingCallParse.Ok(IncomingCallPush.Cancel("call_7Qm2xK9pLr4sT1vW8yZ0aB")),
            parse(
                "ss_kind" to "call.cancel", "call_id" to "call_7Qm2xK9pLr4sT1vW8yZ0aB",
                "cancel_reason" to "answered_elsewhere",
            ),
        )
    }
}
