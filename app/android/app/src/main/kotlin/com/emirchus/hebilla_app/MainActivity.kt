package com.emirchus.hebilla_app

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.media.MediaMetadata
import android.media.session.MediaController
import android.media.session.MediaSessionManager
import android.media.session.PlaybackState
import android.os.SystemClock
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream

class MainActivity : FlutterActivity() {

    private fun hasAccess(): Boolean {
        val enabled = Settings.Secure.getString(contentResolver, "enabled_notification_listeners")
        return enabled?.contains(packageName) == true
    }

    /** La sesión que está sonando (o la primera activa). */
    private fun controller(): MediaController? {
        if (!hasAccess()) return null
        return try {
            val msm = getSystemService(Context.MEDIA_SESSION_SERVICE) as MediaSessionManager
            val list = msm.getActiveSessions(ComponentName(this, MediaListener::class.java))
            list.firstOrNull { it.playbackState?.state == PlaybackState.STATE_PLAYING }
                ?: list.firstOrNull()
        } catch (e: SecurityException) {
            null
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "hebilla/media")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "hasAccess" -> result.success(hasAccess())

                    "openSettings" -> {
                        startActivity(
                            Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS)
                                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        )
                        result.success(null)
                    }

                    "state" -> {
                        val c = controller()
                        if (c == null) {
                            result.success(null)
                        } else {
                            val m = c.metadata
                            val pb = c.playbackState
                            val playing = pb?.state == PlaybackState.STATE_PLAYING
                            var pos = pb?.position ?: 0L
                            if (playing && pb != null) {
                                pos += ((SystemClock.elapsedRealtime() - pb.lastPositionUpdateTime) *
                                    pb.playbackSpeed).toLong()
                            }
                            result.success(
                                hashMapOf(
                                    "pkg" to c.packageName,
                                    "title" to m?.getString(MediaMetadata.METADATA_KEY_TITLE),
                                    "artist" to (m?.getString(MediaMetadata.METADATA_KEY_ARTIST)
                                        ?: m?.getString(MediaMetadata.METADATA_KEY_ALBUM_ARTIST)),
                                    "album" to m?.getString(MediaMetadata.METADATA_KEY_ALBUM),
                                    "duration" to (m?.getLong(MediaMetadata.METADATA_KEY_DURATION) ?: 0L),
                                    "position" to pos,
                                    "playing" to playing,
                                )
                            )
                        }
                    }

                    // Carátula como JPEG (máx. 300 px) o null si la app no la expone.
                    "art" -> {
                        val m = controller()?.metadata
                        val bmp: Bitmap? = m?.getBitmap(MediaMetadata.METADATA_KEY_ART)
                            ?: m?.getBitmap(MediaMetadata.METADATA_KEY_ALBUM_ART)
                            ?: m?.getBitmap(MediaMetadata.METADATA_KEY_DISPLAY_ICON)
                        if (bmp == null) {
                            result.success(null)
                        } else {
                            val k = 300f / maxOf(bmp.width, bmp.height)
                            val scaled = if (k < 1f) Bitmap.createScaledBitmap(
                                bmp, (bmp.width * k).toInt(), (bmp.height * k).toInt(), true
                            ) else bmp
                            val out = ByteArrayOutputStream()
                            scaled.compress(Bitmap.CompressFormat.JPEG, 85, out)
                            result.success(out.toByteArray())
                        }
                    }

                    "control" -> {
                        val c = controller()
                        val t = c?.transportControls
                        when (call.arguments as? String) {
                            "playpause" ->
                                if (c?.playbackState?.state == PlaybackState.STATE_PLAYING) t?.pause()
                                else t?.play()
                            "next" -> t?.skipToNext()
                            "prev" -> t?.skipToPrevious()
                        }
                        result.success(null)
                    }

                    else -> result.notImplemented()
                }
            }
    }
}
