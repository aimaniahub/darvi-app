package com.example.mini_pos_inventory

import android.Manifest
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothSocket
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.OutputStream
import java.util.UUID

class MainActivity : FlutterActivity() {
    private val CHANNEL = "com.darvi.billing/bluetooth_printer"
    private val SPP_UUID = UUID.fromString("00001101-0000-1000-8000-00805F9B34FB")
    private val REQ_BLUETOOTH_PERMS = 4001

    private var bluetoothSocket: BluetoothSocket? = null
    private var outputStream: OutputStream? = null

    private fun hasBluetoothPermissions(): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val connectGranted = ContextCompat.checkSelfPermission(
                this,
                Manifest.permission.BLUETOOTH_CONNECT
            ) == PackageManager.PERMISSION_GRANTED
            val scanGranted = ContextCompat.checkSelfPermission(
                this,
                Manifest.permission.BLUETOOTH_SCAN
            ) == PackageManager.PERMISSION_GRANTED
            return connectGranted && scanGranted
        }
        return true
    }

    private fun requestBluetoothPermissions() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            ActivityCompat.requestPermissions(
                this,
                arrayOf(
                    Manifest.permission.BLUETOOTH_CONNECT,
                    Manifest.permission.BLUETOOTH_SCAN
                ),
                REQ_BLUETOOTH_PERMS
            )
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "getPairedDevices" -> {
                    if (!hasBluetoothPermissions()) {
                        requestBluetoothPermissions()
                        result.error(
                            "PERMISSION_REQUIRED",
                            "Please allow Bluetooth permissions and tap Scan again.",
                            null
                        )
                        return@setMethodCallHandler
                    }

                    try {
                        val adapter = BluetoothAdapter.getDefaultAdapter()
                        if (adapter == null || !adapter.isEnabled) {
                            result.error("BLUETOOTH_DISABLED", "Bluetooth is turned off or not available", null)
                            return@setMethodCallHandler
                        }

                        val paired = adapter.bondedDevices
                        val list = mutableListOf<Map<String, Any>>()
                        for (device in paired) {
                            list.add(
                                mapOf(
                                    "name" to (device.name ?: "Unknown"),
                                    "address" to device.address
                                )
                            )
                        }
                        result.success(list)
                    } catch (e: SecurityException) {
                        result.error("PERMISSION_REQUIRED", "Bluetooth permission denied: ${e.message}", null)
                    }
                }

                "connect" -> {
                    if (!hasBluetoothPermissions()) {
                        requestBluetoothPermissions()
                        result.error(
                            "PERMISSION_REQUIRED",
                            "Please allow Bluetooth permissions before connecting.",
                            null
                        )
                        return@setMethodCallHandler
                    }

                    val address = call.argument<String>("address")
                    if (address.isNullOrEmpty()) {
                        result.error("INVALID_ADDRESS", "MAC Address is required", null)
                        return@setMethodCallHandler
                    }

                    Thread {
                        try {
                            disconnectSocket()
                            val adapter = BluetoothAdapter.getDefaultAdapter()
                            if (adapter == null || !adapter.isEnabled) {
                                runOnUiThread {
                                    result.error("BLUETOOTH_DISABLED", "Bluetooth is turned off", null)
                                }
                                return@Thread
                            }
                            try {
                                adapter.cancelDiscovery()
                            } catch (_: SecurityException) {}

                            val device: BluetoothDevice = adapter.getRemoteDevice(address)
                            var socket: BluetoothSocket? = null
                            try {
                                socket = device.createRfcommSocketToServiceRecord(SPP_UUID)
                                socket.connect()
                            } catch (primaryErr: Exception) {
                                try {
                                    socket?.close()
                                } catch (_: Exception) {}
                                // Fallback for 58mm thermal printers (e.g. SSEZNIK2POS) requiring insecure SPP
                                socket = device.createInsecureRfcommSocketToServiceRecord(SPP_UUID)
                                socket.connect()
                            }

                            bluetoothSocket = socket
                            outputStream = socket?.outputStream

                            runOnUiThread {
                                result.success(true)
                            }
                        } catch (e: SecurityException) {
                            disconnectSocket()
                            runOnUiThread {
                                result.error("PERMISSION_REQUIRED", "Bluetooth permission denied: ${e.message}", null)
                            }
                        } catch (e: Exception) {
                            disconnectSocket()
                            runOnUiThread {
                                result.error("CONNECT_FAILED", "Failed to connect to $address: ${e.message}", null)
                            }
                        }
                    }.start()
                }

                "writeChunk" -> {
                    val bytes = call.argument<ByteArray>("bytes")
                    val stream = outputStream
                    if (bytes == null || stream == null) {
                        result.error("NOT_CONNECTED", "Printer is not connected or bytes empty", null)
                        return@setMethodCallHandler
                    }

                    Thread {
                        try {
                            stream.write(bytes)
                            stream.flush()
                            runOnUiThread {
                                result.success(true)
                            }
                        } catch (e: Exception) {
                            disconnectSocket()
                            runOnUiThread {
                                result.error("WRITE_FAILED", "Error writing to printer: ${e.message}", null)
                            }
                        }
                    }.start()
                }

                "disconnect" -> {
                    disconnectSocket()
                    result.success(true)
                }

                else -> result.notImplemented()
            }
        }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.darvi.billing/whatsapp_share")
            .setMethodCallHandler { call, result ->
                fun normalizePhone(raw: String): String {
                    val digits = raw.replace(Regex("[^0-9]"), "")
                    return when {
                        digits.length == 10 -> "91$digits"
                        digits.startsWith("0") && digits.length == 11 -> "91${digits.substring(1)}"
                        else -> digits
                    }
                }

                when (call.method) {
                    "openWhatsAppChat" -> {
                        val phoneRaw = call.argument<String>("phone") ?: ""
                        val text = call.argument<String>("text") ?: ""
                        val normalizedPhone = normalizePhone(phoneRaw)
                        if (normalizedPhone.isEmpty()) {
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        val waUri = Uri.parse(
                            "https://api.whatsapp.com/send?phone=$normalizedPhone&text=${Uri.encode(text)}"
                        )
                        val waPackages = listOf("com.whatsapp", "com.whatsapp.w4b")
                        var launched = false
                        for (pkg in waPackages) {
                            try {
                                packageManager.getPackageInfo(pkg, 0)
                                val intent = Intent(Intent.ACTION_VIEW, waUri).apply {
                                    setPackage(pkg)
                                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                }
                                startActivity(intent)
                                launched = true
                                break
                            } catch (_: Exception) {}
                        }
                        if (!launched) {
                            try {
                                val fallbackIntent = Intent(Intent.ACTION_VIEW, waUri).apply {
                                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                }
                                startActivity(fallbackIntent)
                                launched = true
                            } catch (_: Exception) {}
                        }
                        result.success(launched)
                    }

                    "sharePdfToWhatsApp" -> {
                        val filePath = call.argument<String>("filePath") ?: ""
                        val text = call.argument<String>("text") ?: ""
                        val phoneRaw = call.argument<String>("phone") ?: ""
                        val normalizedPhone = normalizePhone(phoneRaw)
                        try {
                            val srcFile = File(filePath)
                            if (!srcFile.exists()) {
                                result.success(false)
                                return@setMethodCallHandler
                            }
                            val shareDir = File(cacheDir, "share_plus").apply { mkdirs() }
                            val cachedFile = File(shareDir, srcFile.name)
                            srcFile.copyTo(cachedFile, overwrite = true)

                            val uri = FileProvider.getUriForFile(
                                this,
                                "${packageName}.flutter.share_provider",
                                cachedFile
                            )
                            val waPackages = listOf("com.whatsapp", "com.whatsapp.w4b")
                            var launched = false
                            for (pkg in waPackages) {
                                try {
                                    packageManager.getPackageInfo(pkg, 0)
                                    grantUriPermission(pkg, uri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
                                    val intent = Intent(Intent.ACTION_SEND).apply {
                                        type = "application/pdf"
                                        setPackage(pkg)
                                        putExtra(Intent.EXTRA_STREAM, uri)
                                        putExtra(Intent.EXTRA_TEXT, text)
                                        if (normalizedPhone.isNotEmpty()) {
                                            putExtra("jid", "$normalizedPhone@s.whatsapp.net")
                                        }
                                        clipData = android.content.ClipData.newRawUri("Receipt PDF", uri)
                                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
                                    }
                                    startActivity(intent)
                                    launched = true
                                    break
                                } catch (_: Exception) {}
                            }
                            result.success(launched)
                        } catch (_: Exception) {
                            result.success(false)
                        }
                    }

                    else -> result.notImplemented()
                }
            }
    }

    private fun disconnectSocket() {
        try {
            outputStream?.close()
        } catch (_: Exception) {}
        try {
            bluetoothSocket?.close()
        } catch (_: Exception) {}
        outputStream = null
        bluetoothSocket = null
    }

    override fun onDestroy() {
        disconnectSocket()
        super.onDestroy()
    }
}
