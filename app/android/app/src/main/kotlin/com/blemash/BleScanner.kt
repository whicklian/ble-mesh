package com.blemash

import android.annotation.SuppressLint
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothManager
import android.bluetooth.le.BluetoothLeScanner
import android.bluetooth.le.ScanCallback
import android.bluetooth.le.ScanFilter
import android.bluetooth.le.ScanResult
import android.bluetooth.le.ScanSettings
import android.content.Context
import android.os.Handler
import android.os.Looper
import android.util.Log

/**
 * Listens for BLE Manufacturer-Specific Advertising frames matching Company ID 0xFFFF
 * and protocol magic byte 0xA1, forwarding raw bytes + RSSI to Flutter.
 */
class BleScanner(
    private val context: Context,
    private val onPacketScanned: (bytes: ByteArray, rssi: Int, timestampMs: Long, isExtended: Boolean) -> Unit,
    private val onScanError: (errorCode: Int) -> Unit,
) {
    private val mainHandler = Handler(Looper.getMainLooper())
    private var scanCallback: ScanCallback? = null
    private var scanning = false

    private val bluetoothAdapter: BluetoothAdapter?
        get() = (context.getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager)?.adapter

    private val scanner: BluetoothLeScanner?
        get() = bluetoothAdapter?.bluetoothLeScanner

    @SuppressLint("MissingPermission")
    fun startScanning(dutyMode: Int): Result<Unit> {
        val adapter = bluetoothAdapter
            ?: return Result.failure(IllegalStateException("Bluetooth adapter unavailable"))
        if (!adapter.isEnabled) {
            return Result.failure(IllegalStateException("Bluetooth is turned off"))
        }
        val bleScanner = scanner
            ?: return Result.failure(IllegalStateException("BLE scanner unavailable"))

        stopScanning()

        val scanMode = when (dutyMode) {
            0 -> ScanSettings.SCAN_MODE_LOW_POWER
            1 -> ScanSettings.SCAN_MODE_BALANCED
            else -> ScanSettings.SCAN_MODE_LOW_LATENCY
        }

        val settingsBuilder = ScanSettings.Builder()
            .setScanMode(scanMode)
            .setReportDelay(0L)

        try {
            if (adapter.isLeExtendedAdvertisingSupported) {
                settingsBuilder.setLegacy(false)
                settingsBuilder.setPhy(ScanSettings.PHY_LE_ALL_SUPPORTED)
            }
        } catch (_: SecurityException) {
            // Fall back to default scan settings
        }

        val filter = ScanFilter.Builder()
            .setManufacturerData(
                BleProtocolConstants.COMPANY_ID,
                byteArrayOf(BleProtocolConstants.MAGIC_BYTE),
                byteArrayOf(0xFF.toByte()),
            )
            .build()

        val cb = object : ScanCallback() {
            override fun onScanResult(callbackType: Int, result: ScanResult) {
                dispatchResult(result)
            }

            override fun onBatchScanResults(results: MutableList<ScanResult>) {
                for (result in results) {
                    dispatchResult(result)
                }
            }

            override fun onScanFailed(errorCode: Int) {
                Log.w(TAG, "BLE scan failed: code=$errorCode")
                scanning = false
                mainHandler.post { onScanError(errorCode) }
            }
        }

        scanCallback = cb
        return try {
            bleScanner.startScan(listOf(filter), settingsBuilder.build(), cb)
            scanning = true
            Result.success(Unit)
        } catch (e: SecurityException) {
            scanCallback = null
            scanning = false
            Result.failure(e)
        }
    }

    private fun dispatchResult(result: ScanResult) {
        val data = result.scanRecord?.getManufacturerSpecificData(BleProtocolConstants.COMPANY_ID)
            ?: return
        if (data.isEmpty() || data[0] != BleProtocolConstants.MAGIC_BYTE) {
            return
        }
        val isExtended = !result.isLegacy || data.size > BleProtocolConstants.LEGACY_MAX_MANUFACTURER_BYTES
        val ts = System.currentTimeMillis()
        mainHandler.post {
            onPacketScanned(data, result.rssi, ts, isExtended)
        }
    }

    @SuppressLint("MissingPermission")
    fun stopScanning() {
        val bleScanner = scanner
        val cb = scanCallback
        if (bleScanner != null && cb != null) {
            try {
                bleScanner.stopScan(cb)
            } catch (_: Exception) {
            }
        }
        scanCallback = null
        scanning = false
    }

    fun isScanning(): Boolean = scanning

    companion object {
        private const val TAG = "BleScanner"
    }
}
