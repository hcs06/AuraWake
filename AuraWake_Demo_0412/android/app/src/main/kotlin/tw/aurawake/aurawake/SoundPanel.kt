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
                            type="*/*"
                            putExtra(Intent.EXTRA_MIME_TYPES,arrayOf("audio/mpeg","video/mp4","audio/mp4"))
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

    fun importFile(uri: Uri?, confirmed: Boolean) {
        val reply = picker ?: return
        picker = null
        if (!confirmed) { reply.success(null); return }
        if (uri == null) {
            reply.error("import","選檔器未回傳檔案，請改從手機的下載資料夾選取",null)
            return
        }
        Thread {
            val id = UUID.randomUUID().toString()
            var file = File(a.filesDir,"$id.mp3")
            var stage = "讀取檔案"
            try {
                val resolver = a.contentResolver
                val name = runCatching { resolver.query(uri,arrayOf(OpenableColumns.DISPLAY_NAME),null,null,null)?.use {
                    if (it.moveToFirst()) it.getString(0) else null
                } }.getOrNull()?.trim().orEmpty()
                val ext = when (val suffix = name.substringAfterLast('.', "").lowercase()) {
                    "mp3","mp4" -> suffix
                    else -> when (resolver.getType(uri)?.lowercase()) {
                        "audio/mpeg","audio/mp3" -> "mp3"
                        "audio/mp4","video/mp4" -> "mp4"
                        else -> throw IllegalArgumentException("請選擇 MP3 或有音軌的 MP4")
                    }
                }
                val title = if (name.endsWith(".$ext",true)) name else
                    name.ifBlank { "我的音樂" } + ".$ext"
                file = File(a.filesDir,"$id.$ext")
                requireNotNull(resolver.openInputStream(uri)).use { input ->
                    stage = "複製音檔，請確認檔案已下載且空間足夠"
                    file.outputStream().use { out ->
                        val buf = ByteArray(65536)
                        var total = 0
                        while (true) {
                            val n = input.read(buf)
                            if (n < 0) break
                            total += n
                            require(total <= 100*1024*1024) { "請選擇不超過 100 MB 的 MP3 或 MP4" }
                            out.write(buf,0,n)
                        }
                    }
                }
                require(file.length() > 0) { "音檔是空的，請重新下載" }
                stage = "辨識音軌，請確認檔案完整且未加密"
                val extractor = MediaExtractor()
                val duration = try {
                    // 用本機副本的檔案描述符檢查真正音軌，不依賴容器標籤或時長。
                    file.inputStream().use { extractor.setDataSource(it.fd) }
                    val audio = (0 until extractor.trackCount)
                        .map { extractor.getTrackFormat(it) }
                        .firstOrNull { it.getString(MediaFormat.KEY_MIME)?.startsWith("audio/") == true }
                        ?: throw IllegalArgumentException("找不到音軌，請選擇有聲音的檔案")
                    runCatching { audio.getLong(MediaFormat.KEY_DURATION) / 1000L }
                        .getOrDefault(0L).coerceAtLeast(0L)
                } finally { extractor.release() }
                a.runOnUiThread {
                    try {
                        val store = AlarmStore(a)
                        store.tracks.put(id,JSONObject().put("name",title).put("ms",duration))
                        val response = JSONObject(snapshot(store)).put("importedId",id).toString()
                        store.save()
                        reply.success(response)
                    } catch (e: Exception) {
                        android.util.Log.w("AuraImport","save: ${e.javaClass.simpleName}")
                        reply.error("import","鈴聲清單儲存失敗，請確認手機空間",null)
                    }
                }
            } catch (e: Exception) {
                file.delete()
                android.util.Log.w("AuraImport","$stage: ${e.javaClass.simpleName}")
                val message = when (e) {
                    is SecurityException -> "沒有讀取權限，請重新選取本機音檔"
                    is java.io.FileNotFoundException -> "無法開啟檔案，請先下載到手機"
                    is IllegalArgumentException -> e.message?.takeIf { it.startsWith("請選擇") ||
                        it.startsWith("音檔是空") || it.startsWith("找不到音軌") } ?: "無法$stage"
                    else -> "無法$stage"
                }
                a.runOnUiThread { reply.error("import",message,null) }
            }
        }.start()
    }
}
