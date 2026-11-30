package com.nexa.nexa_example

import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.os.Build
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * AMEER push notifications on Android (channel `ameer/notifications`):
 *
 * - `ensureChannels`: the two channels AMEER Backend may target
 *   (`android.notification.channel_id`): `ameer_updates` (default
 *   importance, also the FCM default in the manifest) and `ameer_important`
 *   (high importance, heads-up). Names follow the app language.
 * - `clearPushNotifications`: at sign-out, removes the app's push
 *   notifications from the tray. The SDK's call / wake-listener
 *   notifications are left alone.
 */
object AmeerPushChannels {
    const val UPDATES = "ameer_updates"
    const val IMPORTANT = "ameer_important"

    fun handle(context: Context, call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "ensureChannels" -> {
                ensureChannels(context, call)
                result.success(null)
            }
            "clearPushNotifications" -> {
                clearPushNotifications(context)
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun ensureChannels(context: Context, call: MethodCall) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val nm = context.getSystemService(NotificationManager::class.java) ?: return
        fun arg(key: String, fallback: String) = call.argument<String>(key) ?: fallback
        nm.createNotificationChannel(
            NotificationChannel(
                UPDATES,
                arg("updates", "Updates"),
                NotificationManager.IMPORTANCE_DEFAULT,
            ).apply { description = arg("updatesDescription", "") },
        )
        nm.createNotificationChannel(
            NotificationChannel(
                IMPORTANT,
                arg("important", "Important alerts"),
                NotificationManager.IMPORTANCE_HIGH,
            ).apply { description = arg("importantDescription", "") },
        )
    }

    private fun clearPushNotifications(context: Context) {
        val nm = context.getSystemService(NotificationManager::class.java) ?: return
        for (sbn in nm.activeNotifications) {
            val channel =
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) sbn.notification.channelId else null
            // FCM tags the notifications it shows "FCM-Notification:<id>".
            val isPush = sbn.tag?.startsWith("FCM-Notification") == true ||
                channel == UPDATES || channel == IMPORTANT
            if (isPush) nm.cancel(sbn.tag, sbn.id)
        }
    }
}
