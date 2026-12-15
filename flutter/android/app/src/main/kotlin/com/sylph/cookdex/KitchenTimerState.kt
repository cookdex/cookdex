package com.sylph.cookdex

/** Monotonic device-only state. No Android, recipe database, or backup dependency. */
internal data class KitchenTimerRecord(
    val id: String, val label: String, val recipeId: String, val recipeName: String,
    val lengthMs: Long, val sourceDurationMs: Long,
    val state: String = "running", val dueMs: Long = 0,
    val pausedMs: Long = 0, val doneMs: Long = 0, val ringUntilMs: Long = 0,
    val stepIndex: Int? = null, val timeIndex: Int? = null,
    val sourceText: String? = null, val rangeMaximumMs: Long? = null,
) {
    fun shouldRing(now: Long) = state == "done" && ringUntilMs > now
    fun remaining(now: Long) = when (state) {
        "running" -> (dueMs - now).coerceAtLeast(0)
        "paused" -> pausedMs
        else -> 0
    }
    fun notificationTitle() = label + when (state) {
        "done" -> " is done"
        "paused" -> " · Paused"
        else -> ""
    }
    fun notificationText(): String {
        if (state == "paused") return countdown(pausedMs) + " left"
        val parts = mutableListOf(recipeName)
        stepIndex?.let { parts.add("Step " + (it + 1)) }
        if (state == "done" || stepIndex != null) sourceText?.let { parts.add(it) }
        return parts.filter { it.isNotEmpty() }.joinToString(" · ")
    }
    private fun countdown(ms: Long): String {
        val seconds = (ms.coerceAtLeast(0) + 999) / 1000; val hours = seconds / 3600; val minutes = (seconds / 60) % 60
        val tail = (seconds % 60).toString().padStart(2, '0')
        return if (hours > 0) hours.toString() + ":" + minutes.toString().padStart(2, '0') + ":" + tail else minutes.toString() + ":" + tail
    }
}

internal interface KitchenTimerEffects {
    fun save(timers: List<KitchenTimerRecord>)
    fun schedule(id: String, elapsedDeadline: Long)
    fun cancel(id: String)
    fun changed(timers: List<KitchenTimerRecord>)
}

internal class KitchenTimerState(
    private val clock: () -> Long,
    private val effects: KitchenTimerEffects,
    initial: List<KitchenTimerRecord> = emptyList(),
) {
    var timers = initial.distinctBy { it.id }.take(10)
        private set
    var foreground = false
    var notificationsAllowed = true
    var alarmsAllowed = true

    fun start(timer: KitchenTimerRecord): Boolean {
        if (timers.size >= 10 || timers.any { it.id == timer.id }) return false
        require(timer.lengthMs in 1..86_400_000 && timer.sourceDurationMs in 1..86_400_000)
        require(timer.label.isNotBlank() && timer.id.isNotBlank())
        commit(timers + timer.copy(state = "running", dueMs = clock() + timer.lengthMs,
            pausedMs = 0, doneMs = 0, ringUntilMs = 0))
        return true
    }

    fun pause(id: String) {
        expire()
        val timer = timers.find { it.id == id && it.state == "running" } ?: return
        replace(timer.copy(state = "paused", pausedMs = timer.remaining(clock()),
            dueMs = 0, ringUntilMs = 0))
    }

    fun resume(id: String) {
        val timer = timers.find { it.id == id && it.state == "paused" } ?: return
        replace(timer.copy(state = "running", dueMs = clock() + timer.pausedMs,
            doneMs = 0, ringUntilMs = 0))
    }

    fun add(id: String, milliseconds: Long) {
        require(milliseconds in 1..86_400_000)
        expire()
        val timer = timers.find { it.id == id } ?: return
        val next = when (timer.state) {
            "done" -> timer.copy(state = "running", lengthMs = milliseconds,
                dueMs = clock() + milliseconds, doneMs = 0, ringUntilMs = 0)
            "paused" -> timer.copy(lengthMs = timer.lengthMs + milliseconds,
                pausedMs = timer.pausedMs + milliseconds)
            else -> timer.copy(lengthMs = timer.lengthMs + milliseconds,
                dueMs = timer.dueMs + milliseconds)
        }
        replace(next)
    }

    fun cancel(id: String) {
        if (timers.none { it.id == id }) return
        commit(timers.filterNot { it.id == id })
    }

    fun undo(timer: KitchenTimerRecord): Boolean {
        if (timers.size >= 10 || timers.any { it.id == timer.id }) return false
        commit(timers + timer)
        expire()
        return true
    }

    fun expire() {
        val now = clock()
        val next = timers.map { timer ->
            if (timer.state == "running" && timer.dueMs <= now) {
                timer.copy(state = "done", doneMs = timer.dueMs, dueMs = 0,
                    ringUntilMs = if (foreground || (notificationsAllowed && alarmsAllowed)) now + 120_000 else 0)
            } else if (timer.state == "done" && timer.ringUntilMs > 0 &&
                (timer.ringUntilMs <= now || (!foreground && (!notificationsAllowed || !alarmsAllowed)))) {
                timer.copy(ringUntilMs = 0)
            } else timer
        }
        if (next != timers) commit(next)
    }

    fun rearm() {
        for (timer in timers) {
            if (timer.state == "running" && alarmsAllowed) effects.schedule(timer.id, timer.dueMs)
            else effects.cancel(timer.id)
        }
    }

    private fun replace(timer: KitchenTimerRecord) = commit(timers.map { if (it.id == timer.id) timer else it })

    private fun commit(next: List<KitchenTimerRecord>) {
        effects.save(next)
        for (timer in timers) if (next.none { it.id == timer.id }) effects.cancel(timer.id)
        timers = next
        rearm()
        effects.changed(timers)
    }
}
