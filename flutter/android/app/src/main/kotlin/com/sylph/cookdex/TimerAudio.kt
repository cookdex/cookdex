package com.sylph.cookdex

import android.content.Context
import android.media.MediaPlayer
import android.media.RingtoneManager
import android.net.Uri
import android.os.Handler
import android.os.Looper

/** Device-only preferences: deliberately outside the existing backup allowlists. */
internal class TimerAudioPreferences(private val context: Context) {
    private val prefs = context.getSharedPreferences("cookdex_timer_audio", Context.MODE_PRIVATE)
    val sound: String? get() = prefs.getString("sound", null)
    val volume: Double get() = prefs.getFloat("volume", 1f).toDouble()
        .let { if (it.isFinite()) it.coerceIn(0.0, 1.0) else 1.0 }

    fun migrate(oldSound: Uri?) {
        if (prefs.getBoolean("migrated", false)) return
        val custom = oldSound?.takeUnless { it == TimerRuntime.originalSound(context) }
        val edit = prefs.edit().putBoolean("migrated", true)
        if (custom != null) edit.putString("sound", custom.toString()).putString("name", title(custom))
        check(edit.commit())
    }

    private fun title(uri: Uri): String = try {
        val ringtone = RingtoneManager.getRingtone(context, uri)
        try { ringtone?.getTitle(context)?.takeIf { it.isNotBlank() } ?: "Phone sound" }
        finally { ringtone?.stop() }
    } catch (_: Exception) { "Phone sound" }

    fun select(uri: Uri?, persistPermission: Boolean = false) {
        val oldGrant = prefs.getString("grant", null)
        var acquired: String? = null
        if (uri != null && persistPermission && context.contentResolver.persistedUriPermissions.none {
            it.uri == uri && it.isReadPermission
        }) {
            try {
                context.contentResolver.takePersistableUriPermission(uri, android.content.Intent.FLAG_GRANT_READ_URI_PERMISSION)
                acquired = uri.toString()
            } catch (_: SecurityException) { /* Playback can fall back if access later expires. */ }
        }
        val ownedGrant = acquired ?: oldGrant?.takeIf { it == uri?.toString() }
        val edit = prefs.edit()
        if (uri == null) edit.remove("sound").remove("name")
        else edit.putString("sound", uri.toString()).putString("name", title(uri))
        if (ownedGrant == null) edit.remove("grant") else edit.putString("grant", ownedGrant)
        try { check(edit.commit()) }
        catch (error: Exception) { acquired?.let(::releaseGrant); throw error }
        oldGrant?.takeIf { it != ownedGrant }?.let(::releaseGrant)
    }

    private fun releaseGrant(value: String) {
        try { context.contentResolver.releasePersistableUriPermission(Uri.parse(value), android.content.Intent.FLAG_GRANT_READ_URI_PERMISSION) }
        catch (_: SecurityException) { /* A provider may have already revoked it. */ }
    }

    fun setVolume(value: Double) {
        require(value.isFinite())
        check(prefs.edit().putFloat("volume", value.coerceIn(0.0, 1.0).toFloat()).commit())
    }

    fun snapshot(): Map<String, Any> = mapOf(
        "soundName" to if (sound == null) "cookdex chime" else prefs.getString("name", "Phone sound")!!,
        "custom" to (sound != null), "volume" to volume,
    )
}

/** Shared by the bounded ringing service and the foreground settings preview. */
internal class TimerAudioOutput private constructor(context: Context) {
    private val context = context.applicationContext
    private val handler = Handler(Looper.getMainLooper())
    private val audio = SingleTimerAudio { sound, failed ->
        val player = MediaPlayer()
        try {
            player.setAudioAttributes(TimerRuntime.alarmAttributes())
            player.setDataSource(this.context, sound?.let(Uri::parse) ?: TimerRuntime.originalSound(this.context))
            player.setOnErrorListener { _, _, _ -> failed(); true }
            player.prepare()
            object : TimerAudioHandle {
                override fun start(loop: Boolean, gain: Float) {
                    player.isLooping = loop
                    player.setVolume(gain, gain)
                    player.start()
                }
                override fun volume(gain: Float) { player.setVolume(gain, gain) }
                override fun close() { player.release() }
            }
        } catch (error: Exception) { player.release(); throw error }
    }
    private val endPreview = Runnable { audio.stopPreview() }

    fun ring(preferences: TimerAudioPreferences) {
        handler.removeCallbacks(endPreview)
        audio.ring(preferences.sound, preferences.volume)
    }

    fun preview(preferences: TimerAudioPreferences) {
        handler.removeCallbacks(endPreview)
        audio.preview(preferences.sound, preferences.volume)
        handler.postDelayed(endPreview, 2700)
    }

    fun stopPreview() { handler.removeCallbacks(endPreview); audio.stopPreview() }
    fun stopRing() { audio.stopRing() }

    companion object {
        private var instance: TimerAudioOutput? = null
        fun get(context: Context): TimerAudioOutput = instance
            ?: TimerAudioOutput(context).also { instance = it }
    }
}
