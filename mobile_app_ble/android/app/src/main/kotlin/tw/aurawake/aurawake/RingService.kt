package tw.aurawake.aurawake

import android.app.*
import android.content.*
import android.media.*
import android.net.Uri
import android.os.*

fun Context.ringPrefs() = getSharedPreferences("sound", Context.MODE_PRIVATE)
fun Context.ringIntent(action:String) = PendingIntent.getService(this,0,
    Intent(this,RingService::class.java).setAction(action),
    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
fun Context.homeIntent() = PendingIntent.getActivity(this,0,Intent(this,MainActivity::class.java),PendingIntent.FLAG_IMMUTABLE)
fun Context.planRing(at:Long):Boolean {
    val manager=getSystemService(AlarmManager::class.java)
    val op=ringIntent("ring")
    manager.cancel(op)
    ringPrefs().edit().remove("at").apply()
    if(at==0L) { stopService(Intent(this,RingService::class.java)); return true }
    if(at<=System.currentTimeMillis() || !getSystemService(NotificationManager::class.java).areNotificationsEnabled() ||
        (Build.VERSION.SDK_INT>=31 && !manager.canScheduleExactAlarms())) return false
    return try {
        manager.setAlarmClock(AlarmManager.AlarmClockInfo(at,homeIntent()),op)
        ringPrefs().edit().putLong("at",at).apply()
        true
    } catch (_:SecurityException) { false }
}
class RestoreAlarm:BroadcastReceiver(){
    override fun onReceive(context:Context,intent:Intent){
        val at=context.ringPrefs().getLong("at",0)
        if(intent.action==Intent.ACTION_BOOT_COMPLETED && at>System.currentTimeMillis()) context.planRing(at)
    }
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
class RingService:Service(){
    private var player:MediaPlayer?=null
    private val handler=Handler(Looper.getMainLooper())
    override fun onBind(intent:Intent?)=null
    override fun onStartCommand(intent:Intent?,flags:Int,startId:Int):Int {
        if(intent?.action!="ring"){
            if(intent?.action=="later" && !planRing(System.currentTimeMillis()+300000)){
                android.widget.Toast.makeText(this,"貪睡設定失敗",android.widget.Toast.LENGTH_LONG).show()
                return START_NOT_STICKY
            }
            stopSelf()
            return START_NOT_STICKY
        }
        val prefs=ringPrefs()
        if(!prefs.getBoolean("enabled",false) || prefs.getLong("at",0)==0L){stopSelf();return START_NOT_STICKY}
        prefs.edit().remove("at").apply()
        val nm=getSystemService(NotificationManager::class.java)
        if(Build.VERSION.SDK_INT>=26) nm.createNotificationChannel(NotificationChannel("wake","起床鈴聲",NotificationManager.IMPORTANCE_HIGH).apply{setSound(null,null)})
        val b=if(Build.VERSION.SDK_INT>=26) Notification.Builder(this,"wake") else Notification.Builder(this)
        startForeground(51,b.setSmallIcon(android.R.drawable.ic_lock_idle_alarm).setContentTitle("AuraWake · 起床時間到了")
            .setCategory(Notification.CATEGORY_ALARM).setVisibility(Notification.VISIBILITY_PUBLIC)
            .setContentIntent(homeIntent()).setOngoing(true)
            .addAction(android.R.drawable.ic_media_pause,"貪睡 5 分鐘",ringIntent("later"))
            .addAction(android.R.drawable.ic_delete,"停止",ringIntent("stop")).build())
        val volume=prefs.getInt("volume",40)
        fun fallback(){
            player?.release()
            try { player=playRing(RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM),volume,true){stopSelf()} }
            catch(_:Exception){stopSelf()}
        }
        val uri=prefs.getString("uri",null)
        if(uri==null)fallback() else try{player=playRing(Uri.parse(uri),volume,true){fallback()}}catch(_:Exception){fallback()}
        handler.postDelayed({stopSelf()},300000)
        return START_NOT_STICKY
    }
    override fun onDestroy(){
        handler.removeCallbacksAndMessages(null)
        player?.release()
        super.onDestroy()
    }
}
