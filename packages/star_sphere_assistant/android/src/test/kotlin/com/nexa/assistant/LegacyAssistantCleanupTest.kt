package com.nexa.assistant

import java.io.File
import java.nio.file.Files
import kotlin.test.AfterTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

/** The one-time removal of what the removed wake / assistant feature stored. */
class LegacyAssistantCleanupTest {
    private val root: File = Files.createTempDirectory("legacy-cleanup").toFile()
    private val noBackup = File(root, "no_backup").apply { mkdirs() }
    private val external = File(root, "external").apply { mkdirs() }

    private class FakeDevice(
        override val noBackupDir: File?,
        override val externalFilesDir: File?,
    ) : LegacyAssistantCleanup.Device {
        override var done = false
        val prefs = mutableSetOf("nexa_assistant", "nexa_voice_setup", "FlutterSharedPreferences")
        val keys = mutableSetOf("nexa_assistant_voice_profile", "other_key")
        val channels = mutableSetOf("nexa_assistant_listening", "nexa_assistant_activation", "nexa_call")
        var failKeys = false

        override fun deletePreferences(name: String) { prefs.remove(name) }
        override fun deleteKey(alias: String) {
            if (failKeys) throw IllegalStateException("keystore")
            keys.remove(alias)
        }
        override fun deleteNotificationChannel(id: String) { channels.remove(id) }
    }

    private fun file(dir: File, path: String) = File(dir, path).apply {
        parentFile?.mkdirs()
        writeText("x")
    }

    @AfterTest
    fun tearDown() {
        root.deleteRecursively()
    }

    @Test
    fun `removes the voice profile, clips, benchmark files, prefs, key and channels`() {
        val profile = file(noBackup, "nexa_assistant/voice_profile.bin")
        val profileTmp = file(noBackup, "nexa_assistant/voice_profile.bin.tmp")
        val clip = file(external, "voice_setup/clips/wake/a1.wav")
        val manifest = file(external, "voice_setup/manifest.json")
        val bench = file(external, "wake_bench/amir_1.wav")
        val dryRun = file(external, "wake_dry_run")
        val model = file(external, "models/melspectrogram.onnx")
        val device = FakeDevice(noBackup, external)

        LegacyAssistantCleanup.runOnce(device)

        for (f in listOf(profile, profileTmp, clip, manifest, bench, dryRun, model)) {
            assertFalse(f.exists(), f.path)
        }
        assertFalse(File(noBackup, "nexa_assistant").exists())
        assertFalse(File(external, "voice_setup").exists())
        assertFalse(File(external, "wake_bench").exists())
        assertEquals(setOf("FlutterSharedPreferences"), device.prefs)
        assertEquals(setOf("other_key"), device.keys)
        assertEquals(setOf("nexa_call"), device.channels)
        assertTrue(device.done)
    }

    @Test
    fun `nothing else is touched`() {
        val other = file(noBackup, "com.google.android.gms.appid-no-backup")
        val media = file(external, "Pictures/photo.jpg")
        val lookalike = file(external, "voice_setup_notes.txt")
        val device = FakeDevice(noBackup, external)

        LegacyAssistantCleanup.runOnce(device)

        assertTrue(other.exists())
        assertTrue(media.exists())
        assertTrue(lookalike.exists())
        assertTrue(noBackup.exists())
        assertTrue(external.exists())
    }

    @Test
    fun `runs once`() {
        val device = FakeDevice(noBackup, external)
        LegacyAssistantCleanup.runOnce(device)
        assertTrue(device.done)

        // Data written later under the same names is not ours to delete again.
        val later = file(external, "voice_setup/manifest.json")
        device.prefs += "nexa_assistant"
        LegacyAssistantCleanup.runOnce(device)
        assertTrue(later.exists())
        assertTrue("nexa_assistant" in device.prefs)
    }

    @Test
    fun `a clean install only sets the marker`() {
        val device = FakeDevice(noBackup, null)
        device.prefs.clear(); device.keys.clear(); device.channels.clear()
        LegacyAssistantCleanup.runOnce(device)
        assertTrue(device.done)
    }

    @Test
    fun `a failed step does not stop the others and the cleanup runs again`() {
        val profile = file(noBackup, "nexa_assistant/voice_profile.bin")
        val clip = file(external, "voice_setup/clips/identity/b2.wav")
        val device = FakeDevice(noBackup, external).apply { failKeys = true }

        LegacyAssistantCleanup.runOnce(device)

        assertFalse(profile.exists())
        assertFalse(clip.exists())
        assertEquals(setOf("FlutterSharedPreferences"), device.prefs)
        assertEquals(setOf("nexa_call"), device.channels)
        assertFalse(device.done, "not marked done: the key is still there")

        device.failKeys = false
        LegacyAssistantCleanup.runOnce(device)
        assertEquals(setOf("other_key"), device.keys)
        assertTrue(device.done)
    }
}
