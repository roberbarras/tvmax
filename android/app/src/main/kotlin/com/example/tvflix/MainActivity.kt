package com.example.tvflix

import android.content.Context
import android.os.PowerManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var wakeLock: PowerManager.WakeLock? = null

    // Used from lib/core/utils/device_utils.dart
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "tvmax/device")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "setKeepAwake" -> {
                        setKeepAwake(call.arguments == true)
                        result.success(null)
                    }
                    "moveToBackground" -> {
                        moveTaskToBack(true)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    /** Without this, downloads crawl once the screen turns off. */
    private fun setKeepAwake(on: Boolean) {
        if (on) {
            if (wakeLock == null) {
                val power = getSystemService(Context.POWER_SERVICE) as PowerManager
                wakeLock = power.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "tvmax:downloads")
                    .apply { acquire(MAX_AWAKE_MS) }
            }
        } else {
            wakeLock?.let { if (it.isHeld) it.release() }
            wakeLock = null
        }
    }

    override fun onDestroy() {
        setKeepAwake(false)
        super.onDestroy()
    }

    private companion object {
        // Safety net in case it is never released; same limit as Android's data sync services.
        const val MAX_AWAKE_MS = 6L * 60 * 60 * 1000
    }
}
