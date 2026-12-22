@file:Suppress("DEPRECATION", "MissingPermission")
package tw.aurawake.aurawake

import android.bluetooth.*
import android.bluetooth.le.*
import android.content.Context
import android.location.LocationManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.MethodChannel
import java.util.UUID

// All pending procedures and callbacks are serialized on the main looper.
// A callback belonging to an abandoned GATT session must never change the next session.
class MaskBluetooth(private val context: Context, private val channel: MethodChannel) {
    private val handler = Handler(Looper.getMainLooper())
    private val serviceId = UUID.fromString("7b8f0001-6f7a-4a20-9c4a-a7d231fa0001")
    private val commandId = UUID.fromString("7b8f0002-6f7a-4a20-9c4a-a7d231fa0001")
    private val stateId = UUID.fromString("7b8f0003-6f7a-4a20-9c4a-a7d231fa0001")
    private val cccd = UUID.fromString("00002902-0000-1000-8000-00805f9b34fb")
    private var scanner: BluetoothLeScanner? = null
    private var scanCallback: ScanCallback? = null
    private var gatt: BluetoothGatt? = null
    private var control: BluetoothGattCharacteristic? = null
    private var state: BluetoothGattCharacteristic? = null
    private var mtu = 23
    private var subscribed = false
    private var writing: MethodChannel.Result? = null
    private var sliderWrite = false
    private var reading = false
    private var queued: Pair<String,MethodChannel.Result>? = null
    private var timeout: Runnable? = null
    private val poll = Runnable { read() }
    private val endScan = Runnable {
        stopScan()
        channel.invokeMethod("scanEnd", null)
    }

    private fun adapter(): BluetoothAdapter {
        val bt = context.getSystemService(BluetoothManager::class.java)?.adapter
        checkNotNull(bt) { "這台裝置沒有藍牙，請使用展示模式" }
        check(bt.isEnabled) { "請先開啟藍牙" }
        return bt
    }

    fun scan() {
        stopScan()
        val radio = adapter()
        if (Build.VERSION.SDK_INT < 31) {
            val loc = context.getSystemService(LocationManager::class.java)
            val on = if (Build.VERSION.SDK_INT >= 28) loc.isLocationEnabled
                else loc.isProviderEnabled("gps") || loc.isProviderEnabled("network")
            check(on) { "搜尋眼罩前請開啟定位服務" }
        }
        val active = checkNotNull(radio.bluetoothLeScanner) { "無法啟動藍牙搜尋" }
        scanner = active
        val callback = object : ScanCallback() {
            override fun onScanResult(type: Int, result: ScanResult) {
                if (scanCallback !== this) return
                val record = result.scanRecord ?: return
                val matches = record.serviceUuids?.any { it.uuid == serviceId } == true
                if (record.deviceName == "AuraWake-C3" || matches) {
                    channel.invokeMethod("found", result.device.address)
                }
            }
            override fun onScanFailed(code: Int) {
                if (scanCallback !== this) return
                stopScan()
                channel.invokeMethod("scanError", "搜尋失敗（$code），請稍後重試")
            }
        }
        scanCallback = callback
        active.startScan(null, ScanSettings.Builder().setScanMode(ScanSettings.SCAN_MODE_LOW_LATENCY).build(), callback)
        handler.postDelayed(endScan, 10000)
    }

    fun stopScan() {
        handler.removeCallbacks(endScan)
        scanCallback?.let { runCatching { scanner?.stopScan(it) } }
        scanCallback = null
        scanner = null
    }

    private fun arm(ms: Long = 5500) {
        disarm()
        timeout = Runnable { fail("眼罩沒有回應，請重新連線") }.also { handler.postDelayed(it, ms) }
    }
    private fun disarm() {
        timeout?.let { handler.removeCallbacks(it) }
        timeout = null
    }
    fun close() {
        stopScan()
        disarm()
        handler.removeCallbacks(poll)
        val old = gatt
        gatt = null
        runCatching { old?.disconnect() }
        runCatching { old?.close() }
        control = null
        state = null
        reading = false
        mtu = 23
        subscribed = false
        val pending = writing ?: queued?.second
        queued = null
        writing = null
        pending?.error("closed", "眼罩已中斷連線", null)
    }
    private fun fail(message: String) {
        close()
        channel.invokeMethod("lost", message)
    }
    private fun dispatch(g: BluetoothGatt, action: () -> Unit) {
        handler.post {
            if (gatt === g) {
                try { action() } catch (_: Exception) { fail("藍牙連線中斷") }
            }
        }
    }
    fun connect(address: String) {
        close()
        val device = adapter().getRemoteDevice(address)
        gatt = checkNotNull(device.connectGatt(context, false, callbacks, BluetoothDevice.TRANSPORT_LE)) {
            "無法建立連線"
        }
        arm(14000)
    }

    // The firmware allows reads as well as notifications. At small MTUs avoid
    // truncated notification JSON and use complete GATT reads instead.
    private fun subscribe(g: BluetoothGatt) {
        val s = state ?: return
        val descriptor = s.getDescriptor(cccd)
        // C3 的完整 JSON 可能超過 182 bytes；MTU185不足時直接使用完整GATT讀取。
        if (mtu >= 247 && descriptor != null && g.setCharacteristicNotification(s, true)) {
            val ok = if (Build.VERSION.SDK_INT >= 33)
                g.writeDescriptor(descriptor, BluetoothGattDescriptor.ENABLE_NOTIFICATION_VALUE) == 0
            else {
                descriptor.value = BluetoothGattDescriptor.ENABLE_NOTIFICATION_VALUE
                g.writeDescriptor(descriptor)
            }
            if (ok) { arm(); return }
        }
        read()
    }
    private fun scheduleRead(delay: Long) {
        handler.removeCallbacks(poll)
        handler.postDelayed(poll, delay)
    }
    private fun read() {
        val g = gatt ?: return
        val s = state ?: return
        if (reading || writing != null) return
        reading = true
        arm()
        if (!runCatching { g.readCharacteristic(s) }.getOrDefault(false)) fail("讀取眼罩狀態失敗")
    }
    private fun onData(g: BluetoothGatt, bytes: ByteArray, fromRead: Boolean, status: Int = 0) {
        val raw = bytes.toString(Charsets.UTF_8)
        dispatch(g) {
            if (fromRead) {
                reading = false
                disarm()
                if (status != 0) { fail("讀取眼罩失敗（$status）"); return@dispatch }
            }
            if (raw.startsWith("{") && raw.endsWith("}")) {
                channel.invokeMethod("state", raw)
            } else if (fromRead) {
                fail("狀態封包不完整，請確認韌體")
                return@dispatch
            } else {
                subscribed = false
                // 不能每收到截斷通知就把800ms讀取計時往後推。
                // C3約每750ms通知一次，這樣會導致永遠讀不到完整狀態。
                if (!reading && writing == null) {
                    handler.removeCallbacks(poll)
                    read()
                }
                return@dispatch
            }
            if (fromRead && queued != null) {
                val next = queued!!
                queued = null
                write(next.first, next.second)
            } else if (!reading && writing == null) {
                scheduleRead(if (subscribed) 2500 else 800)
            }
        }
    }

    fun write(text: String, result: MethodChannel.Result) {
        val g = gatt
        val c = control
        if (g == null || c == null || state == null) {
            result.error("closed","尚未連線",null); return
        }
        if (writing != null || queued != null) {
            result.error("busy","請等待上一項設定完成",null); return
        }
        if (reading) { queued = Pair(text,result); return }
        val bytes = text.toByteArray(Charsets.US_ASCII)
        if (bytes.size > mtu - 3) { result.error("size","指令過長",null); return }
        handler.removeCallbacks(poll)
        sliderWrite = text.startsWith("B:") || text.startsWith("E:") || text.startsWith("S:")
        writing = result
        arm()
        val sent = runCatching {
            val type = BluetoothGattCharacteristic.WRITE_TYPE_DEFAULT
            if (Build.VERSION.SDK_INT >= 33) g.writeCharacteristic(c, bytes, type) == 0
            else {
                c.writeType = type
                c.value = bytes
                g.writeCharacteristic(c)
            }
        }.getOrDefault(false)
        if (!sent) fail("無法傳送設定")
    }

    private val callbacks = object : BluetoothGattCallback() {
        override fun onConnectionStateChange(g: BluetoothGatt, status: Int, newState: Int) = dispatch(g) {
            if (status != 0 || newState == BluetoothProfile.STATE_DISCONNECTED) {
                fail("眼罩連線中斷")
            } else if (newState == BluetoothProfile.STATE_CONNECTED) {
                arm(10000)
                if (!g.discoverServices()) fail("無法讀取藍牙服務")
            }
        }
        override fun onServicesDiscovered(g: BluetoothGatt, status: Int) = dispatch(g) {
            val service = g.getService(serviceId)
            control = service?.getCharacteristic(commandId)
            state = service?.getCharacteristic(stateId)
            if (status != 0 || control == null || state == null) {
                fail("找不到 AuraWake 服務，請確認韌體")
            } else {
                arm()
                if (!g.requestMtu(247)) subscribe(g)
            }
        }
        override fun onMtuChanged(g: BluetoothGatt, size: Int, status: Int) = dispatch(g) {
            if (status == 0) mtu = size
            if (state != null && timeout != null && !reading && writing == null && !subscribed) subscribe(g)
        }
        override fun onDescriptorWrite(g: BluetoothGatt, d: BluetoothGattDescriptor, status: Int) = dispatch(g) {
            subscribed = status == BluetoothGatt.GATT_SUCCESS
            read()
        }
        override fun onCharacteristicRead(g: BluetoothGatt, c: BluetoothGattCharacteristic, value: ByteArray, status: Int) =
            onData(g, value, true, status)
        override fun onCharacteristicRead(g: BluetoothGatt, c: BluetoothGattCharacteristic, status: Int) =
            onData(g, c.value ?: byteArrayOf(), true, status)
        override fun onCharacteristicChanged(g: BluetoothGatt, c: BluetoothGattCharacteristic, value: ByteArray) =
            onData(g, value, false)
        override fun onCharacteristicChanged(g: BluetoothGatt, c: BluetoothGattCharacteristic) =
            onData(g, c.value ?: byteArrayOf(), false)
        override fun onCharacteristicWrite(g: BluetoothGatt, c: BluetoothGattCharacteristic, status: Int) = dispatch(g) {
            disarm()
            val pending = writing
            writing = null
            if (status == 0) pending?.success(null)
            else pending?.error("gatt","眼罩寫入失敗（$status）",null)
            scheduleRead(if (sliderWrite && !subscribed) 60 else 200)
        }
    }
}
