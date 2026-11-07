package com.example.kassa_android

import android.media.AudioManager
import android.media.ToneGenerator
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var toneGenerator: ToneGenerator? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "playBeep" -> {
                        playBeep()
                        result.success(true)
                    }

                    else -> result.notImplemented()
                }
            }
    }

    private fun playBeep() {
        val generator = toneGenerator
            ?: ToneGenerator(AudioManager.STREAM_MUSIC, BEEP_VOLUME).also {
                toneGenerator = it
            }
        runCatching { generator.startTone(ToneGenerator.TONE_PROP_BEEP, BEEP_DURATION_MS) }
    }

    override fun onDestroy() {
        toneGenerator?.release()
        toneGenerator = null
        super.onDestroy()
    }

    companion object {
        private const val CHANNEL = "kassa/sound"
        private const val BEEP_VOLUME = 80
        private const val BEEP_DURATION_MS = 150
    }
}
