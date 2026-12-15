package com.example.visionguide

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import android.media.AudioAttributes
import android.os.Handler
import android.os.Looper
import java.util.Locale
import java.util.concurrent.atomic.AtomicBoolean

class ReminderReceiver : BroadcastReceiver() {

    override fun onReceive(context: Context, intent: Intent) {

        val message = intent.getStringExtra("message") ?: return
        if (message.isBlank()) return

        val pendingResult = goAsync()
        val handler = Handler(Looper.getMainLooper())
        val finished = AtomicBoolean(false)

        var tts: TextToSpeech? = null

        fun finish() {
            if (finished.compareAndSet(false, true)) {
                tts?.stop()
                tts?.shutdown()
                pendingResult.finish()
            }
        }

        handler.postDelayed({ finish() }, 8500)

        tts = TextToSpeech(context.applicationContext) { status ->

            handler.post {

                if (finished.get()) return@post

                val engine = tts

                if (status != TextToSpeech.SUCCESS || engine == null) {
                    finish()
                    return@post
                }

                val language = engine.setLanguage(Locale("ar", "EG"))

                if (language < TextToSpeech.LANG_AVAILABLE) {
                    finish()
                    return@post
                }

                engine.setSpeechRate(0.9f)

                engine.setAudioAttributes(
                    AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_MEDIA)
                        .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                        .build()
                )

                engine.setOnUtteranceProgressListener(
                    object : UtteranceProgressListener() {

                        override fun onStart(id: String?) {}

                        override fun onDone(id: String?) {
                            handler.post { finish() }
                        }

                        override fun onError(id: String?) {
                            handler.post { finish() }
                        }
                    }
                )

                val result = engine.speak(
                    message,
                    TextToSpeech.QUEUE_FLUSH,
                    null,
                    "basira_reminder"
                )

                if (result == TextToSpeech.ERROR) {
                    finish()
                }
            }
        }
    }
}