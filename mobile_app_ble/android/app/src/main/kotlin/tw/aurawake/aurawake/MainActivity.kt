package tw.aurawake.aurawake

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val sound by lazy { SoundPanel(this) }
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == 815) {
            if (resultCode == RESULT_OK) data?.data?.let { sound.importFile(it) }
            return
        }
        super.onActivityResult(requestCode,resultCode,data)
    }
    override fun onPause() {
        sound.stopPreview()
        super.onPause()
    }
    private var ble: MaskBluetooth? = null
    private var pendingPermission: MethodChannel.Result? = null
    private val required: Array<String> get() =
        if (Build.VERSION.SDK_INT >= 31) arrayOf(
            Manifest.permission.BLUETOOTH_SCAN, Manifest.permission.BLUETOOTH_CONNECT
        ) else arrayOf(Manifest.permission.ACCESS_FINE_LOCATION)

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        val channel = MethodChannel(engine.dartExecutor.binaryMessenger, "aurawake/device")
        val link = MaskBluetooth(this, channel)
        ble = link
        val prefs = getSharedPreferences("mask", MODE_PRIVATE)
        channel.setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "soundSettings" -> {
                        sound.show((call.arguments as String).toLong()*1000)
                        result.success(null)
                    }
                    "soundSchedule" -> {
                        val at = (call.arguments as Number).toLong()*1000
                        if (at == 0L || ringPrefs().getBoolean("enabled",false)) {
                            if (!planRing(at)) {
                                sound.note("手機鈴聲未排定，請檢查通知與鬧鐘權限")
                                result.error("alarm","燈光已儲存，但手機鈴聲未排定",null)
                                return@setMethodCallHandler
                            }
                        }
                        result.success(null)
                    }
                    "load" -> result.success(prefs.getString("choices", null))
                    "store" -> {
                        prefs.edit().putString("choices", call.arguments as String).apply()
                        result.success(null)
                    }
                    "permission" -> when {
                        required.all { checkSelfPermission(it) == PackageManager.PERMISSION_GRANTED } -> result.success(true)
                        call.arguments != true || pendingPermission != null -> result.success(false)
                        else -> {
                            pendingPermission = result
                            requestPermissions(required, 317)
                        }
                    }
                    "settings" -> {
                        val intent = when (call.arguments) {
                            "bluetooth" -> Intent(Settings.ACTION_BLUETOOTH_SETTINGS)
                            "location" -> Intent(Settings.ACTION_LOCATION_SOURCE_SETTINGS)
                            else -> Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName"))
                        }
                        startActivity(intent)
                        result.success(null)
                    }
                    "scan" -> { link.scan(); result.success(null) }
                    "stopScan" -> { link.stopScan(); result.success(null) }
                    "connect" -> { link.connect(call.arguments as String); result.success(null) }
                    "disconnect" -> { link.close(); result.success(null) }
                    "write" -> link.write(call.arguments as String, result)
                    else -> result.notImplemented()
                }
            } catch (_: SecurityException) {
                result.error("access","請允許藍牙權限",null)
            } catch (e: IllegalStateException) {
                result.error("radio",e.message,null)
            } catch (_: Exception) {
                result.error("ble","藍牙操作失敗，請重新連線",null)
            }
        }
    }

    override fun onRequestPermissionsResult(code: Int, permissions: Array<out String>, grants: IntArray) {
        super.onRequestPermissionsResult(code, permissions, grants)
        if (code == 317) {
            pendingPermission?.success(required.all { checkSelfPermission(it) == PackageManager.PERMISSION_GRANTED })
            pendingPermission = null
        }
    }

    override fun cleanUpFlutterEngine(engine: FlutterEngine) {
        ble?.close()
        ble = null
        super.cleanUpFlutterEngine(engine)
    }
}
