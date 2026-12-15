package tw.aurawake.aurawake

import android.app.*
import android.content.*
import android.os.Build
import org.json.JSONObject
import java.util.Calendar

fun Context.ringPrefs() = getSharedPreferences("sound", Context.MODE_PRIVATE)
fun Context.ringIntent(action: String): PendingIntent {
    val intent = Intent(this, RingService::class.java).setAction(action)
    val flags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
    // An alarm can fire with the app cached. A regular background service
    // PendingIntent is rejected on Android O+ before onStartCommand runs.
    return if (action == "ring" && Build.VERSION.SDK_INT >= 26)
        PendingIntent.getForegroundService(this, 0, intent, flags)
    else PendingIntent.getService(this, 0, intent, flags)
}
fun Context.homeIntent() = PendingIntent.getActivity(
    this, 0, Intent(this, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE
)

class AlarmStore(private val app: Context) {
    private val prefs = app.ringPrefs()
    private val manager = app.getSystemService(AlarmManager::class.java)
    val exact get() = Build.VERSION.SDK_INT < 31 || manager.canScheduleExactAlarms()
    val notifications get() = app.getSystemService(NotificationManager::class.java).areNotificationsEnabled()
    val data = JSONObject(prefs.getString("clock3", null) ?: "{}")
    val alarms = section("alarms")
    val tracks = section("tracks")
    val settings = section("settings")
    private fun section(key: String): JSONObject =
        data.optJSONObject(key) ?: JSONObject().also { data.put(key, it) }

    init {
        // Keep an outstanding 0.2 alarm and its original audio until it is edited.
        if (!prefs.contains("clock3")) {
            val at = prefs.getLong("at", 0)
            val volume = prefs.getInt("volume", 70)
            settings.put("volume", volume)
            if (at > System.currentTimeMillis() && prefs.getBoolean("enabled", false)) {
                val c = Calendar.getInstance().apply { timeInMillis = at }
                alarms.put("legacy", JSONObject().put("id","legacy").put("at", at)
                    .put("hour",c[Calendar.HOUR_OF_DAY]).put("minute",c[Calendar.MINUTE])
                    .put("on",true).put("music",true).put("mask",true).put("volume",volume)
                    .put("oldUri",prefs.getString("uri",null)))
            }
            save()
        }
    }

    fun save() { prefs.edit().putString("clock3", data.toString()).apply() }
    fun rows() = alarms.keys().asSequence().map { alarms.getJSONObject(it) }

    // Dart and Kotlin both encode Monday as bit 0. Resolve local wall time for DST.
    private fun next(a: JSONObject, now: Long): Long {
        val days = a.optInt("days")
        for (i in 0..7) {
            val c = Calendar.getInstance().apply {
                timeInMillis = now
                add(Calendar.DATE, i)
                set(Calendar.HOUR_OF_DAY, a.getInt("hour"))
                set(Calendar.MINUTE, a.getInt("minute"))
                set(Calendar.SECOND, 0)
                set(Calendar.MILLISECOND, 0)
            }
            val bit = 1 shl ((c[Calendar.DAY_OF_WEEK] + 5) % 7)
            if (c.timeInMillis > now && (days == 0 || days and bit != 0)) return c.timeInMillis
        }
        error("無效的星期設定")
    }

    fun update(a: JSONObject) {
        require(a.optBoolean("music") || a.optBoolean("mask"))
        if (a.getBoolean("on") && a.getBoolean("music")) {
            check(notifications) { "請先允許鬧鐘通知，再按儲存" }
            check(exact) { "請先允許精準鬧鐘，再按儲存" }
        }
        val id = a.getString("id")
        a.put("at", if (a.getBoolean("on")) next(a, System.currentTimeMillis()) else 0L)
        alarms.put(id, a)
        plan()
    }

    // One Android alarm at a time. Snoozes have their own deadline so that
    // they neither replace tomorrow's repeat nor suppress another alarm.
    fun plan(resetClock: Boolean = false, firing: Boolean = false): JSONObject? {
        val now = System.currentTimeMillis()
        var due: JSONObject? = null
        var earliest = Long.MAX_VALUE
        for (a in rows()) {
            val audible = a.optBoolean("music")
            val snooze = a.optLong("snoozeAt")
            if (snooze > now) earliest = minOf(earliest, snooze)
            else if (snooze > 0) {
                if (firing || now - snooze < 60000) due = a
                a.remove("snoozeAt")
            }
            if (!a.optBoolean("on")) continue
            val at = a.optLong("at")
            if (resetClock && at > now) a.put("at", next(a, now))
            if (at <= now) {
                if (audible && (firing || now - at < 60000)) due = a
                if (a.optInt("days") == 0) a.put("on", false).put("at", 0L)
                else a.put("at", next(a, now))
            }
            if (audible && a.optBoolean("on")) earliest = minOf(earliest, a.getLong("at"))
        }
        val op = app.ringIntent("ring")
        val scheduled = when {
            earliest == Long.MAX_VALUE || !exact -> { manager.cancel(op); 0L }
            else -> {
                manager.setAlarmClock(AlarmManager.AlarmClockInfo(earliest, app.homeIntent()), op)
                earliest
            }
        }
        data.put("planned", scheduled)
        save()
        return due
    }

    fun refresh() {
        // If an exact alarm is already being delivered, let the service
        // consume it and publish the new state to the activity.
        val at = data.optLong("planned")
        if (at > 0 && System.currentTimeMillis() - at in 0L..30000L && exact) return
        plan()
    }
}

class RestoreAlarm : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        AlarmStore(context).plan(intent.action == Intent.ACTION_TIMEZONE_CHANGED ||
            intent.action == Intent.ACTION_TIME_CHANGED)
    }
}