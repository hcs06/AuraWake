package tw.aurawake.aurawake

import android.Manifest
import android.app.*
import android.content.*
import android.media.*
import android.net.Uri
import android.os.*
import android.provider.*
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import java.io.File
import java.util.UUID

class SoundPanel(private val a: Activity, private val channel: MethodChannel) {
    private var preview: MediaPlayer? = null
    private var picker: MethodChannel.Result? = null

    fun stopPreview() {
        if (preview == null) return
        preview?.release()
        preview = null
        channel.invokeMethod("stopped",null)
    }

    private fun snapshot(s: AlarmStore) = JSONObject(s.data.toString()).apply {
        put("ringing", RingService.active)
        put("notifications",s.notifications)
        put("exact",s.exact)
        put("bluetooth",if (Build.VERSION.SDK_INT >= 31)
            a.checkSelfPermission(Manifest.permission.BLUETOOTH_SCAN)==0 &&
                a.checkSelfPermission(Manifest.permission.BLUETOOTH_CONNECT)==0
            else a.checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION)==0)
    }.toString()

    fun detach() {
        RingService.onChanged = null
        channel.setMethodCallHandler(null)
        stopPreview()
    }

    fun attach() {
        RingService.onChanged = { channel.invokeMethod("ringChanged", null) }
        channel.setMethodCallHandler { call, result ->
            try {
                if (call.method == "previewVolume") {
                    val gain = (call.arguments as Int).coerceIn(1, 100) / 100f
                    preview?.setVolume(gain, gain)
                    result.success(null)
                    return@setMethodCallHandler
                }
                val s = AlarmStore(a)
                val obj = JSONObject(call.arguments as? String ?: "{}")
                val id = obj.optString("id")
                when (call.method) {
                    "read" -> s.refresh()
                    "update" -> s.update(obj)
                    "later", "dismiss" -> {
                        if (RingService.active != null) {
                            a.startService(Intent(a,RingService::class.java).setAction(call.method))
                        }
                    }
                    "remove" -> { s.alarms.remove(id); s.plan() }
                    "settings" -> {
                        obj.keys().forEach { s.settings.put(it,obj.get(it)) }
                        s.save()
                    }
                    "authorize" -> {
                        val pkg = Uri.parse("package:"+a.packageName)
                        when {
                            id=="notifications" && Build.VERSION.SDK_INT>=33 &&
                                a.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS)!=0 &&
                                (!a.ringPrefs().getBoolean("asked",false) ||
                                    a.shouldShowRequestPermissionRationale(Manifest.permission.POST_NOTIFICATIONS)) -> {
                                a.ringPrefs().edit().putBoolean("asked",true).apply()
                                a.requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS),816)
                            }
                            id=="exact" && Build.VERSION.SDK_INT>=31 ->
                                a.startActivity(Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM,pkg))
                            else -> a.startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS,pkg))
                        }
                    }
                    "import" -> {
                        check(picker == null) { "正在匯入音樂" }
                        a.startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type="audio/mpeg"
                        },815)
                        picker = result
                        return@setMethodCallHandler
                    }
                    "rename" -> {
                        s.tracks.getJSONObject(id).put("name",obj.getString("name"))
                        s.save()
                    }
                    "delete" -> {
                        stopPreview()
                        require(s.tracks.has(id))
                        val file = File(a.trackUri(id).path!!)
                        check(!file.exists() || file.delete()) { "無法移除音樂" }
                        s.tracks.remove(id)
                        for (row in s.rows()) if (row.optString("track")==id) row.put("track","")
                        if (s.settings.optString("track")==id) s.settings.put("track","")
                        s.save()
                    }
                    "preview" -> {
                        stopPreview()
                        val p = a.playRing(a.trackUri(id),obj.optInt("volume",70),false) {
                            stopPreview()
                            channel.invokeMethod("error","無法播放這首鈴聲")
                        }
                        preview = p
                        p.setOnCompletionListener { if (preview===p) stopPreview() }
                        Handler(Looper.getMainLooper()).postDelayed({ if (preview===p) stopPreview() },15000)
                    }
                    "stop" -> stopPreview()
                    else -> { result.notImplemented(); return@setMethodCallHandler }
                }
                result.success(snapshot(s))
            } catch (e: Exception) {
                result.error("clock", if (e is IllegalStateException) e.message else "操作失敗，請檢查音樂檔案或系統權限",null)
            }
        }
    }

    fun importFile(uri: Uri?) {
        val reply = picker ?: return
        picker = null
        if (uri == null) { reply.success(null); return }
        Thread {
            val id = UUID.randomUUID().toString()
            val file = File(a.filesDir,"$id.mp3")
            try {
                val resolver = a.contentResolver
                val title = resolver.query(uri,arrayOf(OpenableColumns.DISPLAY_NAME),null,null,null)?.use {
                    if (it.moveToFirst()) it.getString(0) else null
                } ?: "我的音樂.mp3"
                require(title.endsWith(".mp3",true))
                requireNotNull(resolver.openInputStream(uri)).use { input ->
                    file.outputStream().use { out ->
                        val buf = ByteArray(65536)
                        var total = 0
                        while (true) {
                            val n = input.read(buf)
                            if (n < 0) break
                            total += n
                            check(total <= 100*1024*1024) { "請選擇小於 100 MB 的 MP3" }
                            out.write(buf,0,n)
                        }
                    }
                }
                val meta = MediaMetadataRetriever()
                val duration = try {
                    meta.setDataSource(file.path)
                    require(meta.extractMetadata(MediaMetadataRetriever.METADATA_KEY_MIMETYPE)=="audio/mpeg")
                    meta.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)!!.toLong()
                } finally { meta.release() }
                require(duration > 0)
                a.runOnUiThread {
                    val store = AlarmStore(a)
                    store.tracks.put(id,JSONObject().put("name",title).put("ms",duration))
                    store.save()
                    reply.success(snapshot(store))
                }
            } catch (e: Exception) {
                file.delete()
                a.runOnUiThread { reply.error("import",if (e is IllegalStateException) e.message
                    else "無法匯入，請選擇有效的 MP3 檔案",null) }
            }
        }.start()
    }
}
