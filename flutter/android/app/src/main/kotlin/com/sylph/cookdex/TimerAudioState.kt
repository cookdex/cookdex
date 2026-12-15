package com.sylph.cookdex

import kotlin.math.pow

/** The slider advances by equal decibels; its quiet end is never zero. */
internal fun timerAudioGain(position: Double): Float =
    10.0.pow((-26.0 + 26.0 * (if (position.isFinite()) position else 1.0).coerceIn(0.0, 1.0)) / 20.0).toFloat()

internal interface TimerAudioHandle {
    fun start(loop: Boolean, gain: Float)
    fun volume(gain: Float)
    fun close()
}

/** One owner for ringing and previews. Release the old handle before opening another. */
internal class SingleTimerAudio(private val open: (String?, () -> Unit) -> TimerAudioHandle) {
    private var handle: TimerAudioHandle? = null
    private var generation = 0L
    private var mode = "none"
    private var requested: String? = null
    private var playing: String? = null
    private var gain = 1f

    fun ring(sound: String?, position: Double) {
        gain = timerAudioGain(position)
        if (mode == "ring" && requested == sound && handle != null) {
            try { handle?.volume(gain) } catch (_: Exception) { failed(generation) }
            return
        }
        replace("ring", sound)
    }

    fun preview(sound: String?, position: Double) {
        gain = timerAudioGain(position)
        if (mode == "ring") {
            // A volume preview must never play over a ringing timer.
            try { handle?.volume(gain) } catch (_: Exception) { failed(generation) }
            return
        }
        replace("preview", sound)
    }

    fun stopPreview() { if (mode == "preview") stop() }
    fun stopRing() { if (mode == "ring") stop() }

    private fun release() {
        generation++
        val old = handle
        handle = null
        try { old?.close() } catch (_: Exception) { }
    }

    private fun stop() { release(); mode = "none" }

    private fun replace(nextMode: String, sound: String?) {
        release()
        mode = nextMode
        requested = sound
        attempt(sound)
    }

    private fun attempt(sound: String?) {
        playing = sound
        val token = generation
        try {
            handle = open(sound) { failed(token) }
            handle!!.start(mode == "ring", gain)
        } catch (_: Exception) {
            failed(token)
        }
    }

    private fun failed(token: Long) {
        if (token != generation || mode == "none") return
        val canFallback = playing != null
        release()
        if (canFallback) attempt(null) else mode = "none"
    }
}
