package com.sylph.cookdex

import org.junit.Assert.*
import org.junit.Test
import kotlin.math.log10

class TimerAudioStateTest {
    private class Fixture {
        val opened = mutableListOf<Handle>()
        var failCustomOpen = false
        var failCustomStart = false
        var peakOwned = 0
        val audio = SingleTimerAudio { sound, error ->
            if (sound != null && failCustomOpen) throw IllegalStateException("Unavailable fixture sound")
            Handle(sound, error).also { handle ->
                opened.add(handle)
                peakOwned = maxOf(peakOwned, opened.count { !it.closed })
            }
        }
        inner class Handle(val sound: String?, val error: () -> Unit) : TimerAudioHandle {
            var closed = false
            var looping = false
            var level = 0f
            var starts = 0
            override fun start(loop: Boolean, gain: Float) {
                if (sound != null && failCustomStart) throw IllegalStateException("Fixture start failure")
                starts++; looping = loop; level = gain
            }
            override fun volume(gain: Float) { level = gain }
            override fun close() { closed = true }
        }
    }

    @Test fun repeatedRingUpdatesKeepOneImmediatelyStartedLoop() {
        val f = Fixture()
        repeat(5) { f.audio.ring(null, 1.0) }
        assertEquals(1, f.opened.size)
        assertEquals(1, f.opened.single().starts)
        assertTrue(f.opened.single().looping)
        assertEquals(1f, f.opened.single().level, 0f)
        f.audio.stopRing()
        assertTrue(f.opened.single().closed)
    }

    @Test fun ringReplacesPreviewBeforeOpeningAndIgnoresItsLateError() {
        val f = Fixture()
        f.audio.preview("custom", .5)
        val preview = f.opened.single()
        assertFalse(preview.looping)
        f.audio.ring("custom", 1.0)
        preview.error()
        f.audio.stopPreview()
        assertEquals(2, f.opened.size)
        assertTrue(preview.closed)
        assertFalse(f.opened.last().closed)
        assertEquals(1, f.peakOwned)
    }

    @Test fun sliderReleaseDuringRingChangesItsLevelWithoutAnotherPlayer() {
        val f = Fixture()
        f.audio.ring("custom", 1.0)
        f.audio.preview("custom", 0.0)
        f.audio.stopPreview()
        assertEquals(1, f.opened.size)
        assertFalse(f.opened.single().closed)
        assertEquals(timerAudioGain(0.0), f.opened.single().level, 0f)
    }

    @Test fun unreadableCustomSoundFallsBackAndRepeatedUpdatesDoNotRestartIt() {
        val f = Fixture(); f.failCustomOpen = true
        f.audio.ring("missing", .5)
        f.audio.ring("missing", .5)
        assertEquals(1, f.opened.size)
        assertNull(f.opened.single().sound)
        assertEquals(1, f.opened.single().starts)
    }

    @Test fun customStartFailureReleasesBeforeFallback() {
        val f = Fixture(); f.failCustomStart = true
        f.audio.ring("custom", .5)
        assertEquals(2, f.opened.size)
        assertTrue(f.opened.first().closed)
        assertNull(f.opened.last().sound)
        assertEquals(1, f.peakOwned)
    }

    @Test fun asynchronousFailureFallsBackOnceAndLateErrorsCannotRestartStoppedAudio() {
        val f = Fixture()
        f.audio.ring("custom", 1.0)
        val custom = f.opened.single()
        custom.error()
        assertEquals(2, f.opened.size)
        assertTrue(custom.closed)
        val fallback = f.opened.last()
        fallback.error()
        custom.error()
        fallback.error()
        assertEquals(2, f.opened.size)
        assertTrue(fallback.closed)
        assertEquals(1, f.peakOwned)
    }

    @Test fun gainStepsHaveEqualDecibelsAndQuietNeverMutes() {
        val gains = (0..10).map { timerAudioGain(it / 10.0).toDouble() }
        assertTrue(gains.first() > 0)
        assertEquals(1.0, gains.last(), 0.000001)
        gains.zipWithNext().forEach { (a, b) -> assertEquals(2.6, 20 * log10(b / a), 0.00001) }
        assertEquals(1f, timerAudioGain(Double.NaN), 0f)
    }
}
