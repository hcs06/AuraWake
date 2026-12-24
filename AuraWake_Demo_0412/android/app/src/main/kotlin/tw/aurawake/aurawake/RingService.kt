package tw.aurawake.aurawake

import android.app.*
import android.content.*
import android.media.*
import android.net.Uri
import android.os.*

import java.io.File

fun Context.trackUri(id: String): Uri {
    if (id.isEmpty()) return RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM)
    require(id.matches(Regex("[a-zA-Z0-9-]+")))
    val mp4 = File(filesDir,"$id.mp4")
    return Uri.fromFile(if (mp4.isFile) mp4 else File(filesDir,"$id.mp3"))
}

fun Context.playRing(uri:Uri,volume:Int,loop:Boolean,failed:()->Unit):MediaPlayer {
    val p=MediaPlayer()
    try {
        p.setAudioAttributes(AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ALARM).build())
        p.setWakeMode(this,PowerManager.PARTIAL_WAKE_LOCK)
        val gain=volume/100f
        p.setVolume(gain,gain)
        p.isLooping=loop
        p.setOnErrorListener { _,_,_-> failed(); true }
        p.setOnPreparedListener { it.start() }
        p.setDataSource(this,uri)
        p.prepareAsync()
    } catch(e:Exception){p.release();throw e}
    return p
}

class RingService : Service() {
    private var player: MediaPlayer? = null
    companion object {
        var active: String? = null
            private set
        var onChanged: (() -> Unit)? = null
    }
    private val handler = Handler(Looper.getMainLooper())
    private val vibrator by lazy { getSystemService(Vibrator::class.java) }
    override fun onBind(intent: Intent?) = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val store = AlarmStore(this)
        if (intent?.action != "ring") {
            if (intent?.action == "later") {
                val alarm = active?.let { store.alarms.optJSONObject(it) }
                if (alarm != null) {
                    if (!store.exact) return START_NOT_STICKY
                    alarm.put("snoozeAt", System.currentTimeMillis() + alarm.optInt("snooze",5)*60000L)
                    store.plan()
                }
            }
            stopSelf()
            return START_NOT_STICKY
        }
        val alarm = store.plan(firing = true)

        if (alarm == null) {
            if (active == null) stopSelf()
            return START_NOT_STICKY
        }
        clear()
        active = alarm.getString("id")
        onChanged?.invoke()
        val nm = getSystemService(NotificationManager::class.java)
        if (Build.VERSION.SDK_INT >= 26) nm.createNotificationChannel(
            NotificationChannel("wake", "起床鈴聲", NotificationManager.IMPORTANCE_HIGH).apply {
                setSound(null,null)
            })
        val b = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(this,"wake") else Notification.Builder(this)
        if (Build.VERSION.SDK_INT >= 31) {
            b.setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE)
        }
        val mins = alarm.optInt("snooze",5)
        startForeground(51, b.setSmallIcon(android.R.drawable.ic_lock_idle_alarm)
            .setContentTitle("AuraWake · 起床時間到了")
            .setCategory(Notification.CATEGORY_ALARM).setVisibility(Notification.VISIBILITY_PUBLIC)
            .setContentIntent(homeIntent()).setOngoing(true)
            .addAction(android.R.drawable.ic_media_pause,"貪睡 $mins 分鐘",ringIntent("later"))
            .addAction(android.R.drawable.ic_delete,"停止",ringIntent("stop")).build())
        if (store.settings.optBoolean("vibrate",true)) {
            val pattern = longArrayOf(0,500,250,500,1500)
            val attrs = AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ALARM).build()
            if (Build.VERSION.SDK_INT >= 26) vibrator.vibrate(VibrationEffect.createWaveform(pattern,0),attrs)
            else vibrator.vibrate(pattern,0,attrs)
        }
        val volume = alarm.optInt("volume",70)
        val gradual = store.settings.optBoolean("fade",true)
        // 未回應才加強，絕不更動手機系統音量或超出使用者選定音量。
        val backup = store.settings.optBoolean("backup",false)
        var initial = if (backup) volume * 7 / 10 else volume
        fun start(uri: Uri, fail: () -> Unit) {
            player?.release()
            player = null
            try {
                val level = initial
                val p = playRing(uri, if (gradual) minOf(1,level) else level,true,fail)
                player = p
                if (gradual) for (step in 1..30) handler.postDelayed({
                    if (player === p) {
                        val gain = level * step / 3000f
                        p.setVolume(gain,gain)
                    }
                },step*1000L)
            } catch (_: Exception) { fail() }
        }
        fun fallback() = start(trackUri("")) {
            start(RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE)) { stopSelf() }
        }
        val uri = if (alarm.has("oldUri")) Uri.parse(alarm.getString("oldUri"))
            else trackUri(alarm.optString("track"))
        start(uri) { fallback() }
        if (backup) {
            for (step in 1..30) handler.postDelayed({
                val gain = (initial + (volume-initial)*step/30f)/100f
                runCatching { player?.setVolume(gain,gain) }
            },180000L+step*1000L)
            handler.postDelayed({
                initial = volume
                fallback()
            },300000L)
        }
        handler.postDelayed({stopSelf()},if (backup) 600000L else 300000L)
        return START_NOT_STICKY
    }

    private fun clear() {
        handler.removeCallbacksAndMessages(null)
        vibrator.cancel()
        player?.release()
        player = null
    }
    override fun onDestroy() {
        clear()
        active = null
        onChanged?.invoke()
        super.onDestroy()
    }
}
