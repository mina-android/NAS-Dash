package com.ma.nasdash

import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.os.BatteryManager
import android.os.Build
import android.provider.Settings
import android.view.WindowManager
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity() {
    private val deviceChannel = "com.ma.nasdash/device"
    private var isBrightnessOverridden = false

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, deviceChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "setKeepScreenOn" -> {
                        val enable = call.argument<Boolean>("enable") ?: false
                        runOnUiThread {
                            if (enable) {
                                window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                            } else {
                                window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                            }
                        }
                        result.success(true)
                    }

                    "setScreenBrightness" -> {
                        val raw = call.argument<Double>("brightness")?.toFloat()
                        val brightness = when {
                            raw == null || !raw.isFinite() || raw < 0f ->
                                WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE
                            else -> raw.coerceIn(0.01f, 1.0f)
                        }
                        runOnUiThread {
                            val lp = window.attributes
                            lp.screenBrightness = brightness
                            window.attributes = lp
                            isBrightnessOverridden = brightness >= 0f
                        }
                        result.success(true)
                    }

                    "dimScreenBrightness" -> {
                        val rawFactor = (call.argument<Double>("factor") ?: 0.90).toFloat()
                        val rawMin = (call.argument<Double>("minBrightness") ?: 0.02).toFloat()
                        val factor = if (rawFactor.isFinite()) rawFactor.coerceIn(0.05f, 1.0f) else 0.90f
                        val minBrightness = if (rawMin.isFinite()) rawMin.coerceIn(0.01f, 1.0f) else 0.02f
                        runOnUiThread {
                            val lp = window.attributes
                            val currentNormalized = if (lp.screenBrightness.isFinite() && lp.screenBrightness >= 0f) {
                                lp.screenBrightness
                            } else {
                                val sysVal = try {
                                    Settings.System.getInt(
                                        contentResolver,
                                        Settings.System.SCREEN_BRIGHTNESS,
                                        128
                                    )
                                } catch (_: Exception) {
                                    128
                                }
                                sysVal.coerceIn(0, 255) / 255f
                            }
                            lp.screenBrightness = (currentNormalized * factor).coerceIn(minBrightness, 1.0f)
                            window.attributes = lp
                            isBrightnessOverridden = true
                        }
                        result.success(true)
                    }

                    "getBatteryStatus" -> {
                        try {
                            val bm = getSystemService(Context.BATTERY_SERVICE) as? BatteryManager
                            var level = bm?.getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY) ?: -1
                            val intent = registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
                            if (level <= 0 && intent != null) {
                                val rawLevel = intent.getIntExtra(BatteryManager.EXTRA_LEVEL, -1)
                                val scale = intent.getIntExtra(BatteryManager.EXTRA_SCALE, -1)
                                if (rawLevel >= 0 && scale > 0) {
                                    level = (rawLevel * 100) / scale
                                }
                            }
                            val status = intent?.getIntExtra(BatteryManager.EXTRA_STATUS, -1) ?: -1
                            val isCharging = status == BatteryManager.BATTERY_STATUS_CHARGING ||
                                status == BatteryManager.BATTERY_STATUS_FULL
                            result.success(
                                mapOf(
                                    "level" to level.coerceIn(0, 100),
                                    "isCharging" to isCharging
                                )
                            )
                        } catch (_: Exception) {
                            result.success(mapOf("level" to 100, "isCharging" to false))
                        }
                    }

                    "getAppVersion" -> {
                        try {
                            val pkgInfo = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                                packageManager.getPackageInfo(
                                    packageName,
                                    PackageManager.PackageInfoFlags.of(0)
                                )
                            } else {
                                @Suppress("DEPRECATION")
                                packageManager.getPackageInfo(packageName, 0)
                            }
                            val versionName = pkgInfo.versionName ?: "0.0.0"
                            val versionCode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                                pkgInfo.longVersionCode
                            } else {
                                @Suppress("DEPRECATION")
                                pkgInfo.versionCode.toLong()
                            }
                            result.success("v$versionName+$versionCode")
                        } catch (e: Exception) {
                            result.error("VERSION_ERROR", e.localizedMessage, null)
                        }
                    }

                    else -> result.notImplemented()
                }
            }
    }

    override fun onPause() {
        restoreSystemBrightness()
        super.onPause()
    }

    override fun onDestroy() {
        restoreSystemBrightness()
        super.onDestroy()
    }

    private fun restoreSystemBrightness() {
        if (!isBrightnessOverridden) return
        val lp = window.attributes
        lp.screenBrightness = WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE
        window.attributes = lp
        isBrightnessOverridden = false
    }
}
