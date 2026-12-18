package com.nexa.assistant

/**
 * An incoming-call push (contract `docs/contracts/incoming-call-v1.proposed.md`):
 * the push's data map, all strings. Pure: no Android types, so it is unit tested
 * on the JVM.
 */
internal sealed interface IncomingCallPush {
    val callId: String

    data class Invite(
        override val callId: String,
        val conversationId: String?,
        val callerName: String?,
        /** When the device stops ringing (epoch ms): the push's expiry, capped. */
        val ringUntilMs: Long,
    ) : IncomingCallPush

    data class Cancel(override val callId: String) : IncomingCallPush
}

internal sealed interface IncomingCallParse {
    /** Not a call message: the host handles it as before. */
    data object NotACall : IncomingCallParse

    /** A call message that cannot be used (reason is safe to log). */
    data class Invalid(val reason: String) : IncomingCallParse

    /** An invite that arrived after its expiry: not rung, reported as missed. */
    data class Expired(val callId: String, val conversationId: String?) : IncomingCallParse

    data class Ok(val push: IncomingCallPush) : IncomingCallParse
}

internal object IncomingCallPayload {
    const val KIND = "ss_kind"
    const val INVITE = "call.invite"
    const val CANCEL = "call.cancel"

    /** The device never rings longer than this, whatever the push says. */
    const val MAX_RING_MS = 60_000L

    private const val MAX_ID = 128
    private const val MAX_NAME = 64

    fun parse(data: Map<String, String?>, nowMs: Long): IncomingCallParse {
        val kind = data[KIND] ?: return IncomingCallParse.NotACall
        if (kind != INVITE && kind != CANCEL) {
            return if (kind.startsWith("call.")) IncomingCallParse.Invalid("unknown_kind")
            else IncomingCallParse.NotACall
        }
        val callId = data["call_id"]?.trim().orEmpty()
        if (callId.isEmpty() || callId.length > MAX_ID) return IncomingCallParse.Invalid("call_id")
        if (kind == CANCEL) return IncomingCallParse.Ok(IncomingCallPush.Cancel(callId))

        val conversationId = data["conversation_id"]?.trim()?.takeIf { it.isNotEmpty() && it.length <= MAX_ID }
        val expiresAt = data["expires_at"]?.trim()?.toLongOrNull()
            ?: return IncomingCallParse.Invalid("expires_at")
        if (expiresAt <= nowMs) return IncomingCallParse.Expired(callId, conversationId)
        val callerName = data["caller_name"]?.trim()?.takeIf { it.isNotEmpty() }?.take(MAX_NAME)
        return IncomingCallParse.Ok(
            IncomingCallPush.Invite(
                callId = callId,
                conversationId = conversationId,
                callerName = callerName,
                ringUntilMs = minOf(expiresAt, nowMs + MAX_RING_MS),
            ),
        )
    }
}
