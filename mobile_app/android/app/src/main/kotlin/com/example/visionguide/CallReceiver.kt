package com.example.visionguide

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.telephony.TelephonyManager
import android.util.Log
import android.net.Uri
import android.provider.ContactsContract
import android.media.MediaPlayer
import android.media.AudioAttributes
import android.speech.tts.TextToSpeech
import android.os.Handler
import android.os.Looper
import java.net.HttpURLConnection
import java.net.URL
import java.io.File
import java.util.Locale
import org.json.JSONObject

class CallReceiver : BroadcastReceiver() {

    companion object {
        private var tts: TextToSpeech? = null
        private var player: MediaPlayer? = null
        private var audioFile: File? = null
        private var announced = false
        private var generation = 0

        private val handler = Handler(Looper.getMainLooper())

        private fun stopAnnouncement() {
            generation++

            try {
                player?.release()
            } catch (_: Exception) {}

            player = null

            tts?.stop()
            tts?.shutdown()
            tts = null

            audioFile?.delete()
            audioFile = null
        }
    }

    override fun onReceive(context: Context, intent: Intent) {

        if (intent.action !=
            TelephonyManager.ACTION_PHONE_STATE_CHANGED
        ) return

        val state = intent.getStringExtra(
            TelephonyManager.EXTRA_STATE
        )

        when (state) {

            TelephonyManager.EXTRA_STATE_RINGING -> {

                val number = intent.getStringExtra(
                    TelephonyManager.EXTRA_INCOMING_NUMBER
                )

                if (number.isNullOrBlank() || announced) return

                val uri = Uri.withAppendedPath(
                    ContactsContract.PhoneLookup.CONTENT_FILTER_URI,
                    Uri.encode(number)
                )

                var callerName = number

                try {
                    context.contentResolver.query(
                        uri,
                        arrayOf(
                            ContactsContract.PhoneLookup.DISPLAY_NAME
                        ),
                        null,
                        null,
                        null
                    )?.use { cursor ->
                        if (cursor.moveToFirst()) {
                            callerName = cursor.getString(0) ?: number
                        }
                    }
                } catch (e: Exception) {
                    Log.e("BASIRA_CALL", "Contact lookup failed", e)
                }

                announced = true

                val text = "لديك مكالمة واردة من $callerName"

                announceCaller(
                    context.applicationContext,
                    text
                )
            }

            TelephonyManager.EXTRA_STATE_OFFHOOK,
            TelephonyManager.EXTRA_STATE_IDLE -> {

                stopAnnouncement()
                announced = false

                Log.d("BASIRA_CALL", "Announcement stopped")
            }
        }
    }

    private fun announceCaller(
        context: Context,
        text: String
    ) {

        val pending = goAsync()
        val currentGeneration = ++generation

        var completed = false
        var finished = false

        fun finishOnce() {
            if (!finished) {
                finished = true
                pending.finish()
            }
        }

        fun fallback() {
            if (completed) return
            completed = true

            if (generation == currentGeneration) {
                speakLocally(context, text, currentGeneration)
            }

            finishOnce()
        }

        handler.postDelayed({
            fallback()
        }, 2500)

        Thread {

            var connection: HttpURLConnection? = null
            var file: File? = null

            try {

                val apiKey = context.getSharedPreferences(
                    "basira_config",
                    Context.MODE_PRIVATE
                ).getString("api_key", "") ?: ""

                if (apiKey.isBlank()) {
                    throw Exception("API key unavailable")
                }

                val url = URL(
                    "https://basira-backend-aiab.onrender.com/speak"
                )

                connection =
                    url.openConnection() as HttpURLConnection

                connection.requestMethod = "POST"
                connection.connectTimeout = 2000
                connection.readTimeout = 2000
                connection.doOutput = true
                connection.instanceFollowRedirects = false

                connection.setRequestProperty(
                    "Content-Type",
                    "application/json"
                )

                connection.setRequestProperty(
                    "X-API-Key",
                    apiKey
                )

                val json = JSONObject()
                json.put("text", text)

                connection.outputStream.use {
                    it.write(
                        json.toString().toByteArray(Charsets.UTF_8)
                    )
                }

                if (connection.responseCode != 200) {
                    throw Exception(
                        "Server error: ${connection.responseCode}"
                    )
                }

                file = File.createTempFile(
                    "basira_caller_",
                    ".wav",
                    context.cacheDir
                )

                connection.inputStream.use { input ->
                    file.outputStream().use { output ->
                        input.copyTo(output)
                    }
                }

                val readyFile = file

                handler.post {

                    if (completed ||
                        generation != currentGeneration
                    ) {
                        readyFile.delete()
                        finishOnce()
                        return@post
                    }

                    try {

                        audioFile = readyFile

                        player = MediaPlayer().apply {

                            setAudioAttributes(
                                AudioAttributes.Builder()
                                    .setUsage(
                                        AudioAttributes.USAGE_NOTIFICATION_RINGTONE
                                    )
                                    .setContentType(
                                        AudioAttributes.CONTENT_TYPE_SPEECH
                                    )
                                    .build()
                            )

                            setDataSource(readyFile.absolutePath)

                            setOnCompletionListener {
                                stopAnnouncement()
                            }

                            setOnErrorListener { _, _, _ ->
                                stopAnnouncement()
                                true
                            }

                            setOnPreparedListener {
                                if (!completed &&
                                    generation == currentGeneration
                                ) {
                                    completed = true
                                    it.start()
                                    finishOnce()
                                }
                            }

                            prepareAsync()
                        }

                    } catch (e: Exception) {
                        readyFile.delete()
                        fallback()
                    }
                }

            } catch (e: Exception) {

                file?.delete()

                Log.e(
                    "BASIRA_CALL",
                    "Groq unavailable, using local TTS",
                    e
                )

                handler.post {
                    fallback()
                }

            } finally {
                connection?.disconnect()
            }

        }.start()
    }

    private fun speakLocally(
        context: Context,
        text: String,
        currentGeneration: Int
    ) {

        try {
            player?.release()
        } catch (_: Exception) {}

        player = null
        audioFile?.delete()
        audioFile = null

        tts?.shutdown()

        tts = TextToSpeech(context) { status ->

            handler.post {

                if (status == TextToSpeech.SUCCESS &&
                    generation == currentGeneration
                ) {

                    val engine = tts ?: return@post

                    val languageResult = engine.setLanguage(
                        Locale("ar", "EG")
                    )

                    if (languageResult < 0) {
                        Log.e(
                            "BASIRA_CALL",
                            "Arabic TTS unavailable"
                        )
                        return@post
                    }

                    engine.setSpeechRate(0.9f)

                    engine.setAudioAttributes(
                        AudioAttributes.Builder()
                            .setUsage(
                                AudioAttributes.USAGE_NOTIFICATION_RINGTONE
                            )
                            .setContentType(
                                AudioAttributes.CONTENT_TYPE_SPEECH
                            )
                            .build()
                    )

                    engine.speak(
                        text,
                        TextToSpeech.QUEUE_FLUSH,
                        null,
                        "BASIRA_CALLER"
                    )
                }
            }
        }
    }
}