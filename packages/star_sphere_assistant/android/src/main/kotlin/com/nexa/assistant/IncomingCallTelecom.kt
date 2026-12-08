package com.nexa.assistant

import android.content.Context
import android.net.Uri
import android.os.Build
import android.telecom.DisconnectCause
import android.util.Log
import androidx.core.telecom.CallAttributesCompat
import androidx.core.telecom.CallsManager
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.launch

/**
 * Registers each incoming call with the platform's call management
 * (Core-Telecom, self-managed), so the system knows a call is ringing or
 * active: other calls, Bluetooth headsets, watches and car kits see it, and
 * the system's Answer / Reject (for example on a headset) reach the SDK.
 *
 * Best effort: when Telecom refuses (an old device, a policy), the call
 * still rings through its notification.
 */
internal class IncomingCallTelecom(
    context: Context,
    /** The system answered the call (headset, watch, car). */
    private val onSystemAnswer: (String) -> Unit,
    /** The system ended the call (rejected or disconnected outside the SDK). */
    private val onSystemDisconnect: (String) -> Unit,
) {
    private sealed interface Command {
        data object Answer : Command
        data class End(val cause: Int) : Command
    }

    private val app = context.applicationContext
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    private val calls = HashMap<String, Channel<Command>>()
    private var manager: CallsManager? = null

    private fun manager(): CallsManager? {
        manager?.let { return it }
        if (Build.VERSION.SDK_INT < 26) return null
        return try {
            CallsManager(app).also {
                it.registerAppWithTelecom(CallsManager.CAPABILITY_BASELINE)
                manager = it
            }
        } catch (e: Exception) {
            Log.w(TAG, "telecom unavailable: ${e.javaClass.simpleName}")
            null
        }
    }

    fun ringing(callId: String, displayName: CharSequence) {
        val m = manager() ?: return
        val commands = Channel<Command>(Channel.UNLIMITED)
        calls[callId] = commands
        val attributes = CallAttributesCompat(
            displayName = displayName,
            address = Uri.fromParts("starsphere", callId, null),
            direction = CallAttributesCompat.DIRECTION_INCOMING,
            callType = CallAttributesCompat.CALL_TYPE_AUDIO_CALL,
        )
        scope.launch {
            try {
                m.addCall(
                    attributes,
                    onAnswer = { _ -> onSystemAnswer(callId) },
                    onDisconnect = { _ -> onSystemDisconnect(callId) },
                    onSetActive = {},
                    onSetInactive = {},
                ) {
                    Log.i(TAG, "telecom call added")
                    launch {
                        for (c in commands) {
                            when (c) {
                                Command.Answer -> answer(CallAttributesCompat.CALL_TYPE_AUDIO_CALL)
                                is Command.End -> {
                                    disconnect(DisconnectCause(c.cause))
                                    break
                                }
                            }
                        }
                    }
                }
            } catch (e: Exception) {
                Log.w(TAG, "telecom addCall failed: ${e.javaClass.simpleName}")
                calls.remove(callId)
            }
        }
    }

    fun answer(callId: String) {
        calls[callId]?.trySend(Command.Answer)
    }

    /** [cause]: a `DisconnectCause` code (LOCAL, REJECTED, MISSED, REMOTE, CANCELED). */
    fun end(callId: String, cause: Int) {
        val commands = calls.remove(callId) ?: return
        commands.trySend(Command.End(cause))
        commands.close()
    }

    private companion object {
        const val TAG = "ss-call"
    }
}
