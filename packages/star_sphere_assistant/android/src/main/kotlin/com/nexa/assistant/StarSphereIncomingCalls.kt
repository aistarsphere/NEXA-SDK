package com.nexa.assistant

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.media.RingtoneManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.telecom.DisconnectCause
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.app.Person

/**
 * Native incoming calls for Star Sphere SDK hosts (Android).
 *
 * The host's push receiver hands every push's data map to [handlePush]; the
 * SDK takes the call messages (`ss_kind` = `call.invite` / `call.cancel`)
 * and returns false for everything else. An invite rings like a phone call:
 * a call-style notification with Answer and Decline, a full-screen ringing
 * screen over the lock screen, the device's ringtone, and a call registered
 * with the system's call management (Core-Telecom).
 *
 * Every call ends in one state: answered (then ended), declined, missed (it
 * expired) or cancelled (the caller withdrew it). Answer opens the host app;
 * the host's Dart side receives `answered` and starts the voice call.
 *
 * Logs carry the call id only: never the caller name or the push.
 */
object StarSphereIncomingCalls {
    private const val TAG = "ss-call"
    internal const val CHANNEL = "ss_incoming_call_v1"
    private const val NOTIFICATION_TAG = "ss_incoming_call"
    internal const val EXTRA_CALL_ID = "ss_call_id"

    internal data class Event(
        val event: String,
        val callId: String,
        val conversationId: String?,
        /** Answered on a locked phone: the call shows over the lock screen. */
        val overLock: Boolean = false,
        /** Ringing only: the name the app's ringing screen shows (never logged). */
        val callerName: String? = null,
    ) {
        fun toMap(): Map<String, Any?> = mapOf(
            "type" to "incoming_call",
            "event" to event,
            "call_id" to callId,
            "conversation_id" to conversationId,
            "over_lock" to overLock,
            "caller_name" to callerName,
        )
    }

    private val main = Handler(Looper.getMainLooper())
    private val book = IncomingCallBook()
    private val invites = HashMap<String, IncomingCallPush.Invite>()
    private val expiries = HashMap<String, Runnable>()
    private var telecom: IncomingCallTelecom? = null

    /** The answer the Dart side has not taken yet (cold start). */
    private var pendingAnswer: Event? = null

    /**
     * The plugin of each attached Flutter engine. An app can run more than
     * one (a push library's background isolate): an event goes to the
     * engines whose Dart side listens, and counts as delivered if one did.
     */
    internal val listeners = mutableSetOf<(Event) -> Boolean>()

    /** Ringing screens on display, told when their call stops ringing. */
    internal val screens = mutableSetOf<(String) -> Unit>()

    /**
     * A push arrived (any thread). Returns true when it was a call message
     * and the SDK handled it; false for any other push.
     */
    @JvmStatic
    fun handlePush(context: Context, data: Map<String, String?>): Boolean {
        val parsed = IncomingCallPayload.parse(data, System.currentTimeMillis())
        if (parsed is IncomingCallParse.NotACall) return false
        val app = context.applicationContext
        main.post { onParsed(app, parsed) }
        return true
    }

    private fun onParsed(context: Context, parsed: IncomingCallParse) {
        when (parsed) {
            IncomingCallParse.NotACall -> Unit
            is IncomingCallParse.Invalid -> Log.w(TAG, "push refused: ${parsed.reason}")
            is IncomingCallParse.Expired -> {
                Log.i(TAG, "invite expired on arrival ${parsed.callId}")
                if (book.missedUnrung(parsed.callId)) {
                    deliver(Event("missed", parsed.callId, parsed.conversationId))
                }
            }
            is IncomingCallParse.Ok -> when (val push = parsed.push) {
                is IncomingCallPush.Invite -> ring(context, push)
                is IncomingCallPush.Cancel -> finish(context, push.callId, IncomingCallState.CANCELLED)
            }
        }
    }

    private fun ring(context: Context, invite: IncomingCallPush.Invite) {
        if (!book.offer(invite.callId)) {
            Log.i(TAG, "invite repeated ${invite.callId}")
            return
        }
        invites[invite.callId] = invite
        Log.i(TAG, "ringing ${invite.callId}")
        // Locked: the app's own ringing screen shows over the lock screen.
        if (CallScreenOverLock.locked(context)) CallScreenOverLock.arm(context)
        val name = invite.callerName ?: context.getString(R.string.nexa_incoming_default_caller)
        telecom(context).ringing(invite.callId, name)
        val delay = (invite.ringUntilMs - System.currentTimeMillis()).coerceAtLeast(0)
        val expire = Runnable { finish(context, invite.callId, IncomingCallState.MISSED) }
        expiries[invite.callId] = expire
        main.postDelayed(expire, delay)
        try {
            notify(context, invite, name, delay)
        } catch (e: SecurityException) {
            // Notifications not allowed: Telecom still has the call; it
            // expires as missed.
            Log.w(TAG, "notification refused ${invite.callId}")
        }
        deliver(Event("ringing", invite.callId, invite.conversationId, callerName = name))
    }

    /** The call ringing now, for an app screen that opens while it rings. */
    internal fun ringing(context: Context): Map<String, Any?>? {
        val invite = invites.values.lastOrNull { book.state(it.callId) == IncomingCallState.RINGING } ?: return null
        val name = invite.callerName ?: context.getString(R.string.nexa_incoming_default_caller)
        return Event("ringing", invite.callId, invite.conversationId, callerName = name).toMap()
    }

    /** The user answered (ringing screen, notification or system). Main thread. */
    internal fun answer(context: Context, callId: String): Boolean {
        val invite = invites[callId]
        if (!book.move(callId, IncomingCallState.ANSWERED)) return false
        Log.i(TAG, "answered $callId")
        stopRinging(context, callId)
        // Telecom is for the ringing (system answer, headsets, other calls).
        // Once answered, the voice call runs like an outgoing one: an active
        // self-managed Telecom call owns the audio route (on the Nubia it
        // stayed on the earpiece and the app's speaker button did nothing).
        telecom(context).end(callId, DisconnectCause.LOCAL)
        // Locked: the call is shown over the lock screen, no unlock asked.
        val overLock = CallScreenOverLock.locked(context)
        if (overLock) CallScreenOverLock.arm(context)
        val event = Event("answered", callId, invite?.conversationId, overLock)
        if (!deliver(event)) {
            // No app screen yet (not running, or the lock screen is still
            // up): the app takes it when it opens. Nobody opening it within
            // [ANSWER_PICKUP_MS] ends the call, so the system does not keep
            // a call that never began.
            pendingAnswer = event
            main.postDelayed({
                if (pendingAnswer?.callId == callId) {
                    pendingAnswer = null
                    Log.i(TAG, "answer not taken $callId")
                    ended(context, callId)
                }
            }, ANSWER_PICKUP_MS)
        }
        return true
    }

    /** How long an answer may wait for the app to open. */
    private const val ANSWER_PICKUP_MS = 60_000L

    /** The user declined (ringing screen or notification). Main thread. */
    internal fun decline(context: Context, callId: String) =
        finish(context, callId, IncomingCallState.DECLINED)

    /** The host reports that an answered call is over. Main thread. */
    internal fun ended(context: Context, callId: String) {
        if (!book.move(callId, IncomingCallState.ENDED)) return
        Log.i(TAG, "ended $callId")
        CallScreenOverLock.disarm(context)
        invites.remove(callId)
        telecom(context).end(callId, DisconnectCause.LOCAL)
    }

    /** The answer Dart has not received yet, once. */
    internal fun takePendingAnswer(): Map<String, Any?>? {
        val e = pendingAnswer ?: return null
        pendingAnswer = null
        return e.toMap()
    }

    internal fun invite(callId: String): IncomingCallPush.Invite? =
        if (book.state(callId) == IncomingCallState.RINGING) invites[callId] else null

    private fun finish(context: Context, callId: String, to: IncomingCallState) {
        if (!book.move(callId, to)) return
        Log.i(TAG, "${to.wire} $callId")
        if (invites.keys.none { it != callId && book.state(it) == IncomingCallState.RINGING }) {
            CallScreenOverLock.disarm(context)
        }
        val invite = invites.remove(callId)
        stopRinging(context, callId)
        telecom(context).end(
            callId,
            when (to) {
                IncomingCallState.DECLINED -> DisconnectCause.REJECTED
                IncomingCallState.MISSED -> DisconnectCause.MISSED
                // The caller withdrew. Android 14+ VoIP calls accept only
                // LOCAL, REMOTE, MISSED and REJECTED (CANCELED threw and left
                // the Telecom call ringing on a Xiaomi, Android 17).
                IncomingCallState.CANCELLED -> DisconnectCause.REMOTE
                else -> DisconnectCause.LOCAL
            },
        )
        deliver(Event(to.wire, callId, invite?.conversationId))
    }

    private fun stopRinging(context: Context, callId: String) {
        expiries.remove(callId)?.let(main::removeCallbacks)
        nm(context).cancel(NOTIFICATION_TAG, callId.hashCode())
        screens.toList().forEach { it(callId) }
    }

    private fun deliver(event: Event): Boolean =
        listeners.toList().map { it(event) }.any { it }

    private fun telecom(context: Context): IncomingCallTelecom =
        telecom ?: IncomingCallTelecom(
            context,
            onSystemAnswer = { id -> main.post { if (answer(context, id)) openHost(context) } },
            onSystemDisconnect = { id ->
                main.post {
                    when (book.state(id)) {
                        IncomingCallState.RINGING -> decline(context, id)
                        // Hung up outside the app (headset, car, watch): the
                        // host ends its voice call.
                        IncomingCallState.ANSWERED -> if (book.move(id, IncomingCallState.ENDED)) {
                            Log.i(TAG, "ended by the system $id")
                            CallScreenOverLock.disarm(context)
                            if (pendingAnswer?.callId == id) pendingAnswer = null
                            telecom(context).end(id, DisconnectCause.REMOTE)
                            deliver(Event("ended", id, invites.remove(id)?.conversationId))
                        }
                        else -> Unit
                    }
                }
            },
        ).also { telecom = it }

    private fun hostIntent(context: Context): Intent? =
        context.packageManager.getLaunchIntentForPackage(context.packageName)
            ?.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)

    /** Brings the host app to the front (after Answer). */
    internal fun openHost(context: Context) {
        val launch = hostIntent(context) ?: return
        try {
            context.startActivity(launch)
        } catch (e: Exception) {
            Log.w(TAG, "host not opened: ${e.javaClass.simpleName}")
        }
    }

    private fun nm(context: Context) =
        context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

    private fun ensureChannel(context: Context) {
        if (Build.VERSION.SDK_INT < 26) return
        val nm = nm(context)
        if (nm.getNotificationChannel(CHANNEL) != null) return
        val channel = NotificationChannel(
            CHANNEL,
            context.getString(R.string.nexa_incoming_channel),
            NotificationManager.IMPORTANCE_HIGH,
        ).apply {
            setSound(
                RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE),
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_NOTIFICATION_RINGTONE)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                    .build(),
            )
            enableVibration(true)
            vibrationPattern = longArrayOf(0, 800, 800)
            lockscreenVisibility = android.app.Notification.VISIBILITY_PUBLIC
        }
        nm.createNotificationChannel(channel)
    }

    private fun notify(context: Context, invite: IncomingCallPush.Invite, name: String, timeoutMs: Long) {
        ensureChannel(context)
        val id = invite.callId
        val code = id.hashCode()
        // The app's own ringing screen (the SDK draws it in the app's design),
        // over the lock screen when locked.
        val screen = PendingIntent.getActivity(
            context, code,
            hostIntent(context) ?: IncomingCallActivity.intent(context, id, IncomingCallActivity.ACTION_SHOW),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val answer = PendingIntent.getActivity(
            context, code + 1,
            IncomingCallActivity.intent(context, id, IncomingCallActivity.ACTION_ANSWER),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val decline = PendingIntent.getBroadcast(
            context, code + 2,
            Intent(context, IncomingCallActionReceiver::class.java)
                .setAction(IncomingCallActionReceiver.ACTION_DECLINE)
                .putExtra(EXTRA_CALL_ID, id),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val caller = Person.Builder().setName(name).setImportant(true).build()
        val n = NotificationCompat.Builder(context, CHANNEL)
            .setSmallIcon(Notifications.smallIcon(context))
            .setContentTitle(name)
            .setContentText(context.getString(R.string.nexa_incoming_title))
            .setCategory(NotificationCompat.CATEGORY_CALL)
            .setPriority(NotificationCompat.PRIORITY_MAX)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setOngoing(true)
            .setAutoCancel(false)
            .setContentIntent(screen)
            .setFullScreenIntent(screen, true)
            .setTimeoutAfter(timeoutMs)
            .setStyle(NotificationCompat.CallStyle.forIncomingCall(caller, decline, answer))
            .setSound(RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE))
            .build()
        n.flags = n.flags or android.app.Notification.FLAG_INSISTENT
        nm(context).notify(NOTIFICATION_TAG, code, n)
    }
}
