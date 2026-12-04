package com.blemash

import android.annotation.SuppressLint
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothManager
import android.bluetooth.le.AdvertiseCallback
import android.bluetooth.le.AdvertiseData
import android.bluetooth.le.AdvertiseSettings
import android.bluetooth.le.AdvertisingSet
import android.bluetooth.le.AdvertisingSetCallback
import android.bluetooth.le.AdvertisingSetParameters
import android.bluetooth.le.BluetoothLeAdvertiser
import android.content.Context
import android.os.Handler
import android.os.Looper
import android.util.Log

/**
 * Transmits BLE Manufacturer-Specific Advertising Data (Company ID 0xFFFF, Magic 0xA1).
 * Automatically uses Legacy Advertising for <= 27-byte frames (including Phase 1 16-byte HELLO)
 * and BLE 5.0 Extended Advertising (up to 251 bytes) when hardware supports it.
 */
class BleAdvertiser(
    private val context: Context,
    private val onStateChanged: (active: Boolean, isExtended: Boolean, error: String?) -> Unit,
) {
    private val mainHandler = Handler(Looper.getMainLooper())
    private var legacyCallback: AdvertiseCallback? = null
    private var extendedCallback: AdvertisingSetCallback? = null
    private var activeExtendedSet: AdvertisingSet? = null

    private val bluetoothAdapter: BluetoothAdapter?
        get() = (context.getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager)?.adapter

    private val advertiser: BluetoothLeAdvertiser?
        get() = bluetoothAdapter?.bluetoothLeAdvertiser

    fun isExtendedSupported(): Boolean {
        val adapter = bluetoothAdapter ?: return false
        return try {
            adapter.isLeExtendedAdvertisingSupported
        } catch (_: SecurityException) {
            false
        }
    }

    fun maxDataLength(): Int {
        val adapter = bluetoothAdapter ?: return BleProtocolConstants.LEGACY_MAX_MANUFACTURER_BYTES
        return try {
            if (adapter.isLeExtendedAdvertisingSupported) {
                minOf(adapter.leMaximumAdvertisingDataLength, BleProtocolConstants.MAX_PACKET_BYTES)
            } else {
                BleProtocolConstants.LEGACY_MAX_MANUFACTURER_BYTES
            }
        } catch (_: SecurityException) {
            BleProtocolConstants.LEGACY_MAX_MANUFACTURER_BYTES
        }
    }

    @SuppressLint("MissingPermission")
    fun startAdvertising(payload: ByteArray, dutyMode: Int): Result<Boolean> {
        val adapter = bluetoothAdapter
            ?: return Result.failure(IllegalStateException("Bluetooth adapter unavailable"))
        if (!adapter.isEnabled) {
            return Result.failure(IllegalStateException("Bluetooth is turned off"))
        }
        val bleAdv = advertiser
            ?: return Result.failure(IllegalStateException("BLE peripheral advertising not supported"))

        if (payload.isEmpty() || payload[0] != BleProtocolConstants.MAGIC_BYTE) {
            return Result.failure(IllegalArgumentException("Payload must begin with magic byte 0xA1"))
        }

        stopAdvertising()

        return if (payload.size <= BleProtocolConstants.LEGACY_MAX_MANUFACTURER_BYTES) {
            startLegacy(bleAdv, payload, dutyMode)
        } else {
            if (!isExtendedSupported()) {
                return Result.failure(
                    UnsupportedOperationException(
                        "Payload size ${payload.size}B exceeds 27B legacy cap and BLE 5 extended advertising is unsupported"
                    )
                )
            }
            startExtended(bleAdv, payload, dutyMode)
        }
    }

    @SuppressLint("MissingPermission")
    private fun startLegacy(
        bleAdv: BluetoothLeAdvertiser,
        payload: ByteArray,
        dutyMode: Int,
    ): Result<Boolean> {
        val advMode = when (dutyMode) {
            0 -> AdvertiseSettings.ADVERTISE_MODE_LOW_POWER
            1 -> AdvertiseSettings.ADVERTISE_MODE_BALANCED
            else -> AdvertiseSettings.ADVERTISE_MODE_LOW_LATENCY
        }
        val txPower = when (dutyMode) {
            0 -> AdvertiseSettings.ADVERTISE_TX_POWER_LOW
            1 -> AdvertiseSettings.ADVERTISE_TX_POWER_MEDIUM
            else -> AdvertiseSettings.ADVERTISE_TX_POWER_HIGH
        }
        val settings = AdvertiseSettings.Builder()
            .setAdvertiseMode(advMode)
            .setTxPowerLevel(txPower)
            .setConnectable(false)
            .setTimeout(0)
            .build()

        val data = AdvertiseData.Builder()
            .setIncludeDeviceName(false)
            .setIncludeTxPowerLevel(false)
            .addManufacturerData(BleProtocolConstants.COMPANY_ID, payload)
            .build()

        val cb = object : AdvertiseCallback() {
            override fun onStartSuccess(settingsInEffect: AdvertiseSettings?) {
                mainHandler.post { onStateChanged(true, false, null) }
            }

            override fun onStartFailure(errorCode: Int) {
                Log.w(TAG, "Legacy advertising failed: code=$errorCode")
                mainHandler.post { onStateChanged(false, false, "ADVERTISE_ERROR_$errorCode") }
            }
        }
        legacyCallback = cb
        return try {
            bleAdv.startAdvertising(settings, data, cb)
            Result.success(false)
        } catch (e: SecurityException) {
            legacyCallback = null
            Result.failure(e)
        }
    }

    @SuppressLint("MissingPermission")
    private fun startExtended(
        bleAdv: BluetoothLeAdvertiser,
        payload: ByteArray,
        dutyMode: Int,
    ): Result<Boolean> {
        // Interval in 0.625ms units: 160 = 100ms, 400 = 250ms, 1600 = 1000ms
        val interval = when (dutyMode) {
            0 -> 1600
            1 -> 400
            2 -> 200
            else -> 160
        }
        val txPower = when (dutyMode) {
            0 -> AdvertisingSetParameters.TX_POWER_LOW
            1 -> AdvertisingSetParameters.TX_POWER_MEDIUM
            2 -> AdvertisingSetParameters.TX_POWER_HIGH
            else -> AdvertisingSetParameters.TX_POWER_MAX
        }

        val params = AdvertisingSetParameters.Builder()
            .setLegacyMode(false)
            .setConnectable(false)
            .setScannable(false)
            .setInterval(interval)
            .setTxPowerLevel(txPower)
            .build()

        val data = AdvertiseData.Builder()
            .setIncludeDeviceName(false)
            .setIncludeTxPowerLevel(false)
            .addManufacturerData(BleProtocolConstants.COMPANY_ID, payload)
            .build()

        val cb = object : AdvertisingSetCallback() {
            override fun onAdvertisingSetStarted(
                advertisingSet: AdvertisingSet?,
                txPower: Int,
                status: Int,
            ) {
                activeExtendedSet = advertisingSet
                if (status == ADVERTISE_SUCCESS) {
                    mainHandler.post { onStateChanged(true, true, null) }
                } else {
                    mainHandler.post { onStateChanged(false, true, "EXT_ADV_ERROR_$status") }
                }
            }

            override fun onAdvertisingSetStopped(advertisingSet: AdvertisingSet?) {
                activeExtendedSet = null
                mainHandler.post { onStateChanged(false, true, null) }
            }
        }

        extendedCallback = cb
        return try {
            bleAdv.startAdvertisingSet(params, data, null, null, null, cb)
            Result.success(true)
        } catch (e: SecurityException) {
            extendedCallback = null
            Result.failure(e)
        }
    }

    @SuppressLint("MissingPermission")
    fun stopAdvertising() {
        val bleAdv = advertiser ?: return
        legacyCallback?.let { cb ->
            try {
                bleAdv.stopAdvertising(cb)
            } catch (_: Exception) {
            }
            legacyCallback = null
        }
        extendedCallback?.let { cb ->
            try {
                bleAdv.stopAdvertisingSet(cb)
            } catch (_: Exception) {
            }
            extendedCallback = null
            activeExtendedSet = null
        }
    }

    companion object {
        private const val TAG = "BleAdvertiser"
    }
}
