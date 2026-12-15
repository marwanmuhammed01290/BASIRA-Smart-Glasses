package com.example.visionguide

import android.app.AlarmManager
import android.app.PendingIntent
import android.os.Build
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.telecom.TelecomManager
import android.telephony.TelephonyManager
import android.provider.ContactsContract
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {

    private val CHANNEL = "basira/calls"

    override fun configureFlutterEngine(
        flutterEngine: FlutterEngine
    ) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "basira/reminders"
        ).setMethodCallHandler { call, result ->

            try {
                val alarmManager =
                    getSystemService(Context.ALARM_SERVICE) as AlarmManager

                when (call.method) {

                    "scheduleReminder" -> {

                        val id = call.argument<Int>("id")
                            ?: throw IllegalArgumentException("Missing ID")

                        val time = call.argument<Number>("time")?.toLong()
                            ?: throw IllegalArgumentException("Missing time")

                        val message = call.argument<String>("message")
                            ?: throw IllegalArgumentException("Missing message")

                        if (time <= System.currentTimeMillis()) {
                            throw IllegalArgumentException("Invalid reminder time")
                        }

                        if (Build.VERSION.SDK_INT >= 31 &&
                            !alarmManager.canScheduleExactAlarms()) {
                            throw SecurityException("Exact alarm permission required")
                        }

                        val intent = Intent(
                            this,
                            ReminderReceiver::class.java
                        ).apply {
                            putExtra("message", message)
                        }

                        val pendingIntent = PendingIntent.getBroadcast(
                            this,
                            id,
                            intent,
                            PendingIntent.FLAG_UPDATE_CURRENT or
                                    PendingIntent.FLAG_IMMUTABLE
                        )

                        alarmManager.setExactAndAllowWhileIdle(
                            AlarmManager.RTC_WAKEUP,
                            time,
                            pendingIntent
                        )

                        result.success(true)
                    }

                    "cancelReminder" -> {

                        val id = call.argument<Int>("id")
                            ?: throw IllegalArgumentException("Missing ID")

                        val intent = Intent(
                            this,
                            ReminderReceiver::class.java
                        )

                        val pendingIntent = PendingIntent.getBroadcast(
                            this,
                            id,
                            intent,
                            PendingIntent.FLAG_NO_CREATE or
                                    PendingIntent.FLAG_IMMUTABLE
                        )

                        if (pendingIntent != null) {
                            alarmManager.cancel(pendingIntent)
                            pendingIntent.cancel()
                        }

                        result.success(true)
                    }

                    else -> result.notImplemented()
                }

            } catch (e: Exception) {
                result.error(
                    "REMINDER_ERROR",
                    e.message,
                    null
                )
            }
        }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            CHANNEL
        ).setMethodCallHandler { call, result ->

            try {
                val telecomManager =
                    getSystemService(Context.TELECOM_SERVICE)
                            as TelecomManager

                when (call.method) {
                    "findContact" -> {

                        val name = call.argument<String>("name")?.trim()

                        if (name.isNullOrBlank()) {
                            result.error(
                                "INVALID_NAME",
                                "اسم الشخص غير موجود",
                                null
                            )
                        } else {

                            fun normalize(value: String): String {
                                return value.lowercase()
                                    .replace("أ", "ا")
                                    .replace("إ", "ا")
                                    .replace("آ", "ا")
                                    .replace("ة", "ه")
                                    .replace("ى", "ي")
                                    .replace(Regex("[\\u064B-\\u065F\\u0670]"), "")
                                    .trim()
                            }

                            fun phonetic(value: String): String {

                                var text = normalize(
                                    value.replace("ة", "a")
                                )

                                val arabicLetters = mapOf(
                                    'ا' to "a",
                                    'ب' to "b",
                                    'ت' to "t",
                                    'ث' to "s",
                                    'ج' to "g",
                                    'ح' to "h",
                                    'خ' to "kh",
                                    'د' to "d",
                                    'ذ' to "z",
                                    'ر' to "r",
                                    'ز' to "z",
                                    'س' to "s",
                                    'ش' to "sh",
                                    'ص' to "s",
                                    'ض' to "d",
                                    'ط' to "t",
                                    'ظ' to "z",
                                    'ع' to "a",
                                    'غ' to "gh",
                                    'ف' to "f",
                                    'ق' to "k",
                                    'ك' to "k",
                                    'ل' to "l",
                                    'م' to "m",
                                    'ن' to "n",
                                    'ه' to "",
                                    'و' to "w",
                                    'ي' to "y",
                                    'ء' to "",
                                    'ؤ' to "w",
                                    'ئ' to "y"
                                )

                                text = text.map {
                                    arabicLetters[it] ?: it.toString()
                                }.joinToString("")

                                return text
                                    .replace("ph", "f")
                                    .replace("th", "s")
                                    .replace("ch", "sh")
                                    .replace("q", "k")
                                    .replace("j", "g")
                                    .replace("w", "")
                                    .replace("y", "")
                                    .replace(Regex("[aeiou]"), "")
                                    .replace(Regex("[^a-z]"), "")
                                    .replace(Regex("(.)\\1+"), "$1")
                            }

                            val contacts =
                                mutableListOf<Map<String, String>>()

                            val uri =
                                ContactsContract.CommonDataKinds.Phone.CONTENT_URI

                            val projection = arrayOf(
                                ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME,
                                ContactsContract.CommonDataKinds.Phone.NUMBER
                            )

                            val searchName = normalize(name)
                            val searchPhonetic = phonetic(name)

                            contentResolver.query(
                                uri,
                                projection,
                                null,
                                null,
                                null
                            )?.use { cursor ->

                                while (cursor.moveToNext()) {

                                    val contactName =
                                        cursor.getString(0) ?: continue

                                    val phoneNumber =
                                        cursor.getString(1) ?: continue

                                    val normalizedContact =
                                        normalize(contactName)

                                    val phoneticContact =
                                        phonetic(contactName)

                                    val normalMatch =
                                        normalizedContact.contains(searchName)

                                    val phoneticMatch =
                                        searchPhonetic.length >= 3 &&
                                                phoneticContact.contains(searchPhonetic)

                                    if (normalMatch || phoneticMatch) {

                                        contacts.add(
                                            mapOf(
                                                "name" to contactName,
                                                "number" to phoneNumber
                                            )
                                        )
                                    }
                                }
                            }

                            result.success(
                                contacts.distinctBy { it["number"] }
                            )
                        }
                    }
                    "configureApiKey" -> {
                        val apiKey = call.argument<String>("apiKey")

                        if (apiKey.isNullOrBlank()) {
                            result.error(
                                "INVALID_KEY",
                                "Missing API key",
                                null
                            )
                        } else {
                            getSharedPreferences(
                                "basira_config",
                                Context.MODE_PRIVATE
                            ).edit()
                                .putString("api_key", apiKey)
                                .apply()

                            result.success(true)
                        }
                    }

                    "emergencyCall" -> {
                        val number = call.argument<String>("number")

                        if (number.isNullOrBlank()) {
                            result.error(
                                "INVALID_NUMBER",
                                "Missing phone number",
                                null
                            )
                        } else {
                            val intent = Intent(
                                Intent.ACTION_CALL,
                                Uri.fromParts("tel", number, null)
                            )

                            startActivity(intent)
                            result.success(true)
                        }
                    }
                    "sendEmergencySMS" -> {
                        val number = call.argument<String>("number")
                        val message = call.argument<String>("message")

                        if (number.isNullOrBlank() || message.isNullOrBlank()) {
                            result.error(
                                "INVALID_SMS",
                                "Missing number or message",
                                null
                            )
                        } else {
                            try {
                                val smsManager = if (
                                    android.os.Build.VERSION.SDK_INT >= 31
                                ) {
                                    getSystemService(
                                        android.telephony.SmsManager::class.java
                                    )
                                } else {
                                    android.telephony.SmsManager.getDefault()
                                }

                                val parts = smsManager.divideMessage(message)

                                smsManager.sendMultipartTextMessage(
                                    number,
                                    null,
                                    parts,
                                    null,
                                    null
                                )

                                result.success(true)

                            } catch (e: Exception) {
                                result.error(
                                    "SMS_FAILED",
                                    e.message,
                                    null
                                )
                            }
                        }
                    }

                    "answerCall", "rejectCall", "endCall" -> {

                        val telephonyManager =
                            getSystemService(Context.TELEPHONY_SERVICE)
                                    as TelephonyManager

                        val state = telephonyManager.callState

                        when (call.method) {

                            "answerCall" -> {
                                if (state == TelephonyManager.CALL_STATE_RINGING) {
                                    telecomManager.acceptRingingCall()
                                    result.success(true)
                                } else {
                                    result.error(
                                        "NO_RINGING_CALL",
                                        "لا توجد مكالمة واردة",
                                        null
                                    )
                                }
                            }

                            "rejectCall" -> {
                                if (state == TelephonyManager.CALL_STATE_RINGING) {
                                    result.success(telecomManager.endCall())
                                } else {
                                    result.error(
                                        "NO_RINGING_CALL",
                                        "لا توجد مكالمة لرفضها",
                                        null
                                    )
                                }
                            }

                            "endCall" -> {
                                if (state == TelephonyManager.CALL_STATE_OFFHOOK) {
                                    result.success(telecomManager.endCall())
                                } else {
                                    result.error(
                                        "NO_ACTIVE_CALL",
                                        "لا توجد مكالمة نشطة",
                                        null
                                    )
                                }
                            }
                        }
                    }

                    else -> {
                        result.notImplemented()
                    }
                }

            } catch (e: Exception) {
                result.error(
                    "CALL_ERROR",
                    e.message,
                    null
                )
            }
        }
    }
}