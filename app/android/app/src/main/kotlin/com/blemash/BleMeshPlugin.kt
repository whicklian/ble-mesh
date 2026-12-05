package com.blemash

import android.Manifest
import android.annotation.SuppressLint
import android.app.Activity
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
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
    PluginRegistry.RequestPermissionsResultListener,
    PluginRegistry.ActivityResultListener {

    private lateinit var context: Context
    private lateinit var methodChannel: MethodChannel
    private lateinit var eventChannel: EventChannel
    private var eventSink: EventChannel.EventSink? = null
    private var activity: Activity? = null
    private var activityBinding: ActivityPluginBinding? = null
    private var pendingPermissionResult: MethodChannel.Result? = null
    private var pendingBluetoothEnableResult: MethodChannel.Result? = null
    private var btReceiverRegistered = false

    private lateinit var advertiser: BleAdvertiser
    private lateinit var scanner: BleScanner

    private val bluetoothStateReceiver = object : BroadcastReceiver() {
        override fun onReceive(ctx: Context?, intent: Intent?) {
            if (intent?.action == BluetoothAdapter.ACTION_STATE_CHANGED) {
                val state = intent.getIntExtra(BluetoothAdapter.EXTRA_STATE, BluetoothAdapter.ERROR)
                if (state == BluetoothAdapter.STATE_ON || state == BluetoothAdapter.STATE_OFF) {
                    eventSink?.success(
                        mapOf(
                            "type" to "bluetoothState",
                            "enabled" to (state == BluetoothAdapter.STATE_ON),
                        )
                    )
                }
            }
        }
    }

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
        unregisterBluetoothReceiver()
        advertiser.stopAdvertising()
        scanner.stopScanning()
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        activity = binding.activity
        activityBinding = binding
        binding.addRequestPermissionsResultListener(this)
        binding.addActivityResultListener(this)
    }

    override fun onDetachedFromActivityForConfigChanges() {
        activityBinding?.removeRequestPermissionsResultListener(this)
        activityBinding?.removeActivityResultListener(this)
        activity = null
        activityBinding = null
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) {
        onAttachedToActivity(binding)
    }

    override fun onDetachedFromActivity() {
        activityBinding?.removeRequestPermissionsResultListener(this)
        activityBinding?.removeActivityResultListener(this)
        activity = null
        activityBinding = null
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        eventSink = events
        registerBluetoothReceiver()
    }

    override fun onCancel(arguments: Any?) {
        eventSink = null
        unregisterBluetoothReceiver()
    }

    private fun registerBluetoothReceiver() {
        if (btReceiverRegistered) return
        val filter = IntentFilter(BluetoothAdapter.ACTION_STATE_CHANGED)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            context.registerReceiver(bluetoothStateReceiver, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            context.registerReceiver(bluetoothStateReceiver, filter)
        }
        btReceiverRegistered = true
    }

    private fun unregisterBluetoothReceiver() {
        if (!btReceiverRegistered) return
        try {
            context.unregisterReceiver(bluetoothStateReceiver)
        } catch (_: Exception) {
        }
        btReceiverRegistered = false
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getCapabilities" -> result.success(buildCapabilities())
            "checkPermissions" -> result.success(hasAllBlePermissions())
            "requestPermissions" -> requestBlePermissions(result)
            "requestEnableBluetooth" -> requestEnableBluetooth(result)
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
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE && !hasAllBlePermissions()) {
                    result.error(
                        "MISSING_PERMISSIONS",
                        "Grant Bluetooth permissions before starting Foreground Service on Android 14+",
                        null,
                    )
                    return
                }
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

    @SuppressLint("MissingPermission")
    private fun requestEnableBluetooth(result: MethodChannel.Result) {
        val adapter = (context.getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager)?.adapter
        if (adapter == null) {
            result.error("NO_ADAPTER", "Bluetooth adapter unavailable", null)
            return
        }
        if (adapter.isEnabled) {
            result.success(true)
            return
        }
        val act = activity
        if (act == null) {
            result.error("NO_ACTIVITY", "Cannot open Bluetooth dialog without an attached Activity", null)
            return
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
            context.checkSelfPermission(Manifest.permission.BLUETOOTH_CONNECT) != PackageManager.PERMISSION_GRANTED
        ) {
            result.error("MISSING_PERMISSIONS", "BLUETOOTH_CONNECT permission required first", null)
            return
        }
        pendingBluetoothEnableResult = result
        try {
            act.startActivityForResult(
                Intent(BluetoothAdapter.ACTION_REQUEST_ENABLE),
                ENABLE_BT_REQUEST_CODE,
            )
        } catch (e: SecurityException) {
            pendingBluetoothEnableResult = null
            result.error("SECURITY_ERROR", e.message, null)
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

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != ENABLE_BT_REQUEST_CODE) return false
        pendingBluetoothEnableResult?.success(resultCode == Activity.RESULT_OK)
        pendingBluetoothEnableResult = null
        return true
    }

    companion object {
        const val METHOD_CHANNEL = "com.blemash/ble_mesh/methods"
        const val EVENT_CHANNEL = "com.blemash/ble_mesh/events"
        private const val PERMISSION_REQUEST_CODE = 4108
        private const val ENABLE_BT_REQUEST_CODE = 4109
    }
}
