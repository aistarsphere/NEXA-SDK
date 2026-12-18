package com.nexa.assistant

/**
 * Ending the call from outside the app: the notification's "End call" or
 * the task swiped away.
 *
 * The call runs in Flutter, so the service cannot end it itself: it tells
 * Flutter and must stay up until Flutter has ended the call (the service is
 * what keeps the process alive once the task is gone). Flutter confirms with
 * `callEnded`; if it never does, the service stops after [timeoutMs]. With no
 * Flutter engine to tell, it stops at once: nothing could end the call, and
 * the platform's own expiry (and the voice session id the SDK remembers for
 * the next launch) is the fallback.
 *
 * Pure logic (no Android types), so it is unit-tested on the JVM.
 *
 * @param schedule runs the block after the delay; returns its cancel.
 * @param stop stops the service.
 */
internal class CallEndHandshake(
    private val schedule: (delayMs: Long, run: () -> Unit) -> (() -> Unit),
    private val stop: () -> Unit,
    private val timeoutMs: Long = DEFAULT_TIMEOUT_MS,
) {
    companion object {
        /** Longer than the Dart side's own bound for ending the call (3 s). */
        const val DEFAULT_TIMEOUT_MS = 5000L
    }

    private var cancelTimeout: (() -> Unit)? = null

    /** An end was asked for and Flutter has not confirmed it yet. */
    var pending = false
        private set

    /**
     * The user asked to end the call ([reason]: `notification` or
     * `task_removed`). [tell] delivers it to Flutter; null when no engine
     * listens.
     */
    fun request(reason: String, tell: ((String) -> Unit)?) {
        if (pending) return
        if (tell == null) {
            stop()
            return
        }
        pending = true
        cancelTimeout = schedule(timeoutMs) { finish() }
        try {
            tell(reason)
        } catch (e: Exception) {
            // The engine went away between the check and the call.
            finish()
        }
    }

    /** Flutter ended the call (`callEnded`). */
    fun confirmed() {
        if (pending) finish()
    }

    /** The service is going away for another reason: nothing runs later. */
    fun cancel() {
        cancelTimeout?.invoke()
        cancelTimeout = null
        pending = false
    }

    private fun finish() {
        if (!pending) return
        cancel()
        stop()
    }
}
