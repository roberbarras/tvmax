package com.example.tvflix

import android.app.Activity
import android.app.PendingIntent
import android.app.PictureInPictureParams
import android.app.RemoteAction
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.graphics.drawable.Icon
import android.os.Build
import android.util.Rational
import androidx.annotation.RequiresApi
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * Floating window of the player (Android 8 and newer).
 * Used from lib/features/player/data/picture_in_picture.dart
 */
class PictureInPicture(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "tvmax/pip")

    /** Whether leaving the app opens the window. */
    private var auto = false
    private var playing = false
    private var canSeek = false
    private var ratio = Rational(16, 9)

    private val supported =
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            activity.packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE)

    private val buttons = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            channel.invokeMethod("action", intent.getStringExtra(EXTRA_BUTTON))
        }
    }

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "isSupported" -> result.success(supported)
                "update" -> {
                    auto = call.argument<Boolean>("auto") == true
                    playing = call.argument<Boolean>("playing") == true
                    canSeek = call.argument<Boolean>("canSeek") == true
                    ratio = ratioOf(call.argument<Int>("width"), call.argument<Int>("height"))
                    if (supported) activity.setPictureInPictureParams(params())
                    result.success(null)
                }
                "enter" -> result.success(enter())
                "close" -> {
                    if (supported && activity.isInPictureInPictureMode) activity.moveTaskToBack(true)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        if (supported) {
            val filter = IntentFilter(ACTION_BUTTON)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                activity.registerReceiver(buttons, filter, Context.RECEIVER_NOT_EXPORTED)
            } else {
                activity.registerReceiver(buttons, filter)
            }
        }
    }

    /** The user goes to another app. Android 12 and newer open the window themselves. */
    fun onUserLeave() {
        if (auto && playing && Build.VERSION.SDK_INT < Build.VERSION_CODES.S) enter()
    }

    fun onChanged(active: Boolean) = channel.invokeMethod("changed", active)

    fun dispose() {
        channel.setMethodCallHandler(null)
        if (supported) activity.unregisterReceiver(buttons)
    }

    /** False when the user has forbidden it to the app in the system settings. */
    private fun enter(): Boolean {
        if (!supported) return false
        return try {
            activity.enterPictureInPictureMode(params())
        } catch (_: IllegalStateException) {
            false
        }
    }

    @RequiresApi(Build.VERSION_CODES.O)
    private fun params(): PictureInPictureParams {
        val actions = mutableListOf(
            if (playing) button("pause", "Pausar", android.R.drawable.ic_media_pause)
            else button("play", "Reproducir", android.R.drawable.ic_media_play)
        )
        if (canSeek) {
            actions.add(0, button("rewind", "Retroceder 10 segundos", android.R.drawable.ic_media_rew))
            actions.add(button("forward", "Avanzar 10 segundos", android.R.drawable.ic_media_ff))
        }
        val builder = PictureInPictureParams.Builder().setAspectRatio(ratio).setActions(actions)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) builder.setAutoEnterEnabled(auto && playing)
        return builder.build()
    }

    @RequiresApi(Build.VERSION_CODES.O)
    private fun button(name: String, label: String, icon: Int): RemoteAction {
        val intent = Intent(ACTION_BUTTON).setPackage(activity.packageName).putExtra(EXTRA_BUTTON, name)
        val pending = PendingIntent.getBroadcast(
            activity, name.hashCode(), intent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        return RemoteAction(Icon.createWithResource(activity, icon), label, label, pending)
    }

    /** Android rejects windows narrower or wider than 2.39:1. */
    private fun ratioOf(width: Int?, height: Int?): Rational {
        if (width == null || height == null || width <= 0 || height <= 0) return Rational(16, 9)
        val value = width.toDouble() / height
        return if (value > 2.39 || value < 1 / 2.39) Rational(16, 9) else Rational(width, height)
    }

    private companion object {
        const val ACTION_BUTTON = "org.player.tvmax.PIP_BUTTON"
        const val EXTRA_BUTTON = "button"
    }
}
