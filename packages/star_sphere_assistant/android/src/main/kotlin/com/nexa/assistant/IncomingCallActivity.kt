package com.nexa.assistant

import android.app.Activity
import android.app.KeyguardManager
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.view.WindowManager

/**
 * No screen of its own: the ringing and the call are drawn by the app, in
 * its design (the SDK's ringing screen and call screen, one flow). This
 * activity only brings the app up from the notification: Android 12+
 * requires an activity for that, and the notification's Answer starts the
 * call from here first (ACTION_ANSWER).
 */
class IncomingCallActivity : Activity() {
    companion object {
        internal const val ACTION_SHOW = "com.nexa.assistant.incoming.SHOW"
        internal const val ACTION_ANSWER = "com.nexa.assistant.incoming.ANSWER"

        internal fun intent(context: Context, callId: String, action: String): Intent =
            Intent(context, IncomingCallActivity::class.java)
                .setAction(action)
                .putExtra(StarSphereIncomingCalls.EXTRA_CALL_ID, callId)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_NO_USER_ACTION)
    }

    private var callId: String? = null

    /** This screen answered: it stays until it handed over to the app. */
    private var answering = false
    private val stopped: (String) -> Unit = { id -> if (id == callId && !answering) finish() }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (Build.VERSION.SDK_INT >= 27) {
            setShowWhenLocked(true)
            setTurnScreenOn(true)
        } else {
            @Suppress("DEPRECATION")
            window.addFlags(
                WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                    WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON,
            )
        }
        StarSphereIncomingCalls.screens.add(stopped)
        handle(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handle(intent)
    }

    override fun onDestroy() {
        StarSphereIncomingCalls.screens.remove(stopped)
        super.onDestroy()
    }

    private fun handle(intent: Intent?) {
        val id = intent?.getStringExtra(StarSphereIncomingCalls.EXTRA_CALL_ID)
        callId = id
        if (id != null && intent.action == ACTION_ANSWER && StarSphereIncomingCalls.invite(id) != null) {
            answer(id)
            return
        }
        // ACTION_SHOW (a notification posted by an earlier version): the
        // app's own ringing screen.
        openAndFinish()
    }

    private fun answer(id: String) {
        // Answering stops the ringing, which closes ringing screens; this
        // one must stay to hand over (or to wait for an unlock).
        answering = true
        if (!StarSphereIncomingCalls.answer(this, id)) {
            finish()
            return
        }
        val keyguard = getSystemService(Context.KEYGUARD_SERVICE) as KeyguardManager
        if (CallScreenOverLock.armed || Build.VERSION.SDK_INT < 26 || !keyguard.isKeyguardLocked) {
            // Shown over the lock screen, or unlocked: open the call.
            openAndFinish()
        } else {
            keyguard.requestDismissKeyguard(
                this,
                object : KeyguardManager.KeyguardDismissCallback() {
                    override fun onDismissSucceeded() = openAndFinish()
                    override fun onDismissCancelled() = openAndFinish()
                    override fun onDismissError() = openAndFinish()
                },
            )
        }
    }

    private fun openAndFinish() {
        StarSphereIncomingCalls.openHost(this)
        finish()
    }
}
