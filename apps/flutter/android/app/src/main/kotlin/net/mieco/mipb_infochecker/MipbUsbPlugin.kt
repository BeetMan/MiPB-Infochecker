package net.mieco.mipb_infochecker

import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.hardware.usb.UsbConstants
import android.hardware.usb.UsbDevice
import android.hardware.usb.UsbDeviceConnection
import android.hardware.usb.UsbEndpoint
import android.hardware.usb.UsbInterface
import android.hardware.usb.UsbManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.util.Log
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Android USB HID 桥接。
 *
 * Android 上 hidapi 用不了（需要 libusb / root），所以由这里用 [UsbManager] 打开充电宝的
 * HID 接口：读中断端点拿到输入报告，写输出报告（Dart 侧再喂给 Rust 协议核心）。
 *
 * MethodChannel `net.mieco.mipb/usb`：
 * - `listDevices` → 候选设备列表（按厂商 ID 与 HID 接口筛选）
 * - `requestPermission(name)` → 申请 USB 权限（弹窗结束后返回）
 * - `open(name)` → 打开设备、声明接口、启动读线程
 * - `write(hex)` → 发送一个输出报告
 * - `close()` → 停止读线程并释放接口
 *
 * EventChannel `net.mieco.mipb/usb/events`：
 * - `{type: "report", hex}` 收到一个输入报告
 * - `{type: "error", message}` 读写失败
 * - `{type: "detached", message}` 设备拔出
 */
class MipbUsbPlugin : FlutterPlugin, MethodChannel.MethodCallHandler, EventChannel.StreamHandler {

    private companion object {
        const val TAG = "MipbUsb"
        const val ACTION_PERMISSION = "net.mieco.mipb.USB_PERMISSION"
        const val REPORT_SIZE = 64
        const val READ_TIMEOUT_MS = 200
        const val WRITE_TIMEOUT_MS = 1000

        /** 小米 / 沁恒 CH340 */
        val VENDOR_IDS = setOf(0x2717, 0x1A86)

        /** HID SET_REPORT：bmRequestType / bRequest / wValue(输出报告, reportId 0) */
        const val SET_REPORT_REQUEST_TYPE = 0x21
        const val SET_REPORT_REQUEST = 0x09
        const val SET_REPORT_VALUE = 0x0200
    }

    private var context: Context? = null
    private var methodChannel: MethodChannel? = null
    private var eventChannel: EventChannel? = null
    private var eventSink: EventChannel.EventSink? = null
    private val mainHandler = Handler(Looper.getMainLooper())

    private var usbManager: UsbManager? = null
    private var connection: UsbDeviceConnection? = null
    private var claimedInterface: UsbInterface? = null
    private var inEndpoint: UsbEndpoint? = null
    private var outEndpoint: UsbEndpoint? = null
    private var readerThread: Thread? = null
    private val reading = AtomicBoolean(false)

    /** 记住上次写成功的方式，避免每次都试错 */
    private var writeMode: String? = null

    private val pendingPermissions = ConcurrentHashMap<String, MutableList<MethodChannel.Result>>()

    private val receiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            when (intent.action) {
                ACTION_PERMISSION -> {
                    val device = intent.device() ?: return
                    val granted = intent.getBooleanExtra(UsbManager.EXTRA_PERMISSION_GRANTED, false)
                    Log.i(TAG, "权限结果 ${device.deviceName}: $granted")
                    pendingPermissions.remove(device.deviceName)?.forEach { pending ->
                        pending.success(granted)
                    }
                }
                UsbManager.ACTION_USB_DEVICE_DETACHED -> {
                    val device = intent.device() ?: return
                    if (device.deviceName == currentDeviceName) {
                        emit(mapOf("type" to "detached", "message" to "USB 设备已拔出"))
                        closeInternal(notify = false)
                    }
                }
            }
        }
    }

    private var currentDeviceName: String? = null

    // ------------------------------------------------------------------------
    // FlutterPlugin
    // ------------------------------------------------------------------------

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        usbManager = binding.applicationContext.getSystemService(Context.USB_SERVICE) as UsbManager
        methodChannel = MethodChannel(binding.binaryMessenger, "net.mieco.mipb/usb").also {
            it.setMethodCallHandler(this)
        }
        eventChannel = EventChannel(binding.binaryMessenger, "net.mieco.mipb/usb/events").also {
            it.setStreamHandler(this)
        }

        val filter = IntentFilter().apply {
            addAction(ACTION_PERMISSION)
            addAction(UsbManager.ACTION_USB_DEVICE_DETACHED)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            binding.applicationContext.registerReceiver(receiver, filter, Context.RECEIVER_EXPORTED)
        } else {
            binding.applicationContext.registerReceiver(receiver, filter)
        }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        closeInternal(notify = false)
        try {
            binding.applicationContext.unregisterReceiver(receiver)
        } catch (_: IllegalArgumentException) {
            // 未注册
        }
        methodChannel?.setMethodCallHandler(null)
        eventChannel?.setStreamHandler(null)
        methodChannel = null
        eventChannel = null
        context = null
        usbManager = null
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        eventSink = events
    }

    override fun onCancel(arguments: Any?) {
        eventSink = null
    }

    // ------------------------------------------------------------------------
    // MethodChannel
    // ------------------------------------------------------------------------

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "listDevices" -> result.success(listDevices())
                "requestPermission" -> {
                    val name = call.argument<String>("name")
                    val prompt = call.argument<Boolean>("prompt") ?: true
                    if (name == null) {
                        result.error("bad_args", "缺少设备名", null)
                    } else {
                        requestPermission(name, result, prompt)
                    }
                }
                "open" -> {
                    val name = call.argument<String>("name")
                    if (name == null) {
                        result.error("bad_args", "缺少设备名", null)
                    } else {
                        result.success(open(name))
                    }
                }
                "write" -> {
                    val hex = call.argument<String>("hex")
                    if (hex == null) {
                        result.error("bad_args", "缺少帧内容", null)
                    } else {
                        result.success(write(hex))
                    }
                }
                "close" -> {
                    closeInternal(notify = false)
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        } catch (error: Exception) {
            Log.e(TAG, "方法 ${call.method} 失败", error)
            result.error("usb_error", error.message ?: error.toString(), null)
        }
    }

    // ------------------------------------------------------------------------
    // 设备枚举 / 权限
    // ------------------------------------------------------------------------

    private fun listDevices(): List<Map<String, Any?>> {
        val manager = usbManager ?: return emptyList()
        return manager.deviceList.values.mapNotNull { device ->
            val hid = findHidInterface(device) ?: return@mapNotNull null
            if (device.vendorId !in VENDOR_IDS) return@mapNotNull null
            mapOf(
                "name" to device.deviceName,
                "path" to device.deviceName,
                "vendorId" to device.vendorId,
                "productId" to device.productId,
                "productName" to (device.productName ?: "USB 设备"),
                "manufacturerName" to device.manufacturerName,
                "interfaceNumber" to hid.id,
                "interfaceCount" to device.interfaceCount,
                "permission" to manager.hasPermission(device),
                "serialNumber" to serialNumberOrNull(manager, device),
            )
        }
    }

    private fun serialNumberOrNull(manager: UsbManager, device: UsbDevice): String? {
        if (!manager.hasPermission(device)) return null
        return try {
            device.serialNumber
        } catch (_: SecurityException) {
            null
        }
    }

    private fun requestPermission(name: String, result: MethodChannel.Result, prompt: Boolean = true) {
        val manager = usbManager ?: return result.error("no_usb", "系统没有 USB 服务", null)
        val device = manager.deviceList[name]
            ?: return result.error("not_found", "设备已不存在：$name", null)
        if (manager.hasPermission(device)) {
            pendingPermissions.remove(name)?.forEach { pending -> pending.success(true) }
            return result.success(true)
        }
        if (!prompt) {
            return result.success(false)
        }
        val queued = pendingPermissions[name]
        if (queued != null) {
            queued.add(result)
            return
        }
        pendingPermissions[name] = mutableListOf(result)
        val intent = Intent(ACTION_PERMISSION).apply { setPackage(context?.packageName) }
        val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            PendingIntent.FLAG_MUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        } else {
            PendingIntent.FLAG_UPDATE_CURRENT
        }
        val pendingIntent = PendingIntent.getBroadcast(context, name.hashCode(), intent, flags)
        manager.requestPermission(device, pendingIntent)
    }

    // ------------------------------------------------------------------------
    // 打开 / 关闭
    // ------------------------------------------------------------------------

    private fun open(name: String): Map<String, Any?> {
        val manager = usbManager ?: throw IllegalStateException("系统没有 USB 服务")
        val device = manager.deviceList[name] ?: throw IllegalStateException("设备已不存在：$name")
        if (!manager.hasPermission(device)) throw IllegalStateException("尚未授予 USB 权限")

        closeInternal(notify = false)

        val hid = findHidInterface(device) ?: throw IllegalStateException("设备没有可用的 HID 接口")
        val conn = manager.openDevice(device) ?: throw IllegalStateException("打开 USB 设备失败")
        if (!conn.claimInterface(hid, true)) {
            conn.close()
            throw IllegalStateException("声明 HID 接口失败（可能被其他应用占用）")
        }

        var inEp: UsbEndpoint? = null
        var outEp: UsbEndpoint? = null
        for (i in 0 until hid.endpointCount) {
            val endpoint = hid.getEndpoint(i)
            if (endpoint.type != UsbConstants.USB_ENDPOINT_XFER_INT) continue
            if (endpoint.direction == UsbConstants.USB_DIR_IN && inEp == null) inEp = endpoint
            if (endpoint.direction == UsbConstants.USB_DIR_OUT && outEp == null) outEp = endpoint
        }
        if (inEp == null) {
            conn.releaseInterface(hid)
            conn.close()
            throw IllegalStateException("HID 接口没有中断输入端点")
        }

        connection = conn
        claimedInterface = hid
        inEndpoint = inEp
        outEndpoint = outEp
        currentDeviceName = name
        writeMode = null
        startReader(conn, inEp)

        Log.i(
            TAG,
            "已打开 $name：接口 ${hid.id}，IN 端点 ${inEp.address}，OUT 端点 ${outEp?.address ?: "无"}",
        )
        return mapOf(
            "name" to name,
            "vendorId" to device.vendorId,
            "productId" to device.productId,
            "productName" to (device.productName ?: "USB 设备"),
            "interfaceNumber" to hid.id,
            "inEndpoint" to inEp.address,
            "outEndpoint" to outEp?.address,
        )
    }

    private fun closeInternal(notify: Boolean) {
        reading.set(false)
        readerThread?.let { thread ->
            try {
                thread.join(500)
            } catch (_: InterruptedException) {
                Thread.currentThread().interrupt()
            }
        }
        readerThread = null

        val conn = connection
        val iface = claimedInterface
        connection = null
        claimedInterface = null
        inEndpoint = null
        outEndpoint = null
        currentDeviceName = null
        if (conn != null) {
            try {
                if (iface != null) conn.releaseInterface(iface)
            } catch (_: Exception) {
                // 设备可能已拔出
            }
            try {
                conn.close()
            } catch (_: Exception) {
                // 忽略
            }
        }
        if (notify) emit(mapOf("type" to "error", "message" to "连接已关闭"))
    }

    // ------------------------------------------------------------------------
    // 读写
    // ------------------------------------------------------------------------

    private fun startReader(conn: UsbDeviceConnection, endpoint: UsbEndpoint) {
        reading.set(true)
        readerThread = Thread({
            val buffer = ByteArray(REPORT_SIZE)
            var failures = 0
            while (reading.get()) {
                val read = try {
                    conn.bulkTransfer(endpoint, buffer, buffer.size, READ_TIMEOUT_MS)
                } catch (error: Exception) {
                    Log.e(TAG, "读取异常", error)
                    -2
                }
                when {
                    read > 0 -> {
                        failures = 0
                        emit(mapOf("type" to "report", "hex" to toHex(buffer, read)))
                    }
                    read == -1 -> {
                        // 超时，继续等
                    }
                    else -> {
                        failures++
                        if (failures >= 3) {
                            emit(mapOf("type" to "error", "message" to "读取输入报告失败（错误码 $read）"))
                            reading.set(false)
                        }
                    }
                }
            }
        }, "mipb-usb-reader").also { it.isDaemon = true }.also { it.start() }
    }

    private fun write(hex: String): Map<String, Any?> {
        val conn = connection ?: throw IllegalStateException("尚未打开设备")
        val iface = claimedInterface ?: throw IllegalStateException("尚未声明接口")
        val data = fromHex(hex)
        if (data.isEmpty()) throw IllegalArgumentException("帧内容为空")

        val attempts = buildList {
            val preferred = writeMode
            if (preferred != null) add(preferred)
            if (outEndpoint != null && preferred != "bulk") add("bulk")
            add("control")
            add("controlWithReportId")
        }.distinct()

        var lastError = -1
        for (mode in attempts) {
            val written = when (mode) {
                "bulk" -> {
                    val endpoint = outEndpoint ?: continue
                    conn.bulkTransfer(endpoint, data, data.size, WRITE_TIMEOUT_MS)
                }
                "control" -> conn.controlTransfer(
                    SET_REPORT_REQUEST_TYPE,
                    SET_REPORT_REQUEST,
                    SET_REPORT_VALUE,
                    iface.id,
                    data,
                    data.size,
                    WRITE_TIMEOUT_MS,
                )
                "controlWithReportId" -> {
                    val prefixed = ByteArray(data.size + 1)
                    prefixed[0] = 0x00
                    System.arraycopy(data, 0, prefixed, 1, data.size)
                    conn.controlTransfer(
                        SET_REPORT_REQUEST_TYPE,
                        SET_REPORT_REQUEST,
                        SET_REPORT_VALUE,
                        iface.id,
                        prefixed,
                        prefixed.size,
                        WRITE_TIMEOUT_MS,
                    )
                }
                else -> continue
            }
            val expected = expectedWriteLength(mode, data.size)
            if (written == expected) {
                if (writeMode != mode) {
                    Log.i(TAG, "写方式切换为 $mode（写入 $written 字节）")
                    writeMode = mode
                }
                return mapOf("written" to written, "mode" to mode, "expected" to expected)
            }
            lastError = written
        }
        throw IllegalStateException("发送失败（写入 $lastError 字节），已尝试：$attempts")
    }

    /** 普通报告必须写满 32 字节；前置 reportId 时必须写满 33 字节。 */
    private fun expectedWriteLength(mode: String, reportSize: Int): Int =
        if (mode == "controlWithReportId") reportSize + 1 else reportSize

    // ------------------------------------------------------------------------
    // 工具
    // ------------------------------------------------------------------------

    /** 找一个 HID 接口：排除键鼠这类 boot 设备（subclass 1） */
    private fun findHidInterface(device: UsbDevice): UsbInterface? {
        for (i in 0 until device.interfaceCount) {
            val candidate = device.getInterface(i)
            if (candidate.interfaceClass != UsbConstants.USB_CLASS_HID) continue
            if (candidate.interfaceSubclass == 1) continue
            return candidate
        }
        return null
    }

    private fun emit(payload: Map<String, Any?>) {
        mainHandler.post { eventSink?.success(payload) }
    }

    private fun Intent.device(): UsbDevice? =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            getParcelableExtra(UsbManager.EXTRA_DEVICE, UsbDevice::class.java)
        } else {
            @Suppress("DEPRECATION")
            getParcelableExtra(UsbManager.EXTRA_DEVICE)
        }

    private fun toHex(bytes: ByteArray, length: Int): String {
        val builder = StringBuilder(length * 2)
        for (i in 0 until length) {
            builder.append(Character.forDigit((bytes[i].toInt() shr 4) and 0x0f, 16))
            builder.append(Character.forDigit(bytes[i].toInt() and 0x0f, 16))
        }
        return builder.toString()
    }

    private fun fromHex(hex: String): ByteArray {
        val cleaned = hex.replace(" ", "").replace(":", "").replace("-", "")
        require(cleaned.length % 2 == 0) { "十六进制长度必须是偶数" }
        return ByteArray(cleaned.length / 2) { index ->
            val value = cleaned.substring(index * 2, index * 2 + 2).toInt(16)
            value.toByte()
        }
    }
}
