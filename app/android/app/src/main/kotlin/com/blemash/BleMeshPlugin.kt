package com.blemash

import android.Manifest
import android.app.Activity
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothManager
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry

/**
 * Shared BLE protocol constants aligned with packages/protocol/packet.schema.json.
 */
object BleProtocolConstants {
    const val COMPANY_ID: Int = 0xFFFF
    const val MAGIC_BYTE: Byte = 0xA1.toByte()
    const val RAW_BEACON_LENGTH: Int = 16
    const val LEGACY_MAX_MANUFACTURER_BYTES: Int = 27
    const val MAX_PACKET_BYTES: Int = 251
}

/**
 * Flutter MethodChannel and EventChannel entry point for Android BLE Mesh operations.
 */
class BleMeshPlugin :
    FlutterPlugin,
    MethodChannel.MethodCallHandler,
    EventChannel.StreamHandler,
    ActivityAware,
    PluginRegistry.RequestPermissionsResultListener {

    private lateinit var context: Context
    private lateinit var methodChannel: MethodChannel
    private lateinit var eventChannel: EventChannel
    private var eventSink: EventChannel.EventSink? = null
    private var activity: Activity? = null
    private var activityBinding: ActivityPluginBinding? = null
    private var pendingPermissionResult: MethodChannel.Result? = null

    private lateinit var advertiser: BleAdvertiser
    private lateinit var scanner: BleScanner

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext

        advertiser = BleAdvertiser(context) { active, isExtended, error ->
            eventSink?.success(
                mapOf(
                    "type" to "advertisingState",
                    "active" to active,
                    "isExtended" to isExtended,
                    "error" to error,
                )
            )
        }

        scanner = BleScanner(
            context = context,
            onPacketScanned = { bytes, rssi, timestampMs, isExtended ->
                eventSink?.success(
                    mapOf(
                        "type" to "packetScanned",
                        "bytes" to bytes,
                        "rssi" to rssi,
                        "timestampMs" to timestampMs,
                        "isExtended" to isExtended,
                    )
                )
            },
            onScanError = { errorCode ->
                eventSink?.success(
                    mapOf(
                        "type" to "error",
                        "code" to "SCAN_ERROR_$errorCode",
                        "message" to "BLE scan failed with code $errorCode",
                    )
                )
            },
        )

        methodChannel = MethodChannel(binding.binaryMessenger, METHOD_CHANNEL)
        methodChannel.setMethodCallHandler(this)

        eventChannel = EventChannel(binding.binaryMessenger, EVENT_CHANNEL)
        eventChannel.setStreamHandler(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        methodChannel.setMethodCallHandler(null)
        eventChannel.setStreamHandler(null)
        advertiser.stopAdvertising()
        scanner.stopScanning()
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        activity = binding.activity
        activityBinding = binding
        binding.addRequestPermissionsResultListener(this)
    }

    override fun onDetachedFromActivityForConfigChanges() {
        activityBinding?.removeRequestPermissionsResultListener(this)
        activity = null
        activityBinding = null
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) {
        onAttachedToActivity(binding)
    }

    override fun onDetachedFromActivity() {
        activityBinding?.removeRequestPermissionsResultListener(this)
        activity = null
        activityBinding = null
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        eventSink = events
    }

    override fun onCancel(arguments: Any?) {
        eventSink = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getCapabilities" -> result.success(buildCapabilities())
            "checkPermissions" -> result.success(hasAllBlePermissions())
            "requestPermissions" -> requestBlePermissions(result)
            "startAdvertising" -> {
                val payload = call.argument<ByteArray>("payload")
                val dutyMode = call.argument<Int>("dutyMode") ?: 1
                if (payload == null) {
                    result.error("INVALID_ARGS", "Missing payload bytes", null)
                    return
                }
                advertiser.startAdvertising(payload, dutyMode).fold(
                    onSuccess = { isExt -> result.success(mapOf("started" to true, "isExtended" to isExt)) },
                    onFailure = { err -> result.error("ADVERTISE_FAILED", err.message, null) },
                )
            }
            "stopAdvertising" -> {
                advertiser.stopAdvertising()
                result.success(true)
            }
            "startScanning" -> {
                val dutyMode = call.argument<Int>("dutyMode") ?: 1
                scanner.startScanning(dutyMode).fold(
                    onSuccess = { result.success(true) },
                    onFailure = { err -> result.error("SCAN_FAILED", err.message, null) },
                )
            }
            "stopScanning" -> {
                scanner.stopScanning()
                result.success(true)
            }
            "startForegroundService" -> {
                val title = call.argument<String>("title") ?: "AetherMesh Relay Active"
                val body = call.argument<String>("body") ?: "Zero-knowledge BLE mesh relay running"
                ForegroundService.start(context, title, body)
                result.success(true)
            }
            "updateForegroundNotification" -> {
                val title = call.argument<String>("title") ?: "AetherMesh Relay Active"
                val body = call.argument<String>("body") ?: "Relaying mesh frames"
                ForegroundService.update(context, title, body)
                result.success(true)
            }
            "stopForegroundService" -> {
                ForegroundService.stop(context)
                result.success(true)
            }
            else -> result.notImplemented()
        }
    }

    private fun buildCapabilities(): Map<String, Any> {
        val bleSupported = context.packageManager.hasSystemFeature(PackageManager.FEATURE_BLUETOOTH_LE)
        val adapter: BluetoothAdapter? =
            (context.getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager)?.adapter
        val bluetoothEnabled = adapter?.isEnabled ?: false
        return mapOf(
            "bleSupported" to bleSupported,
            "extendedAdvertisingSupported" to (bleSupported && advertiser.isExtendedSupported()),
            "maxAdvertisingDataLength" to advertiser.maxDataLength(),
            "bluetoothEnabled" to bluetoothEnabled,
            "hasPermissions" to hasAllBlePermissions(),
            "isSimulated" to false,
        )
    }

    private fun requiredPermissions(): Array<String> {
        val perms = mutableListOf<String>()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            perms.add(Manifest.permission.BLUETOOTH_SCAN)
            perms.add(Manifest.permission.BLUETOOTH_ADVERTISE)
            perms.add(Manifest.permission.BLUETOOTH_CONNECT)
        } else {
            perms.add(Manifest.permission.ACCESS_FINE_LOCATION)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            perms.add(Manifest.permission.POST_NOTIFICATIONS)
        }
        return perms.toTypedArray()
    }

    private fun hasAllBlePermissions(): Boolean {
        return requiredPermissions().all {
            context.checkSelfPermission(it) == PackageManager.PERMISSION_GRANTED
        }
    }

    private fun requestBlePermissions(result: MethodChannel.Result) {
        if (hasAllBlePermissions()) {
            result.success(true)
            return
        }
        val act = activity
        if (act == null) {
            result.error("NO_ACTIVITY", "Cannot request permissions without an attached Activity", null)
            return
        }
        pendingPermissionResult = result
        act.requestPermissions(requiredPermissions(), PERMISSION_REQUEST_CODE)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ): Boolean {
        if (requestCode != PERMISSION_REQUEST_CODE) return false
        val granted = grantResults.isNotEmpty() && grantResults.all { it == PackageManager.PERMISSION_GRANTED }
        pendingPermissionResult?.success(granted)
        pendingPermissionResult = null
        return true
    }

    companion object {
        const val METHOD_CHANNEL = "com.blemash/ble_mesh/methods"
        const val EVENT_CHANNEL = "com.blemash/ble_mesh/events"
        private const val PERMISSION_REQUEST_CODE = 4108
    }
}
