package com.nexa.assistant

import android.app.Activity
import android.app.KeyguardManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.Build
import android.util.Log
import android.view.WindowManager
import androidx.core.content.ContextCompat

/**
 * An incoming call answered on a locked phone is shown over the lock screen,
 * without an unlock (as a phone call is): the host's activity gets
 * "show when locked" while that call lasts. Armed at such an Answer;
 * disarmed at the first of: the unlock, the call's end, the process dying.
 * The host's Dart side shows only the call's controls while the phone is
 * locked (the rest of the app waits for the unlock).
 */
internal object CallScreenOverLock {
    private const val TAG = "ss-call"

    /** The answered call is shown over the lock screen. */
    @Volatile
    var armed = false
        private set

    /** Plugins with an activity apply the flag. Main thread. */
    val listeners = mutableSetOf<(Boolean) -> Unit>()

    private var unlockReceiver: BroadcastReceiver? = null

    fun locked(context: Context): Boolean =
        (context.getSystemService(Context.KEYGUARD_SERVICE) as KeyguardManager).isKeyguardLocked

    /** Main thread. */
    fun arm(context: Context) {
        if (armed) return
        armed = true
        Log.i(TAG, "call over the lock screen")
        val app = context.applicationContext
        if (unlockReceiver == null) {
            val r = object : BroadcastReceiver() {
                override fun onReceive(c: Context, i: Intent) = disarm(app)
            }
            ContextCompat.registerReceiver(
                app, r, IntentFilter(Intent.ACTION_USER_PRESENT), ContextCompat.RECEIVER_NOT_EXPORTED,
            )
            unlockReceiver = r
        }
        listeners.toList().forEach { it(true) }
    }

    /** Main thread. */
    fun disarm(context: Context) {
        if (!armed) return
        armed = false
        Log.i(TAG, "call over the lock screen: off")
        unlockReceiver?.let {
            try {
                context.applicationContext.unregisterReceiver(it)
            } catch (_: IllegalArgumentException) {
            }
        }
        unlockReceiver = null
        listeners.toList().forEach { it(false) }
    }

    /** Shows [activity] over the lock screen (or stops). */
    fun apply(activity: Activity, on: Boolean) {
        if (Build.VERSION.SDK_INT >= 27) {
            activity.setShowWhenLocked(on)
            activity.setTurnScreenOn(on)
        } else {
            @Suppress("DEPRECATION")
            val flags = WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON
            if (on) activity.window.addFlags(flags) else activity.window.clearFlags(flags)
        }
    }
}
