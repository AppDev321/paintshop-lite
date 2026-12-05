package com.cuzzytech.paintshop

import android.Manifest
import android.app.Activity
import android.app.PendingIntent
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothSocket
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.hardware.usb.UsbConstants
import android.hardware.usb.UsbDevice
import android.hardware.usb.UsbEndpoint
import android.hardware.usb.UsbInterface
import android.hardware.usb.UsbManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import io.flutter.plugin.common.MethodChannel
import java.util.UUID

/** On-demand raw ESC/POS transport. No scanner, persistent connection or polling. */
@Suppress("DEPRECATION")
class ThermalPrinterChannel(private val activity: Activity, messenger: io.flutter.plugin.common.BinaryMessenger) {
    private val channel = MethodChannel(messenger, "paintshop_lite/thermal_printer")
    private val handler = Handler(Looper.getMainLooper())
    private val bluetooth get() = activity.getSystemService(BluetoothManager::class.java)?.adapter
    private val usb get() = activity.getSystemService(UsbManager::class.java)
    private var pendingList: MethodChannel.Result? = null
    private var pendingPrint: MethodChannel.Result? = null
    private var cancelPermission: (() -> Unit)? = null
    @Volatile private var socket: BluetoothSocket? = null
    @Volatile private var disposed = false
    private val spp = UUID.fromString("00001101-0000-1000-8000-00805F9B34FB")
    private val permissionRequest = 7415

    init {
        channel.setMethodCallHandler { call, result ->
            if (disposed || pendingPrint != null || pendingList != null) {
                result.error("BUSY", "Printer ka kaam jari hai.", null)
            } else try {
                when (call.method) {
                    "list" -> {
                        if (call.argument<Boolean>("requestBluetooth") == true &&
                            bluetooth != null && !hasBluetoothPermission()) {
                            pendingList = result
                            try {
                                activity.requestPermissions(arrayOf(Manifest.permission.BLUETOOTH_CONNECT), permissionRequest)
                            } catch (e: Exception) {
                                pendingList = null
                                throw e
                            }
                        } else result.success(devices())
                    }
                    "print" -> {
                        val id = call.argument<String>("id")
                        val bytes = call.argument<ByteArray>("bytes")
                        if (id == null || bytes == null || bytes.isEmpty() || bytes.size > 256 * 1024) {
                            result.error("INVALID_PRINT", "Receipt ka size ya printer durust nahi.", null)
                        } else startPrint(id, bytes, call.argument<Boolean>("automatic") == true, result)
                    }
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                if (pendingPrint === result) finish("Printer se rabta nahi hua.")
                else result.error("PRINTER_FAILED", "Printer check karein.", null)
            }
        }
    }

    private fun hasBluetoothPermission() = Build.VERSION.SDK_INT < Build.VERSION_CODES.S ||
        activity.checkSelfPermission(Manifest.permission.BLUETOOTH_CONNECT) == PackageManager.PERMISSION_GRANTED

    private fun printerEndpoint(device: UsbDevice): Pair<UsbInterface, UsbEndpoint>? {
        for (i in 0 until device.interfaceCount) {
            val intf = device.getInterface(i)
            if (intf.interfaceClass != UsbConstants.USB_CLASS_PRINTER) continue
            for (j in 0 until intf.endpointCount) {
                val ep = intf.getEndpoint(j)
                if (ep.type == UsbConstants.USB_ENDPOINT_XFER_BULK &&
                    ep.direction == UsbConstants.USB_DIR_OUT) return intf to ep
            }
        }
        return null
    }

    // Device path is intentionally exact: never silently select a different
    // USB device with the same VID/PID after detach or reconnect.
    private fun usbId(device: UsbDevice) =
        "usb:${device.vendorId}:${device.productId}:${device.deviceName}"

    private fun devices(): List<Map<String, String>> {
        val list = mutableListOf<Map<String, String>>()
        if (hasBluetoothPermission()) {
            val adapter = bluetooth
            if (adapter != null && adapter.isEnabled) {
                adapter.bondedDevices.sortedBy { it.name ?: it.address }.forEach { device ->
                    if (device.type != android.bluetooth.BluetoothDevice.DEVICE_TYPE_LE) {
                        list.add(mapOf("url" to "bt:${device.address}",
                            "name" to "Bluetooth: ${device.name ?: device.address}"))
                    }
                }
            }
        }
        usb?.deviceList?.values?.forEach { device ->
            if (printerEndpoint(device) != null) {
                list.add(mapOf("url" to usbId(device),
                    "name" to "USB: ${device.productName ?: "${device.vendorId}:${device.productId}"}"))
            }
        }
        return list
    }

    fun onRequestPermissionsResult(requestCode: Int) {
        if (requestCode != permissionRequest) return
        val result = pendingList ?: return
        pendingList = null
        try { result.success(devices()) }
        catch (e: Exception) { result.error("PRINTER_FAILED", "Printer list load nahi hui.", null) }
    }

    private fun startPrint(id: String, bytes: ByteArray, automatic: Boolean, result: MethodChannel.Result) {
        pendingPrint = result
        if (id.startsWith("bt:")) {
            if (!hasBluetoothPermission()) {
                finish("Bluetooth permission dein aur printer dobara select karein.")
                return
            }
            val adapter = bluetooth
            val device = if (adapter?.isEnabled == true)
                adapter.bondedDevices.firstOrNull { "bt:${it.address}" == id } else null
            if (device == null) {
                finish("Bluetooth on karein aur saved printer pair karein.")
                return
            }
            val connection = device.createRfcommSocketToServiceRecord(spp)
            socket = connection
            val timeout = Runnable { try { connection.close() } catch (_: Exception) {} }
            handler.postDelayed(timeout, 15000)
            Thread {
                var error: String? = null
                try {
                    connection.connect()
                    connection.outputStream.write(bytes)
                    connection.outputStream.flush()
                } catch (e: Exception) {
                    error = "Bluetooth print nahi hua. Printer check karein."
                } finally {
                    try { connection.close() } catch (_: Exception) {}
                    handler.post {
                        handler.removeCallbacks(timeout)
                        socket = null
                        finish(error)
                    }
                }
            }.start()
            return
        }
        val manager = usb
        val device = manager?.deviceList?.values?.firstOrNull {
            usbId(it) == id && printerEndpoint(it) != null
        }
        if (manager == null || device == null) {
            finish("USB printer nahi mila. OTG check karein aur dobara select karein.")
            return
        }
        if (manager.hasPermission(device)) {
            writeUsb(manager, device, bytes)
        } else if (automatic) {
            finish("USB printer ki permission ke liye pehle Test Print karein.")
        } else {
            requestUsb(manager, device, bytes)
        }
    }

    private fun requestUsb(manager: UsbManager, device: UsbDevice, bytes: ByteArray) {
        val action = activity.packageName + ".USB_PRINT." + UUID.randomUUID()
        var registered = false
        var intent: PendingIntent? = null
        lateinit var receiver: BroadcastReceiver
        val timeout = Runnable {
            cancelPermission?.invoke()
            finish("USB permission nahi mili. Dobara koshish karein.")
        }
        receiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context, data: Intent) {
                if (data.action != action) return
                cancelPermission?.invoke()
                if (manager.hasPermission(device)) writeUsb(manager, device, bytes)
                else finish("USB permission nahi mili.")
            }
        }
        cancelPermission = {
            handler.removeCallbacks(timeout)
            if (registered) {
                try { activity.unregisterReceiver(receiver) } catch (_: Exception) {}
                registered = false
            }
            intent?.cancel()
            cancelPermission = null
        }
        try {
            if (Build.VERSION.SDK_INT >= 33) {
                activity.registerReceiver(receiver, IntentFilter(action), Context.RECEIVER_NOT_EXPORTED)
            } else activity.registerReceiver(receiver, IntentFilter(action))
            registered = true
            val request = PendingIntent.getBroadcast(activity, 0,
                Intent(action).setPackage(activity.packageName), PendingIntent.FLAG_IMMUTABLE)
            intent = request
            handler.postDelayed(timeout, 30000)
            manager.requestPermission(device, request)
        } catch (e: Exception) {
            cancelPermission?.invoke()
            finish("USB permission nahi mili.")
        }
    }

    private fun writeUsb(manager: UsbManager, device: UsbDevice, bytes: ByteArray) {
        Thread {
            var error: String? = null
            try {
                val (intf, endpoint) = printerEndpoint(device)
                    ?: throw IllegalStateException("No printer endpoint")
                val connection = manager.openDevice(device)
                    ?: throw IllegalStateException("USB unavailable")
                try {
                    check(connection.claimInterface(intf, true))
                    try {
                        val deadline = SystemClock.elapsedRealtime() + 15000
                        var offset = 0
                        while (offset < bytes.size) {
                            val remaining = deadline - SystemClock.elapsedRealtime()
                            check(!disposed && remaining > 0)
                            val count = minOf(4096, bytes.size - offset)
                            val timeout = minOf(2000L, remaining).toInt()
                            val written = connection.bulkTransfer(endpoint, bytes, offset, count, timeout)
                            check(written in 1..count)
                            offset += written
                        }
                    } finally { connection.releaseInterface(intf) }
                } finally { connection.close() }
            } catch (e: Exception) {
                error = "USB print nahi hua. Printer check karein."
            }
            handler.post { finish(error) }
        }.start()
    }

    private fun finish(error: String?) {
        val result = pendingPrint ?: return
        pendingPrint = null
        if (error == null) result.success(true)
        else result.error("PRINT_FAILED", error, null)
    }

    fun dispose() {
        disposed = true
        channel.setMethodCallHandler(null)
        cancelPermission?.invoke()
        try { socket?.close() } catch (_: Exception) {}
        pendingList?.error("CLOSED", "Printer settings band ho gayi.", null)
        pendingList = null
        finish("Printer connection band ho gaya.")
    }
}
