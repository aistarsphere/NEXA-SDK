package com.nexa.assistant

import android.app.NotificationManager
import android.content.Context
import android.os.Build
import android.util.Log
import java.io.File
import java.security.KeyStore
import kotlin.concurrent.thread

/**
 * One-time removal of what the former wake phrase, owner-voice and
 * default-assistant features (removed 2026-12-01) left on a device that is
 * updated in place: the encrypted owner voice profile and its Keystore key,
 * voice-setup and benchmark recordings, the feature's preferences and its
 * notification channels. No screen is left that could delete them, so they
 * are deleted here once.
 *
 * The names are the former feature's storage locations and must not change;
 * nothing else is touched.
 */
internal object LegacyAssistantCleanup {
    private const val TAG = "NexaAssistant"

    /** Preferences of this cleanup only (never one of the files it deletes). */
    private const val STATE_PREFS = "nexa_assistant_migrations"
    private const val DONE = "legacy_assistant_cleanup_v1"

    /** In the app's no-backup files directory: `voice_profile.bin`. */
    internal const val PROFILE_DIR = "nexa_assistant"

    /**
     * In the app's external files directory: consented voice-setup clips,
     * wake benchmark clips, the dry-run switch and developer-pushed models.
     */
    internal val EXTERNAL_ENTRIES = listOf("voice_setup", "wake_bench", "wake_dry_run", "models")

    /** Assistant / wake choices and evidence; voice-setup consent and calibration. */
    internal val PREFERENCES = listOf("nexa_assistant", "nexa_voice_setup")

    internal const val KEY_ALIAS = "nexa_assistant_voice_profile"

    /** Wake listening (also the re-enable notice) and "tap to talk". */
    internal val CHANNELS = listOf("nexa_assistant_listening", "nexa_assistant_activation")

    /** What the cleanup needs from the device (faked in unit tests). */
    internal interface Device {
        val noBackupDir: File?
        val externalFilesDir: File?
        var done: Boolean
        fun deletePreferences(name: String)
        fun deleteKey(alias: String)
        fun deleteNotificationChannel(id: String)
    }

    /**
     * Deletes the legacy data unless it was already done. Every step runs
     * even when another one fails; [Device.done] is set only when all of
     * them succeeded, so a failed step is tried again at the next start.
     */
    internal fun runOnce(device: Device) {
        if (device.done) return
        var failed = 0
        fun step(block: () -> Unit) {
            try {
                block()
            } catch (e: Exception) {
                failed++
            }
        }
        step { device.noBackupDir?.let { remove(File(it, PROFILE_DIR)) } }
        for (name in EXTERNAL_ENTRIES) {
            step { device.externalFilesDir?.let { remove(File(it, name)) } }
        }
        for (name in PREFERENCES) step { device.deletePreferences(name) }
        step { device.deleteKey(KEY_ALIAS) }
        for (id in CHANNELS) step { device.deleteNotificationChannel(id) }
        if (failed == 0) device.done = true
    }

    private fun remove(f: File) {
        if (f.exists() && !f.deleteRecursively()) throw IllegalStateException("not deleted")
    }

    @Volatile
    private var started = false

    /** Called when the plugin attaches; the work runs off the main thread. */
    fun start(context: Context) {
        if (started) return
        started = true
        val app = context.applicationContext
        thread(name = "nexa-legacy-cleanup") {
            try {
                val device = AndroidDevice(app)
                if (device.done) return@thread
                runOnce(device)
                // Outcome only: no paths, no user data.
                Log.i(TAG, "legacy assistant cleanup: ${if (device.done) "done" else "incomplete"}")
            } catch (e: Exception) {
                Log.w(TAG, "legacy assistant cleanup failed: ${e.javaClass.simpleName}")
            }
        }
    }

    private class AndroidDevice(private val context: Context) : Device {
        private val state = context.getSharedPreferences(STATE_PREFS, Context.MODE_PRIVATE)

        override val noBackupDir: File? get() = context.noBackupFilesDir
        override val externalFilesDir: File? get() = context.getExternalFilesDir(null)

        override var done: Boolean
            get() = state.getBoolean(DONE, false)
            set(v) {
                state.edit().putBoolean(DONE, v).apply()
            }

        override fun deletePreferences(name: String) {
            if (!context.deleteSharedPreferences(name)) throw IllegalStateException("not deleted")
        }

        override fun deleteKey(alias: String) {
            val ks = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
            if (ks.containsAlias(alias)) ks.deleteEntry(alias)
        }

        override fun deleteNotificationChannel(id: String) {
            if (Build.VERSION.SDK_INT < 26) return
            val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            if (nm.getNotificationChannel(id) != null) nm.deleteNotificationChannel(id)
        }
    }
}
