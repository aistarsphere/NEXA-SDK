package com.nexa.assistant

import android.content.Context
import android.os.Build

internal object Notifications {
    /**
     * Small icon for every notification of the plugin. A host app that ships
     * `drawable/nexa_notification_icon` (white silhouette on transparent, 24 dp)
     * gets its own symbol; otherwise the plugin's microphone glyph is used.
     * Looked up by name, so the host keeps it with `res/raw/keep.xml`.
     */
    fun smallIcon(context: Context): Int {
        val id = context.resources.getIdentifier("nexa_notification_icon", "drawable", context.packageName)
        return if (id != 0) id else R.drawable.nexa_assistant_mic
    }

    @Suppress("DEPRECATION")
    fun builder(context: Context, channel: String): android.app.Notification.Builder =
        if (Build.VERSION.SDK_INT >= 26) android.app.Notification.Builder(context, channel)
        else android.app.Notification.Builder(context)
}
