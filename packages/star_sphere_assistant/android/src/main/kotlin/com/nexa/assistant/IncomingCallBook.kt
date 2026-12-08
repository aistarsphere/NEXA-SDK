package com.nexa.assistant

/** Where an incoming call is. Every call ends in exactly one terminal state. */
internal enum class IncomingCallState(val wire: String) {
    RINGING("ringing"),
    ANSWERED("answered"),
    DECLINED("declined"),
    MISSED("missed"),
    CANCELLED("cancelled"),

    /** An answered call that is over (the host reported the end). */
    ENDED("ended");

    val isTerminal get() = this != RINGING && this != ANSWERED
}

/**
 * The calls this process knows, by id. Pure state: no Android types.
 *
 * * A repeated invite for a known id is ignored (FCM can deliver twice).
 * * Only a ringing call can be answered, declined, missed or cancelled;
 *   only an answered call can end. Anything else is refused, so a late
 *   expiry or a second tap never changes a decided call.
 */
internal class IncomingCallBook(private val remember: Int = 32) {
    private val calls = LinkedHashMap<String, IncomingCallState>()

    fun state(callId: String): IncomingCallState? = calls[callId]

    /** True when the call is new and now ringing. */
    fun offer(callId: String): Boolean {
        if (calls.containsKey(callId)) return false
        calls[callId] = IncomingCallState.RINGING
        while (calls.size > remember) {
            val oldest = calls.entries.firstOrNull { it.value.isTerminal } ?: break
            calls.remove(oldest.key)
        }
        return true
    }

    /** Records a call that was never rung (it arrived expired). */
    fun missedUnrung(callId: String): Boolean {
        if (calls.containsKey(callId)) return false
        calls[callId] = IncomingCallState.MISSED
        return true
    }

    /** True when the move was allowed and made. */
    fun move(callId: String, to: IncomingCallState): Boolean {
        val from = calls[callId] ?: return false
        val ok = when (from) {
            IncomingCallState.RINGING -> to != IncomingCallState.RINGING && to != IncomingCallState.ENDED
            IncomingCallState.ANSWERED -> to == IncomingCallState.ENDED
            else -> false
        }
        if (ok) calls[callId] = to
        return ok
    }
}
