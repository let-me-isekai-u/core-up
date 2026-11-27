package com.coreup.core_up_mobile

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.MediaPlayer
import io.flutter.FlutterInjector
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val players = mutableMapOf<String, MediaPlayer>()

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Core-Up: expose the device IANA time zone for Premium calendar dates.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "coreup/timezone")
            .setMethodCallHandler { call, result ->
                if (call.method == "getLocalTimezone") {
                    result.success(java.util.TimeZone.getDefault().id)
                } else {
                    result.notImplemented()
                }
            }
        // Core-Up: bundled workout sound cues (no third-party audio package).
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "coreup/sound")
            .setMethodCallHandler { call, result ->
                val asset = call.argument<String>("asset")
                if (call.method == "play" && asset != null) {
                    playSound(asset)
                    result.success(null)
                } else {
                    result.notImplemented()
                }
            }
    }

    private fun playSound(asset: String) {
        try {
            val audio = getSystemService(Context.AUDIO_SERVICE) as AudioManager
            // Respect silent/vibrate mode.
            if (audio.ringerMode != AudioManager.RINGER_MODE_NORMAL) return
            val key = FlutterInjector.instance().flutterLoader().getLookupKeyForAsset(asset)
            assets.openFd(key).use { fd ->
                players.remove(asset)?.release()
                val player = MediaPlayer()
                try {
                    player.setAudioAttributes(
                        AudioAttributes.Builder()
                            .setUsage(AudioAttributes.USAGE_ASSISTANCE_SONIFICATION)
                            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                            .build()
                    )
                    player.setDataSource(fd.fileDescriptor, fd.startOffset, fd.length)
                    player.setOnCompletionListener {
                        if (players[asset] === it) {
                            players.remove(asset)
                            it.release()
                        }
                    }
                    player.prepare()
                    player.start()
                    players[asset] = player
                } catch (e: Exception) {
                    player.release()
                    throw e
                }
            }
        } catch (e: Exception) {
            // A missing or failed cue never blocks the workout.
        }
    }

    override fun onDestroy() {
        players.values.forEach { it.release() }
        players.clear()
        super.onDestroy()
    }
}
