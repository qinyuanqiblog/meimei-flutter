package com.example.meimei_application

import android.content.Context
import android.media.AudioManager
import android.net.wifi.WifiManager
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val orientationChannel = "meimei/orientation"
    private val multicastChannel = "meimei/multicast"
    private val deviceControlChannel = "meimei/device_control"

    private var multicastLock: WifiManager.MulticastLock? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Always map hardware volume +/- buttons to media stream while in the app.
        volumeControlStream = AudioManager.STREAM_MUSIC
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, orientationChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "isAutoRotateEnabled" -> {
                        try {
                            val enabled = Settings.System.getInt(
                                contentResolver,
                                Settings.System.ACCELEROMETER_ROTATION,
                                1,
                            ) != 0
                            result.success(enabled)
                        } catch (e: Exception) {
                            result.success(true)
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, multicastChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "acquire" -> {
                        try {
                            acquireMulticastLock()
                            result.success(true)
                        } catch (e: Exception) {
                            result.success(false)
                        }
                    }
                    "release" -> {
                        try {
                            releaseMulticastLock()
                            result.success(true)
                        } catch (e: Exception) {
                            result.success(false)
                        }
                    }
                    "openCastSettings" -> result.success(openSystemCastSettings())
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, deviceControlChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getVolume" -> result.success(getMediaVolume())
                    "setVolume" -> {
                        val value = (call.argument<Number>("value")?.toDouble() ?: 0.0)
                            .coerceIn(0.0, 1.0)
                        setMediaVolume(value)
                        result.success(null)
                    }
                    "getBrightness" -> result.success(getWindowBrightness())
                    "setBrightness" -> {
                        val value = (call.argument<Number>("value")?.toDouble() ?: 0.5)
                            .coerceIn(0.0, 1.0)
                        setWindowBrightness(value)
                        result.success(null)
                    }
                    "resetBrightness" -> {
                        resetWindowBrightness()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun getMediaVolume(): Double {
        return try {
            val am = getSystemService(Context.AUDIO_SERVICE) as AudioManager
            val max = am.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
            val min = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                am.getStreamMinVolume(AudioManager.STREAM_MUSIC)
            } else {
                0
            }
            val cur = am.getStreamVolume(AudioManager.STREAM_MUSIC)
            val range = (max - min).coerceAtLeast(1)
            ((cur - min).toDouble() / range.toDouble()).coerceIn(0.0, 1.0)
        } catch (_: Exception) {
            1.0
        }
    }

    private fun setMediaVolume(normalized: Double) {
        try {
            val am = getSystemService(Context.AUDIO_SERVICE) as AudioManager
            val max = am.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
            val min = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                am.getStreamMinVolume(AudioManager.STREAM_MUSIC)
            } else {
                0
            }
            val target = (min + Math.round(normalized * (max - min)).toInt()).coerceIn(min, max)
            if (am.getStreamVolume(AudioManager.STREAM_MUSIC) != target) {
                // flags = 0 suppresses the duplicate system volume popup; player renders its own HUD.
                am.setStreamVolume(AudioManager.STREAM_MUSIC, target, 0)
            }
        } catch (_: Exception) {
        }
    }

    private fun getWindowBrightness(): Double {
        val attr = window.attributes.screenBrightness
        if (attr >= 0f) {
            return attr.toDouble().coerceIn(0.0, 1.0)
        }
        // Android 11+ / OEM ROMs often expose normalized float brightness directly.
        try {
            val floatVal = Settings.System.getFloat(
                contentResolver,
                "screen_brightness_float",
                -1f,
            )
            if (floatVal in 0f..1f) {
                return floatVal.toDouble()
            }
        } catch (_: Exception) {
        }
        return try {
            val raw = Settings.System.getInt(
                contentResolver,
                Settings.System.SCREEN_BRIGHTNESS,
                128,
            )
            val max = getScreenBrightnessMax(raw)
            (raw.toDouble() / max.toDouble()).coerceIn(0.0, 1.0)
        } catch (_: Exception) {
            0.5
        }
    }

    private fun getScreenBrightnessMax(raw: Int): Int {
        var max = 255
        try {
            val resId = resources.getIdentifier(
                "config_screenBrightnessSettingMaximum",
                "integer",
                "android",
            )
            if (resId > 0) {
                val cfg = resources.getInteger(resId)
                if (cfg > 0) max = cfg
            }
        } catch (_: Exception) {
        }
        if (raw > max) {
            val tiers = intArrayOf(1023, 2047, 4095, 8191, 16383, 65535)
            max = tiers.firstOrNull { raw <= it } ?: raw
        }
        return max.coerceAtLeast(1)
    }

    private fun setWindowBrightness(normalized: Double) {
        val lp = window.attributes
        // Keep >= 0.01f so 0% means minimum backlight without triggering ROM black-out quirks.
        lp.screenBrightness = normalized.toFloat().coerceIn(0.01f, 1.0f)
        window.attributes = lp
    }

    private fun resetWindowBrightness() {
        val lp = window.attributes
        lp.screenBrightness = WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE
        window.attributes = lp
    }

    /** Open system screen-cast / Miracast settings (OEM names vary). */
    private fun openSystemCastSettings(): Boolean {
        val actions = listOf(
            Settings.ACTION_CAST_SETTINGS,
            "android.settings.WIFI_DISPLAY_SETTINGS",
            "com.samsung.smartview.action.SMART_VIEW",
            Settings.ACTION_WIRELESS_SETTINGS,
        )
        for (action in actions) {
            try {
                val intent = android.content.Intent(action)
                    .addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK)
                startActivity(intent)
                return true
            } catch (_: Exception) {
            }
        }
        return false
    }

    private fun acquireMulticastLock() {
        if (multicastLock?.isHeld == true) return
        val wifi = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
        val lock = multicastLock ?: wifi.createMulticastLock("meimei_dlna").also {
            it.setReferenceCounted(false)
            multicastLock = it
        }
        if (!lock.isHeld) {
            lock.acquire()
        }
    }

    private fun releaseMulticastLock() {
        val lock = multicastLock ?: return
        if (lock.isHeld) {
            lock.release()
        }
    }

    override fun onDestroy() {
        try {
            releaseMulticastLock()
        } catch (_: Exception) {
        }
        super.onDestroy()
    }
}
