package com.sylph.cookdex

import android.Manifest
import android.app.*
import android.content.*
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.media.RingtoneManager
import android.net.Uri
import android.os.*
import android.provider.Settings
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import org.json.JSONObject

internal class TimerHost(private val activity: Activity, private val channel: MethodChannel) {
    private val runtime = TimerRuntime.get(activity)
    private var dartReady = false
    private var pendingOpen: String? = null
    private var soundPicker: MethodChannel.Result? = null
    init { runtime.channel = channel; channel.setMethodCallHandler(::handle) }
    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        try {
            val data = call.arguments as? Map<*, *> ?: emptyMap<Any, Any>()
            val id = data["id"] as? String ?: ""
            runtime.permissions()
            when (call.method) {
                "audioSettings" -> { result.success(runtime.audioPreferences.snapshot()); return }
                "pickTimerSound" -> {
                    if (soundPicker != null) { result.error("timers", "Sound picker is already open.", null); return }
                    TimerAudioOutput.get(activity).stopPreview()
                    soundPicker = result
                    try {
                        activity.startActivityForResult(Intent(RingtoneManager.ACTION_RINGTONE_PICKER)
                            .putExtra(RingtoneManager.EXTRA_RINGTONE_TYPE, RingtoneManager.TYPE_ALARM)
                            .putExtra(RingtoneManager.EXTRA_RINGTONE_SHOW_SILENT, false)
                            .putExtra(RingtoneManager.EXTRA_RINGTONE_SHOW_DEFAULT, false)
                            .putExtra(RingtoneManager.EXTRA_RINGTONE_TITLE, "Timer sound")
                            .putExtra(RingtoneManager.EXTRA_RINGTONE_EXISTING_URI,
                                runtime.audioPreferences.sound?.let(Uri::parse)), REQUEST_SOUND)
                    } catch (error: Exception) { soundPicker = null; throw error }
                    return
                }
                "resetTimerSound" -> {
                    TimerAudioOutput.get(activity).stopPreview()
                    runtime.audioPreferences.select(null)
                    result.success(runtime.audioPreferences.snapshot()); return
                }
                "setTimerVolume" -> {
                    runtime.audioPreferences.setVolume((data["volume"] as Number).toDouble())
                    TimerAudioOutput.get(activity).preview(runtime.audioPreferences)
                    result.success(runtime.audioPreferences.snapshot()); return
                }
                "stopTimerPreview" -> { TimerAudioOutput.get(activity).stopPreview(); result.success(null); return }

                "snapshot" -> { dartReady = true; runtime.engine.expire() }
                "start" -> {
                    val record = runtime.decode(JSONObject(data)) ?: throw IllegalArgumentException("Invalid timer.")
                    if (runtime.engine.start(record) && Build.VERSION.SDK_INT >= 33 &&
                        !runtime.preferences.getBoolean("notificationPrompted", false)) {
                        runtime.preferences.edit().putBoolean("notificationPrompted", true).commit()
                        activity.requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), REQUEST_NOTIFICATIONS)
                    }
                }
                "pause" -> runtime.engine.pause(id)
                "resume" -> runtime.engine.resume(id)
                "add" -> runtime.engine.add(id, (data["milliseconds"] as Number).toLong())
                "cancel" -> runtime.engine.cancel(id)
                "undo" -> if ((data["boot"] as? Number)?.toInt() == runtime.boot) {
                    runtime.decode(JSONObject(data))?.let { runtime.engine.undo(it) }
                }
                "foreground" -> runtime.visible(data["active"] == true)
                "notificationSettings" -> {
                    activity.startActivity(if (Build.VERSION.SDK_INT >= 26)
                        Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, activity.packageName)
                    else Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:" + activity.packageName)))
                    result.success(null); return
                }
                "alarmSettings" -> {
                    if (Build.VERSION.SDK_INT >= 31) activity.startActivity(Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM,
                        Uri.parse("package:" + activity.packageName)))
                    result.success(null); return
                }
                else -> { result.notImplemented(); return }
            }
            runtime.update()
            val snapshot = runtime.snapshot().toMutableMap()
            pendingOpen?.let { snapshot["openTimer"] = it; pendingOpen = null }
            result.success(snapshot)
        } catch (_: Exception) { result.error("timers", "Could not update timers. Please try again.", null) }
    }
    fun visible(active: Boolean) {
        if (!active) TimerAudioOutput.get(activity).stopPreview()
        runtime.visible(active)
    }
    @Suppress("DEPRECATION")
    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQUEST_SOUND) return false
        val callback = soundPicker
        soundPicker = null
        val uri = if (Build.VERSION.SDK_INT >= 33)
            data?.getParcelableExtra(RingtoneManager.EXTRA_RINGTONE_PICKED_URI, Uri::class.java)
            else data?.getParcelableExtra<Uri>(RingtoneManager.EXTRA_RINGTONE_PICKED_URI)
        if (resultCode != Activity.RESULT_OK || uri == null) { callback?.success(null); return true }
        try {
            require(uri.scheme in listOf("content", "android.resource"))
            runtime.audioPreferences.select(uri,
                data != null && data.flags and Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION != 0)
            callback?.success(runtime.audioPreferences.snapshot())
        } catch (_: Exception) { callback?.error("timers", "Could not choose that timer sound. Please try again.", null) }
        return true
    }
    fun permissionResult() { runtime.permissions(); runtime.engine.rearm(); runtime.update() }
    fun open(intent: Intent) {
        intent.getStringExtra("cookdexTimer")?.let {
            if (dartReady) channel.invokeMethod("openTimer", it) else pendingOpen = it
            intent.removeExtra("cookdexTimer")
        }
    }
    fun close() {
        TimerAudioOutput.get(activity).stopPreview()
        soundPicker?.success(null); soundPicker = null
        runtime.visible(false)
        if (runtime.channel === channel) runtime.channel = null
        channel.setMethodCallHandler(null)
    }
    companion object { const val REQUEST_NOTIFICATIONS = 4520; const val REQUEST_SOUND = 4521 }
}

internal class TimerRuntime private constructor(private val context: Context) : KitchenTimerEffects {
    val preferences = context.getSharedPreferences("cookdex_device_timers", Context.MODE_PRIVATE)
    val audioPreferences = TimerAudioPreferences(context)
    val boot = Settings.Global.getInt(context.contentResolver, Settings.Global.BOOT_COUNT, 0)
    private val alarms = context.getSystemService(AlarmManager::class.java)
    private val notifications = context.getSystemService(NotificationManager::class.java)
    var alarmChannelId: String = preferences.getString("alarmChannel", DONE)!!
        private set
    private val handler = Handler(Looper.getMainLooper())
    private var revision = 0L
    private var posted = emptySet<String>()
    private var postedStates = emptyMap<String, String>()
    private var updating = false
    var channel: MethodChannel? = null
    val engine: KitchenTimerState
    private val wake = Runnable { engine.expire(); update() }
    init {
        channels()
        val saved = if (preferences.getInt("boot", -1) == boot) {
            try {
                val array = JSONArray(preferences.getString("timers", "[]"))
                (0 until minOf(array.length(), 10)).mapNotNull { decode(array.optJSONObject(it)) }
            } catch (_: Exception) { emptyList() }
        } else {
            preferences.edit().remove("timers").putInt("boot", boot).commit()
            emptyList()
        }
        engine = KitchenTimerState(SystemClock::elapsedRealtime, this, saved)
        posted = saved.map { it.id }.toSet()
        postedStates = saved.associate { it.id to it.state }
        permissions()
    }
    private fun channels() {
        if (Build.VERSION.SDK_INT < 26) return
        notifications.createNotificationChannel(NotificationChannel(RUNNING, "Timers", NotificationManager.IMPORTANCE_LOW).apply {
            setSound(null, null); enableVibration(false); setShowBadge(false)
        })
        ensureSilentAlarmChannel()
    }
    private fun ensureSilentAlarmChannel() {
        if (Build.VERSION.SDK_INT < 26) return
        retireUnusedAlarmChannels()
        val current = notifications.getNotificationChannel(alarmChannelId)
        val previous = current ?: notifications.getNotificationChannel(LEGACY_DONE)
        audioPreferences.migrate(previous?.sound)
        if (current != null && current.sound == null) return
        // Android will not let an app silence an existing user-overridden channel.
        // Transfer its sound to our sole player before posting on a fresh silent one.
        var nextId = alarmChannelId
        var generation = preferences.getInt("alarmChannelGeneration", 2)
        if (current != null) {
            audioPreferences.select(current.sound)
            do { generation++; nextId = "cookdex_timer_alarms_v$generation" }
            while (notifications.getNotificationChannel(nextId) != null)
        }
        notifications.createNotificationChannel(NotificationChannel(nextId, "Timer alarms",
            previous?.importance ?: NotificationManager.IMPORTANCE_HIGH).apply {
            setSound(null, alarmAttributes())
            vibrationPattern = previous?.vibrationPattern ?: longArrayOf(0, 180, 120, 180, 900)
            enableVibration(previous?.shouldVibrate() ?: true)
            setShowBadge(false)
        })
        val keepHidden = previous?.lockscreenVisibility == Notification.VISIBILITY_SECRET
        val hidden = preferences.getStringSet("hiddenAlarmChannels", emptySet())!!.toMutableSet()
        // Channel visibility is system-owned. Retain this unused control until
        // its owner changes it, rather than expose a previously hidden alarm.
        if (keepHidden) hidden.add(previous!!.id)
        check(preferences.edit().putString("alarmChannel", nextId)
            .putInt("alarmChannelGeneration", generation).putStringSet("hiddenAlarmChannels", hidden).commit())
        alarmChannelId = nextId
        if (previous != null && !keepHidden) retireAlarmChannel(previous.id)
    }
    private fun retireAlarmChannel(id: String) {
        try { notifications.deleteNotificationChannel(id) }
        catch (_: SecurityException) {
            // Android cannot delete a channel used by an active foreground service.
            val pending = preferences.getStringSet("retiredAlarmChannels", emptySet())!!.toMutableSet()
            pending.add(id)
            check(preferences.edit().putStringSet("retiredAlarmChannels", pending).commit())
        }
    }
    fun retireUnusedAlarmChannels() {
        if (Build.VERSION.SDK_INT < 26) return
        val pending = preferences.getStringSet("retiredAlarmChannels", emptySet())!!.toMutableSet()
        if (pending.isEmpty()) return
        val retired = pending.filter { id ->
            if (id == alarmChannelId) false else try {
                notifications.deleteNotificationChannel(id); true
            } catch (_: SecurityException) { false }
        }
        if (retired.isNotEmpty()) {
            pending.removeAll(retired.toSet())
            check(preferences.edit().putStringSet("retiredAlarmChannels", pending).commit())
        }
    }
    private fun alarmVisibility(): Int {
        if (Build.VERSION.SDK_INT < 26) return Notification.VISIBILITY_PRIVATE
        val current = notifications.getNotificationChannel(alarmChannelId)
        val hidden = preferences.getStringSet("hiddenAlarmChannels", emptySet())!!.toMutableSet()
        val explicit = current?.lockscreenVisibility in listOf(Notification.VISIBILITY_PRIVATE, Notification.VISIBILITY_SECRET)
        val retired = hidden.filter { explicit || notifications.getNotificationChannel(it)?.lockscreenVisibility != Notification.VISIBILITY_SECRET }
        if (retired.isNotEmpty()) {
            hidden.removeAll(retired.toSet())
            check(preferences.edit().putStringSet("hiddenAlarmChannels", hidden).commit())
            retired.forEach(::retireAlarmChannel)
        }
        return if (hidden.isNotEmpty() || current?.lockscreenVisibility == Notification.VISIBILITY_SECRET)
            Notification.VISIBILITY_SECRET else Notification.VISIBILITY_PRIVATE
    }
    fun permissions() {
        ensureSilentAlarmChannel()
        engine.alarmsAllowed = Build.VERSION.SDK_INT < 31 || alarms.canScheduleExactAlarms()
        engine.notificationsAllowed = notifications.areNotificationsEnabled() &&
            (Build.VERSION.SDK_INT < 33 || context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED) &&
            (Build.VERSION.SDK_INT < 26 || notifications.getNotificationChannel(alarmChannelId).importance != NotificationManager.IMPORTANCE_NONE)
    }
    fun visible(active: Boolean) {
        engine.foreground = active; permissions(); engine.expire(); engine.rearm(); update()
    }
    override fun save(timers: List<KitchenTimerRecord>) {
        val array = JSONArray()
        timers.forEach { array.put(JSONObject(encode(it))) }
        check(preferences.edit().putInt("boot", boot).putString("timers", array.toString()).commit())
    }
    override fun schedule(id: String, elapsedDeadline: Long) {
        if (Build.VERSION.SDK_INT >= 31 && !alarms.canScheduleExactAlarms()) return
        val wallDeadline = System.currentTimeMillis() + (elapsedDeadline - SystemClock.elapsedRealtime()).coerceAtLeast(0)
        // Alarm-clock delivery avoids setExactAndAllowWhileIdle's per-app idle
        // throttle when several kitchen timers finish close together.
        alarms.setAlarmClock(AlarmManager.AlarmClockInfo(wallDeadline, openIntent(id)), operation("expire", id))
    }
    override fun cancel(id: String) { alarms.cancel(operation("expire", id)) }
    override fun changed(timers: List<KitchenTimerRecord>) { revision++; update() }
    fun update() {
        if (updating) return
        updating = true
        try {
            ensureSilentAlarmChannel()
            handler.removeCallbacks(wake)
            val now = SystemClock.elapsedRealtime()
            val future = engine.timers.mapNotNull {
                when {
                    it.state == "running" && engine.foreground -> it.dueMs
                    it.state == "done" && it.ringUntilMs > now -> it.ringUntilMs
                    else -> null
                }
            }.minOrNull()
            if (future != null) handler.postDelayed(wake, (future - now).coerceAtLeast(1))
            val ids = engine.timers.map { it.id }.toSet()
            (posted - ids).forEach { notifications.cancel(notificationId(it)) }
            if (engine.notificationsAllowed) {
                engine.timers.forEach {
                    // A running notification already exists. Repost when it
                    // becomes done so ONLY_ALERT_ONCE does not suppress its alert.
                    if (it.state == "done" && it.ringUntilMs > now && postedStates[it.id] != "done")
                        notifications.cancel(notificationId(it.id))
                    notifications.notify(notificationId(it.id), notification(it))
                }
                if (engine.timers.size > 1) notifications.notify(SUMMARY_ID, builder(RUNNING)
                    .setSmallIcon(R.drawable.ic_kitchen_timer).setContentTitle("Timers")
                    .setContentText(engine.timers.size.toString() + " timers").setGroup(GROUP)
                    .setVisibility(if (engine.timers.any { it.state == "done" }) alarmVisibility() else Notification.VISIBILITY_PRIVATE)
                    .setGroupSummary(true).setOnlyAlertOnce(true).setLocalOnly(true)
                    .setContentIntent(openIntent(engine.timers.first().id)).build())
                else notifications.cancel(SUMMARY_ID)
            } else {
                ids.forEach { notifications.cancel(notificationId(it)) }; notifications.cancel(SUMMARY_ID)
            }
            posted = ids
            postedStates = engine.timers.associate { it.id to it.state }
            if (engine.timers.any { it.state == "done" && it.ringUntilMs > now }) {
                val intent = Intent(context, TimerRingingService::class.java)
                if (Build.VERSION.SDK_INT >= 26) context.startForegroundService(intent) else context.startService(intent)
            } else context.stopService(Intent(context, TimerRingingService::class.java))
            revision++; channel?.invokeMethod("changed", snapshot())
        } finally { updating = false }
    }
    fun snapshot(): Map<String, Any> = mapOf("revision" to revision,
        "notificationsAllowed" to engine.notificationsAllowed, "alarmsAllowed" to engine.alarmsAllowed,
        "timers" to engine.timers.map(::encode))
    private fun encode(timer: KitchenTimerRecord): Map<String, Any?> {
        val offset = System.currentTimeMillis() - SystemClock.elapsedRealtime()
        return mapOf("id" to timer.id, "label" to timer.label, "recipeId" to timer.recipeId, "recipeName" to timer.recipeName,
            "lengthMs" to timer.lengthMs, "sourceDurationMs" to timer.sourceDurationMs,
            "state" to timer.state, "pausedMs" to timer.pausedMs,
            "deadlineMs" to if (timer.state == "running") offset + timer.dueMs else null,
            "doneAtMs" to if (timer.state == "done") offset + timer.doneMs else null,
            "ringUntilMs" to if (timer.ringUntilMs > 0) offset + timer.ringUntilMs else null,
            "stepIndex" to timer.stepIndex, "timeIndex" to timer.timeIndex, "sourceText" to timer.sourceText,
            "rangeMaximumMs" to timer.rangeMaximumMs, "elapsedDeadlineMs" to timer.dueMs,
            "doneElapsedMs" to timer.doneMs, "ringElapsedMs" to timer.ringUntilMs, "boot" to boot)
    }
    fun decode(json: JSONObject?): KitchenTimerRecord? {
        if (json == null) return null
        val id = json.optString("id"); val label = json.optString("label")
        val length = json.optLong("lengthMs"); val source = json.optLong("sourceDurationMs", length)
        val state = json.optString("state", "running")
        if (id.isBlank() || label.isBlank() || length !in 1..31_536_000_000 ||
            source !in 1..86_400_000 || state !in listOf("running", "paused", "done")) return null
        val offset = System.currentTimeMillis() - SystemClock.elapsedRealtime()
        fun elapsed(key: String, wall: String) = if (json.has(key) && !json.isNull(key)) json.optLong(key)
            else if (!json.isNull(wall)) json.optLong(wall) - offset else 0L
        return KitchenTimerRecord(id, label, json.optString("recipeId"), json.optString("recipeName"), length, source,
            state, elapsed("elapsedDeadlineMs", "deadlineMs"), json.optLong("pausedMs").coerceAtLeast(0),
            elapsed("doneElapsedMs", "doneAtMs"), elapsed("ringElapsedMs", "ringUntilMs"),
            if (json.isNull("stepIndex")) null else json.optInt("stepIndex"),
            if (json.isNull("timeIndex")) null else json.optInt("timeIndex"),
            if (json.isNull("sourceText")) null else json.optString("sourceText"),
            if (json.isNull("rangeMaximumMs")) null else json.optLong("rangeMaximumMs"))
    }
    fun action(action: String, id: String) {
        permissions()
        when (action) {
            "expire" -> engine.expire()
            "pause" -> engine.pause(id)
            "resume" -> engine.resume(id)
            "minute" -> engine.add(id, 60_000)
            "range" -> engine.timers.find { it.id == id }?.let {
                val rest = (it.rangeMaximumMs ?: it.sourceDurationMs) - it.sourceDurationMs
                if (rest > 0) engine.add(id, rest)
            }
            "cancel", "stop" -> engine.cancel(id)
            "clock" -> engine.rearm()
        }
        update()
    }
    fun notification(timer: KitchenTimerRecord): Notification {
        val done = timer.state == "done"; val paused = timer.state == "paused"
        val builder = builder(if (done) alarmChannelId else RUNNING)
            .setSmallIcon(R.drawable.ic_kitchen_timer)
            .setContentTitle(timer.notificationTitle())
            .setContentText(timer.notificationText())
            .setContentIntent(openIntent(timer.id)).setDeleteIntent(operation("cancel", timer.id))
            .setCategory(if (done) Notification.CATEGORY_ALARM else Notification.CATEGORY_PROGRESS)
            .setVisibility(if (done) alarmVisibility() else Notification.VISIBILITY_PRIVATE).setLocalOnly(true)
            .setOnlyAlertOnce(true).setOngoing(!done && !paused).setGroup(GROUP).setShowWhen(false)
        // High importance and vibration preserve notification presentation.
        // The bounded cookdex service is the sole owner of alarm audio.
        if (Build.VERSION.SDK_INT < 26) builder
            .setSound(null, alarmAttributes())
            .setVibrate(if (timer.shouldRing(SystemClock.elapsedRealtime())) longArrayOf(0, 180, 120, 180, 900) else null)
            .setPriority(if (done) Notification.PRIORITY_HIGH else Notification.PRIORITY_LOW)
        else if (done && timer.ringUntilMs <= SystemClock.elapsedRealtime())
            builder.setGroupAlertBehavior(Notification.GROUP_ALERT_SUMMARY)
        fun button(label: String, action: String) {
            builder.addAction(Notification.Action.Builder(null, label, operation(action, timer.id)).build())
        }
        if (done) {
            button("Stop", "stop"); button("+1 min", "minute")
            val rest = (timer.rangeMaximumMs ?: timer.sourceDurationMs) - timer.sourceDurationMs
            if (rest > 0 && rest != 60_000L) button(rangeLabel(rest), "range")
        } else if (paused) { button("Resume", "resume"); button("Cancel", "cancel") }
        else {
            builder.setWhen(System.currentTimeMillis() + timer.dueMs - SystemClock.elapsedRealtime())
                .setShowWhen(true).setUsesChronometer(true).setChronometerCountDown(true)
            button("Pause", "pause"); button("+1 min", "minute"); button("Cancel", "cancel")
        }
        return builder.build()
    }
    private fun builder(channel: String) = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(context, channel)
        else Notification.Builder(context)
    private fun operation(action: String, id: String): PendingIntent = PendingIntent.getBroadcast(context, 0,
        Intent(context, TimerActionReceiver::class.java).setAction("timer." + action)
            .setData(Uri.parse("cookdex-timer://" + action + "/" + Uri.encode(id))).putExtra("timerId", id),
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
    private fun openIntent(id: String): PendingIntent = PendingIntent.getActivity(context, 0,
        Intent(context, MainActivity::class.java).setAction(Intent.ACTION_MAIN)
            .setData(Uri.parse("cookdex-timer://open/" + Uri.encode(id))).putExtra("cookdexTimer", id)
            .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP),
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
    companion object {
        const val RUNNING = "cookdex_timers"; const val DONE = "cookdex_timer_alarms_v2"
        const val LEGACY_DONE = "cookdex_timer_alarms"
        const val GROUP = "cookdex_timers_group"; const val SUMMARY_ID = 19001
        private var instance: TimerRuntime? = null
        fun get(context: Context): TimerRuntime = instance ?: TimerRuntime(context.applicationContext).also { instance = it }
        fun notificationId(id: String) = 20000 + (id.hashCode() and 0x3fffffff)
        fun alarmAttributes(): AudioAttributes = AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ALARM)
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION).build()
        fun originalSound(context: Context): Uri = Uri.parse("android.resource://" + context.packageName + "/raw/kitchen_timer")
        fun rangeLabel(ms: Long): String = if (ms % 60_000 == 0L) "+" + (ms / 60_000) + " min" else "+" + (ms / 1000) + " sec"
    }
}

class TimerActionReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        try {
            val action = if (intent.action == Intent.ACTION_TIME_CHANGED || intent.action == Intent.ACTION_TIMEZONE_CHANGED)
                "clock" else intent.action?.removePrefix("timer.") ?: return
            TimerRuntime.get(context).action(action, intent.getStringExtra("timerId") ?: "")
        } catch (_: Exception) { /* Receiver failure must not crash recipe access. */ }
    }
}

/** Only active during ringing, never during a running countdown. */
class TimerRingingService : Service() {
    private val handler = Handler(Looper.getMainLooper())
    private var wakeLock: PowerManager.WakeLock? = null
    private val cutoff = Runnable { TimerRuntime.get(this).engine.expire(); TimerRuntime.get(this).update() }
    override fun onBind(intent: Intent?) = null
    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val runtime = TimerRuntime.get(this); val now = SystemClock.elapsedRealtime()
        val ringing = runtime.engine.timers.filter { it.state == "done" && it.ringUntilMs > now }
        if (ringing.isEmpty()) { stopSelf(); return START_NOT_STICKY }
        val first = ringing.minBy { it.doneMs }
        startForeground(TimerRuntime.notificationId(first.id), runtime.notification(first))
        handler.removeCallbacks(cutoff)
        handler.postDelayed(cutoff, (ringing.minOf { it.ringUntilMs } - now).coerceAtLeast(1))
        if (wakeLock == null) wakeLock = getSystemService(PowerManager::class.java)
            .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, packageName + ":timer-ring").apply { setReferenceCounted(false) }
        wakeLock?.acquire((ringing.maxOf { it.ringUntilMs } - now).coerceAtMost(120_000) + 1000)
        val channel = if (Build.VERSION.SDK_INT >= 26)
            getSystemService(NotificationManager::class.java).getNotificationChannel(runtime.alarmChannelId) else null
        TimerAudioOutput.get(this).ring(runtime.audioPreferences)
        val vibrator = getSystemService(Vibrator::class.java)
        if (channel?.shouldVibrate() != false) {
            val pattern = channel?.vibrationPattern ?: longArrayOf(0, 180, 120, 180, 900)
            if (Build.VERSION.SDK_INT >= 26) vibrator.vibrate(VibrationEffect.createWaveform(pattern, 0), TimerRuntime.alarmAttributes())
            else vibrator.vibrate(pattern, 0, TimerRuntime.alarmAttributes())
        }
        return START_NOT_STICKY
    }
    override fun onDestroy() {
        handler.removeCallbacks(cutoff); TimerAudioOutput.get(this).stopRing()
        getSystemService(Vibrator::class.java).cancel()
        if (wakeLock?.isHeld == true) wakeLock?.release()
        stopForeground(STOP_FOREGROUND_DETACH)
        TimerRuntime.get(this).retireUnusedAlarmChannels()
        super.onDestroy()
    }
}
