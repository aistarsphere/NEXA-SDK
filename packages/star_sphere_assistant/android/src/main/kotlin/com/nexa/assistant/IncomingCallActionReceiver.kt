package com.nexa.assistant

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/** The call notification's Decline. */
class IncomingCallActionReceiver : BroadcastReceiver() {
    companion object {
        internal const val ACTION_DECLINE = "com.nexa.assistant.incoming.DECLINE"
    }

    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != ACTION_DECLINE) return
        val id = intent.getStringExtra(StarSphereIncomingCalls.EXTRA_CALL_ID) ?: return
        StarSphereIncomingCalls.decline(context.applicationContext, id)
    }
}
