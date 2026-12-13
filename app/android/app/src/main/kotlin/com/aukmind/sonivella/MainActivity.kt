package com.aukmind.sonivella

import android.app.UiModeManager
import android.content.Context
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.os.Build
import android.media.AudioAttributes
import android.media.AudioDeviceInfo
import android.media.AudioManager
import android.hardware.usb.UsbDevice
import android.media.midi.MidiDeviceInfo
import android.media.midi.MidiManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "piano/device").setMethodCallHandler { call, result ->
            when (call.method) {
                "info" -> result.success(info())
                "midiHardware" -> result.success(midiHardware(call.arguments as? String))
                else -> result.notImplemented()
            }
        }
    }

    // QNN's HTP backend needs Hexagon V68 or later: Snapdragon 888 (SM8350) and the 7, 6 and 4 series after it.
    private fun qualcommNpu(): Boolean {
        if (!Build.SUPPORTED_64_BIT_ABIS.contains("arm64-v8a") || Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return false
        val maker = Build.SOC_MANUFACTURER
        if (!maker.equals("QTI", ignoreCase = true) && !maker.equals("Qualcomm", ignoreCase = true)) return false
        val m = Regex("^SM(\\d)(\\d{3})").find(Build.SOC_MODEL) ?: return false
        val tier = m.groupValues[1].toInt()
        val number = m.groupValues[2].toInt()
        return when (tier) {
            8 -> number >= 350
            7 -> number >= 325
            6 -> number >= 450
            4 -> number >= 450
            else -> false
        }
    }

    // The plugin's id is MidiDeviceInfo.id, with "#port=N" for multi-port devices. Android has no USB port path.
    private fun midiHardware(id: String?): String? {
        if (id == null || !packageManager.hasSystemFeature(PackageManager.FEATURE_MIDI)) return null
        val midi = getSystemService(Context.MIDI_SERVICE) as? MidiManager ?: return null
        val base = id.substringBefore("#port=")
        @Suppress("DEPRECATION")
        val info = midi.devices.firstOrNull { it.id.toString() == base } ?: return null
        @Suppress("DEPRECATION")
        val usb = info.properties.getParcelable<UsbDevice>(MidiDeviceInfo.PROPERTY_USB_DEVICE) ?: return null
        val serial = info.properties.getString(MidiDeviceInfo.PROPERTY_SERIAL_NUMBER)
        val type = "usb:%04x:%04x".format(usb.vendorId, usb.productId)
        return if (serial.isNullOrBlank()) type else "$type#$serial"
    }

    private fun info(): Map<String, Any> {
        val uiMode = getSystemService(Context.UI_MODE_SERVICE) as UiModeManager
        val tv = uiMode.currentModeType == Configuration.UI_MODE_TYPE_TELEVISION ||
            packageManager.hasSystemFeature(PackageManager.FEATURE_LEANBACK)
        val metrics = resources.displayMetrics
        val audio = getSystemService(Context.AUDIO_SERVICE) as AudioManager
        val outputs = audio.getDevices(AudioManager.GET_DEVICES_OUTPUTS)
        val headphones = outputs.any {
            it.type == AudioDeviceInfo.TYPE_WIRED_HEADPHONES ||
                it.type == AudioDeviceInfo.TYPE_WIRED_HEADSET ||
                it.type == AudioDeviceInfo.TYPE_USB_HEADSET
        }
        val bluetooth = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            val media = AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA).build()
            audio.getAudioDevicesForAttributes(media).any {
                it.type == AudioDeviceInfo.TYPE_BLUETOOTH_A2DP ||
                    it.type == AudioDeviceInfo.TYPE_BLUETOOTH_SCO ||
                    it.type == AudioDeviceInfo.TYPE_HEARING_AID ||
                    it.type == AudioDeviceInfo.TYPE_BLE_HEADSET ||
                    it.type == AudioDeviceInfo.TYPE_BLE_SPEAKER
            }
        } else {
            // SCO and hearing aids show up whenever connected, not only when media plays through them.
            outputs.any {
                it.type == AudioDeviceInfo.TYPE_BLUETOOTH_A2DP ||
                    it.type == AudioDeviceInfo.TYPE_BLE_HEADSET ||
                    it.type == AudioDeviceInfo.TYPE_BLE_SPEAKER
            }
        }
        val dpi = metrics.densityDpi.toFloat()
        val xdpi = if (tv || metrics.xdpi <= 0f || kotlin.math.abs(metrics.xdpi - dpi) > dpi * 0.25f) dpi else metrics.xdpi
        return mapOf(
            "tv" to tv,
            "touch" to packageManager.hasSystemFeature(PackageManager.FEATURE_TOUCHSCREEN),
            "microphone" to packageManager.hasSystemFeature(PackageManager.FEATURE_MICROPHONE),
            "xdpi" to xdpi.toDouble(),
            "density" to metrics.density.toDouble(),
            "headphones" to headphones,
            "bluetoothAudio" to bluetooth,
            "qualcommNpu" to qualcommNpu(),
        )
    }
}
