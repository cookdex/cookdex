package com.sylph.cookdex

import org.junit.Assert.*
import org.junit.Test

class KitchenTimerStateTest {
    private class Harness : KitchenTimerEffects {
        var now = 1000L
        var saved = emptyList<KitchenTimerRecord>()
        val alarms = mutableMapOf<String, Long>()
        var changes = 0
        val engine = KitchenTimerState({ now }, this)
        override fun save(timers: List<KitchenTimerRecord>) { saved = timers }
        override fun schedule(id: String, elapsedDeadline: Long) { alarms[id] = elapsedDeadline }
        override fun cancel(id: String) { alarms.remove(id) }
        override fun changed(timers: List<KitchenTimerRecord>) { changes++ }
        fun start(id: String = "one", duration: Long = 60_000) = engine.start(
            KitchenTimerRecord(id, "Simmer", "recipe", "Original title",
                duration, duration, stepIndex = 0, timeIndex = 1,
                sourceText = "1 to 2 minutes", rangeMaximumMs = 120_000))
    }

    @Test fun pauseCancelsAlarmAndNeverRings() {
        val h = Harness()
        assertTrue(h.start())
        assertEquals(61_000L, h.alarms["one"])
        h.now += 10_000
        h.engine.pause("one")
        assertTrue(h.alarms.isEmpty())
        h.now += 100_000
        h.engine.expire()
        assertEquals("paused", h.saved.single().state)
        assertEquals(50_000L, h.saved.single().pausedMs)
        assertEquals(0L, h.saved.single().ringUntilMs)
        h.engine.resume("one")
        assertEquals(h.now + 50_000, h.alarms["one"])
    }

    @Test fun addRunningPausedAndDoneKeepsRangeSource() {
        val h = Harness(); h.start()
        h.engine.add("one", 60_000)
        assertEquals(121_000L, h.alarms["one"])
        assertEquals("Original title · Step 1 · 1 to 2 minutes", h.saved.single().notificationText())
        h.engine.pause("one")
        h.engine.add("one", 60_000)
        assertEquals(180_000L, h.saved.single().pausedMs)
        assertEquals("1 to 2 minutes", h.saved.single().sourceText)
        h.engine.resume("one")
        assertEquals("Original title · Step 1 · 1 to 2 minutes", h.saved.single().notificationText())
        h.now += 180_000
        h.engine.expire()
        assertEquals("done", h.saved.single().state)
        assertTrue(h.alarms.isEmpty())
        assertEquals(h.now + 120_000, h.saved.single().ringUntilMs)
        assertEquals("Original title · Step 1 · 1 to 2 minutes", h.saved.single().notificationText())
        h.engine.add("one", 60_000)
        assertEquals("running", h.saved.single().state)
        assertEquals(60_000L, h.saved.single().sourceDurationMs)
        assertEquals(120_000L, h.saved.single().rangeMaximumMs)
        assertEquals("1 to 2 minutes", h.saved.single().sourceText)
        assertEquals("Original title · Step 1 · 1 to 2 minutes", h.saved.single().notificationText())
        assertEquals(0L, h.saved.single().ringUntilMs)
    }

    @Test fun runningStepNotificationIncludesExactSourceTimeAndKeepsProvidedLabel() {
        val timer = KitchenTimerRecord("rice", "Step 2", "recipe", "Lemon chickpea and rice bowls",
            1_200_000, 1_200_000, stepIndex = 1, timeIndex = 0, sourceText = "20 minutes")
        assertEquals("Step 2", timer.notificationTitle())
        assertEquals("Lemon chickpea and rice bowls · Step 2 · 20 minutes", timer.notificationText())
        val named = timer.copy(label = "Simmer")
        assertEquals("Simmer", named.notificationTitle())
        assertEquals(timer.notificationText(), named.notificationText())
    }

    @Test fun runningStepNotificationPreservesRangeWordsAndOmitsEmptyParts() {
        val timer = KitchenTimerRecord("rice", "Simmer", "recipe", "Rice",
            1_500_000, 1_500_000, stepIndex = 1, timeIndex = 0,
            sourceText = "25–30 minutes", rangeMaximumMs = 1_800_000)
        assertEquals("Rice · Step 2 · 25–30 minutes", timer.notificationText())
        assertEquals("Step 2 · 25–30 minutes", timer.copy(recipeName = "").notificationText())
        assertEquals("Rice · Step 2", timer.copy(sourceText = null).notificationText())
        assertEquals("Rice · Step 2", timer.copy(sourceText = "").notificationText())
    }

    @Test fun customNotificationKeepsExistingRecipeContextWithoutSourceTime() {
        val timer = KitchenTimerRecord("tea", "Tea", "", "", 300_000, 300_000)
        assertEquals("Tea", timer.notificationTitle())
        assertEquals("", timer.notificationText())
        val contextual = timer.copy(recipeId = "recipe", recipeName = "Rice", sourceText = "5 minutes")
        assertEquals("Rice", contextual.notificationText())
        assertEquals("Tea is done", contextual.copy(state = "done").notificationTitle())
        assertEquals("Rice · 5 minutes", contextual.copy(state = "done").notificationText())
    }

    @Test fun pausedAndDoneNotificationsKeepExistingWording() {
        val timer = KitchenTimerRecord("rice", "Step 2", "recipe", "Lemon chickpea and rice bowls",
            1_200_000, 1_200_000, state = "paused", pausedMs = 250_000,
            stepIndex = 1, timeIndex = 0, sourceText = "20 minutes")
        assertEquals("Step 2 · Paused", timer.notificationTitle())
        assertEquals("4:10 left", timer.notificationText())
        val done = timer.copy(state = "done", pausedMs = 0)
        assertEquals("Step 2 is done", done.notificationTitle())
        assertEquals("Lemon chickpea and rice bowls · Step 2 · 20 minutes", done.notificationText())
    }

    @Test fun twoMinuteCutoffKeepsDoneRecord() {
        val h = Harness(); h.start()
        h.now += 60_000; h.engine.expire()
        h.now += 119_999; h.engine.expire()
        assertTrue(h.saved.single().ringUntilMs > h.now)
        h.now++; h.engine.expire()
        assertEquals("done", h.saved.single().state)
        assertEquals(0L, h.saved.single().ringUntilMs)
    }

    @Test fun capCancelUndoAndSameBootRecreation() {
        val h = Harness()
        repeat(10) { assertTrue(h.start("$it")) }
        assertFalse(h.start("eleven"))
        val removed = h.saved.first()
        h.engine.cancel(removed.id)
        assertEquals(9, h.saved.size)
        assertTrue(h.engine.undo(removed))
        assertFalse(h.engine.undo(removed))
        val restored = KitchenTimerState({ h.now }, h, h.saved)
        restored.rearm()
        assertEquals(10, h.alarms.size)
        assertEquals("Original title", restored.timers.first().recipeName)
    }

    @Test fun deniedAlarmsHaveNoBackgroundScheduleAndForegroundCanRing() {
        val h = Harness(); h.engine.alarmsAllowed = false; h.start()
        assertTrue(h.alarms.isEmpty())
        h.now += 60_000; h.engine.expire()
        assertEquals(0L, h.saved.single().ringUntilMs)
        h.engine.foreground = true
        h.engine.add("one", 60_000)
        h.now += 60_000; h.engine.expire()
        assertTrue(h.saved.single().ringUntilMs > h.now)
        h.engine.foreground = false; h.engine.expire()
        assertEquals(0L, h.saved.single().ringUntilMs)
    }

    @Test fun notificationDenialOnlyRingsInForeground() {
        val h = Harness(); h.engine.notificationsAllowed = false; h.start()
        h.now += 60_000; h.engine.expire()
        assertEquals(0L, h.saved.single().ringUntilMs)
        h.engine.foreground = true; h.engine.add("one", 60_000)
        h.now += 60_000; h.engine.expire()
        assertTrue(h.saved.single().ringUntilMs > h.now)
    }

    @Test fun staleAlarmCannotFinishExtendedTimerAndCanceledTimerStaysGone() {
        val h = Harness(); h.start()
        h.engine.add("one", 60_000)
        h.now = 61_000; h.engine.expire()
        assertEquals("running", h.saved.single().state)
        h.engine.cancel("one")
        h.now += 200_000; h.engine.expire()
        assertTrue(h.saved.isEmpty())
    }

    @Test fun retainedDoneNeverChimesAfterCutoffOrPermissionDenial() {
        val h = Harness(); h.engine.notificationsAllowed = false; h.start()
        h.now += 60_000; h.engine.expire()
        assertFalse(h.saved.single().shouldRing(h.now))
        h.engine.notificationsAllowed = true
        assertFalse(h.saved.single().shouldRing(h.now))
        h.engine.add("one", 60_000)
        h.now += 60_000; h.engine.expire()
        assertTrue(h.saved.single().shouldRing(h.now))
        h.now += 120_000
        assertFalse(h.saved.single().shouldRing(h.now))
        h.engine.expire()
        assertFalse(h.saved.single().shouldRing(h.now))
    }
}
