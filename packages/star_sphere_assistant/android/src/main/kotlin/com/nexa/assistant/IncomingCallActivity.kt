package com.nexa.assistant

import android.app.Activity
import android.app.KeyguardManager
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.os.Bundle
import android.util.TypedValue
import android.view.Gravity
import android.view.WindowManager
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView

/**
 * The full-screen ringing screen (also over the lock screen): caller,
 * "Incoming call", Decline and Answer. Opened by the call notification's
 * full-screen intent (screen off or locked) or a tap on the notification.
 * The notification's Answer comes here too (ACTION_ANSWER) so the app can
 * be brought up from an activity, which Android 12+ requires.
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
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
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
        val invite = id?.let(StarSphereIncomingCalls::invite)
        if (id == null || invite == null) {
            finish() // the call is no longer ringing
            return
        }
        callId = id
        if (intent.action == ACTION_ANSWER) {
            answer(id)
            return
        }
        show(invite.callerName ?: getString(R.string.nexa_incoming_default_caller))
    }

    private fun answer(id: String) {
        // Answering stops the ringing, which closes ringing screens; this
        // one must stay to wait for the unlock (closing it would cancel the
        // unlock request, and the app would never open).
        answering = true
        if (!StarSphereIncomingCalls.answer(this, id)) {
            finish()
            return
        }
        val keyguard = getSystemService(Context.KEYGUARD_SERVICE) as KeyguardManager
        if (CallScreenOverLock.armed) {
            // Shown over the lock screen: the call opens without an unlock.
            openAndFinish()
        } else if (Build.VERSION.SDK_INT >= 26 && keyguard.isKeyguardLocked) {
            // The app is not shown over the lock screen: ask to unlock, then
            // open it (it also opens after a later unlock if this is cancelled).
            keyguard.requestDismissKeyguard(
                this,
                object : KeyguardManager.KeyguardDismissCallback() {
                    override fun onDismissSucceeded() = openAndFinish()
                    override fun onDismissCancelled() = openAndFinish()
                    override fun onDismissError() = openAndFinish()
                },
            )
        } else {
            openAndFinish()
        }
    }

    private fun openAndFinish() {
        StarSphereIncomingCalls.openHost(this)
        finish()
    }

    private fun dp(v: Int) = TypedValue.applyDimension(
        TypedValue.COMPLEX_UNIT_DIP, v.toFloat(), resources.displayMetrics,
    ).toInt()

    private fun show(name: String) {
        val title = TextView(this).apply {
            text = name
            setTextColor(Color.WHITE)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 30f)
            gravity = Gravity.CENTER
        }
        val subtitle = TextView(this).apply {
            text = getString(R.string.nexa_incoming_title)
            setTextColor(Color.argb(200, 255, 255, 255))
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 17f)
            gravity = Gravity.CENTER
            setPadding(0, dp(8), 0, 0)
        }
        fun round(label: String, color: Int, onTap: () -> Unit) = Button(this).apply {
            text = label
            setTextColor(Color.WHITE)
            isAllCaps = false
            background = GradientDrawable().apply {
                shape = GradientDrawable.RECTANGLE
                cornerRadius = dp(36).toFloat()
                setColor(color)
            }
            minimumHeight = dp(64)
            setOnClickListener { onTap() }
        }
        val decline = round(getString(R.string.nexa_incoming_decline), Color.rgb(0xD9, 0x30, 0x25)) {
            callId?.let { StarSphereIncomingCalls.decline(this, it) }
            finish()
        }
        val answer = round(getString(R.string.nexa_incoming_answer), Color.rgb(0x1E, 0x8E, 0x3E)) {
            callId?.let(::answer)
        }
        val buttons = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            val lp = { LinearLayout.LayoutParams(0, dp(64), 1f).apply { setMargins(dp(12), 0, dp(12), 0) } }
            addView(decline, lp())
            addView(answer, lp())
        }
        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(Color.rgb(0x12, 0x16, 0x1C))
            setPadding(dp(24), dp(96), dp(24), dp(64))
            val top = LinearLayout(this@IncomingCallActivity).apply {
                orientation = LinearLayout.VERTICAL
                addView(title)
                addView(subtitle)
            }
            addView(top, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f))
            addView(buttons, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT))
        }
        setContentView(root)
    }
}
