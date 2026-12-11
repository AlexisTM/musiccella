package com.aukmind.musiccella

import android.app.UiModeManager
import android.content.Context
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.media.AudioDeviceInfo
import android.media.AudioManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "piano/device").setMethodCallHandler { call, result ->
            when (call.method) {
                "info" -> result.success(info())
                else -> result.notImplemented()
            }
        }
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
        val bluetooth = outputs.any {
            it.type == AudioDeviceInfo.TYPE_BLUETOOTH_A2DP ||
                it.type == AudioDeviceInfo.TYPE_BLUETOOTH_SCO ||
                it.type == AudioDeviceInfo.TYPE_HEARING_AID ||
                it.type == AudioDeviceInfo.TYPE_BLE_HEADSET ||
                it.type == AudioDeviceInfo.TYPE_BLE_SPEAKER
        }
        return mapOf(
            "tv" to tv,
            "touch" to packageManager.hasSystemFeature(PackageManager.FEATURE_TOUCHSCREEN),
            "microphone" to packageManager.hasSystemFeature(PackageManager.FEATURE_MICROPHONE),
            "xdpi" to metrics.xdpi.toDouble(),
            "density" to metrics.density.toDouble(),
            "headphones" to headphones,
            "bluetoothAudio" to bluetooth,
        )
    }
}
