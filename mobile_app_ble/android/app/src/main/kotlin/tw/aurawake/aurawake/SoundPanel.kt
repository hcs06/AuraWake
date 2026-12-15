package tw.aurawake.aurawake

import android.app.*
import android.content.*
import android.media.*
import android.net.Uri
import android.os.*
import android.provider.*
import android.widget.*
import java.text.DateFormat
import java.util.Date

class SoundPanel(val a:Activity){
    val prefs=a.ringPrefs()
    private var preview:MediaPlayer?=null
    private var name:TextView?=null
    fun note(s:String)=Toast.makeText(a,s,Toast.LENGTH_LONG).show()
    fun stopPreview(){preview?.release(); preview=null}
    fun importFile(uri:Uri){
        Thread {
            try {
                val resolver=a.contentResolver
                val title=resolver.query(uri,arrayOf(OpenableColumns.DISPLAY_NAME),null,null,null)?.use{
                    if(it.moveToFirst())it.getString(0) else null
                } ?: "自訂鈴聲"
                val extractor=MediaExtractor()
                try {
                    extractor.setDataSource(a,uri,null)
                    require((0 until extractor.trackCount).any{
                        extractor.getTrackFormat(it).getString(MediaFormat.KEY_MIME)?.startsWith("audio/")==true
                    })
                } finally {extractor.release()}
                resolver.takePersistableUriPermission(uri,Intent.FLAG_GRANT_READ_URI_PERMISSION)
                val old=prefs.getString("uri",null)
                prefs.edit().putString("uri",uri.toString()).putString("name",title).apply()
                if(old!=null && old!=uri.toString())runCatching{resolver.releasePersistableUriPermission(Uri.parse(old),Intent.FLAG_GRANT_READ_URI_PERMISSION)}
                a.runOnUiThread { name?.text=title; note("已選取鈴聲，請試聽") }
            } catch(_:Exception){ a.runOnUiThread{note("無法讀取音軌，請選本機 MP3 或含聲音的 MP4")} }
        }.start()
    }
    fun show(target:Long){
        val box=LinearLayout(a).apply{orientation=LinearLayout.VERTICAL;setPadding(40,14,40,14)}
        fun label(s:String)=TextView(a).apply{text=s;textSize=16f;box.addView(this)}
        fun button(s:String,f:()->Unit){box.addView(Button(a).apply{text=s;setOnClickListener{f()}})}
        val on=Switch(a).apply{text="起床時播放聲音";isChecked=prefs.getBoolean("enabled",false)}
        box.addView(on)
        val at=prefs.getLong("at",0)
        label(if(at>System.currentTimeMillis()) "手機鬧鐘："+DateFormat.getDateTimeInstance().format(Date(at)) else "手機尚未排程")
        label("實機儲存起床時間後生效。展示模式只試聽。通知可停止或貪睡 5 分鐘。")
        name=label(prefs.getString("name",null)?:"系統鬧鐘")
        button("選取 MP3 ／ MP4 音軌"){
            a.startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT).apply{
                addCategory(Intent.CATEGORY_OPENABLE)
                type="*/*"
                putExtra(Intent.EXTRA_MIME_TYPES,arrayOf("audio/mpeg","audio/mp4","video/mp4","audio/x-m4a"))
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION)
            },815)
        }
        val vol=label("")
        val slider=SeekBar(a).apply{max=99;progress=prefs.getInt("volume",40)-1}
        box.addView(slider)
        fun adjust(value:Int){
            vol.text="音量 $value%（相對於系統鬧鐘音量）"
            prefs.edit().putInt("volume",value).apply()
            preview?.setVolume(value/100f,value/100f)
        }
        adjust(slider.progress+1)
        slider.setOnSeekBarChangeListener(object:SeekBar.OnSeekBarChangeListener{
            override fun onProgressChanged(v:SeekBar,p:Int,user:Boolean)=adjust(p+1)
            override fun onStartTrackingTouch(v:SeekBar){}
            override fun onStopTrackingTouch(v:SeekBar){}
        })
        button("試聽 15 秒 ／ 停止"){
            if(preview!=null) stopPreview() else try {
                val uri=prefs.getString("uri",null)?.let{Uri.parse(it)}?:RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM)
                val p=a.playRing(uri,slider.progress+1,false){stopPreview();note("無法播放此檔案")}
                preview=p
                p.setOnCompletionListener{stopPreview()}
                box.postDelayed({if(preview===p)stopPreview()},15000)
            }catch(_:Exception){note("請重新選取音檔")}
        }
        button("停止正在播放的鬧鐘"){a.stopService(Intent(a,RingService::class.java));stopPreview()}
        val dialog=AlertDialog.Builder(a).setTitle("聲音喚醒").setView(ScrollView(a).apply{addView(box)})
            .setPositiveButton("套用",null).setOnDismissListener{stopPreview()}.show()
        dialog.getButton(AlertDialog.BUTTON_POSITIVE).setOnClickListener{
            stopPreview()
            if(on.isChecked){
                if(Build.VERSION.SDK_INT>=33 && a.checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS)!=0){
                    a.requestPermissions(arrayOf(android.Manifest.permission.POST_NOTIFICATIONS),816)
                    note("允許通知後請再按套用")
                    return@setOnClickListener
                }
                if(Build.VERSION.SDK_INT>=31 && !a.getSystemService(AlarmManager::class.java).canScheduleExactAlarms()){
                    a.startActivity(Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM,Uri.parse("package:"+a.packageName)))
                    note("允許鬧鐘後請返回按套用")
                    return@setOnClickListener
                }
                if(target>System.currentTimeMillis() && !a.planRing(target)){
                    note("無法排定，請檢查鬧鐘與通知權限")
                    return@setOnClickListener
                }
            }else a.planRing(0)
            prefs.edit().putBoolean("enabled",on.isChecked).apply()
            note(if(!on.isChecked)"已關閉聲音喚醒" else if(target>System.currentTimeMillis())"已套用至目前鬧鐘" else "請連接眼罩並儲存起床時間")
            dialog.dismiss()
        }
    }
}
