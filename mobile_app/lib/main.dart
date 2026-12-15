import 'package:flutter/material.dart';

import 'dart:io';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:record/record.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:path_provider/path_provider.dart';
import 'package:http_parser/http_parser.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:image_picker/image_picker.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'face_recognition_service.dart';
import 'known_people_page.dart';

import 'package:camera/camera.dart' as cam;
import 'package:connectivity_plus/connectivity_plus.dart';

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;

import 'smart_reminder.dart';

VoidCallback? basiraCancelEmergency;
bool basiraEmergencyActive = false;
bool basiraAssistantRecording = false;
bool basiraAssistantStarting = false;
bool basiraHybridRecording = false;
String? basiraHybridSessionId;

Future<Map<String, dynamic>?> createBasiraHybridSession() async {
  if (basiraEmergencyActive || basiraOnline.value != true) {
    return null;
  }

  try {
    final response = await http
        .post(
      Uri.parse('$visionGuideServer/mic/session/start'),
      headers: basiraHeaders,
    )
        .timeout(const Duration(seconds: 15));

    if (response.statusCode != 200) {
      debugPrint('Hybrid Session Error: ${response.statusCode}');
      return null;
    }

    final data = jsonDecode(response.body);

    if (data is! Map<String, dynamic>) {
      return null;
    }

    return data;
  } catch (e) {
    debugPrint('Hybrid Session Error: $e');
    return null;
  }
}

Future<bool> uploadBasiraHybridPhoneAudio(
    String sessionId,
    String audioPath,
    ) async {
  if (basiraEmergencyActive) return false;

  try {
    final request = http.MultipartRequest(
      'POST',
      Uri.parse(
        '$visionGuideServer/mic/session/$sessionId/upload?source=phone',
      ),
    );

    request.headers.addAll(basiraHeaders);

    request.files.add(
      await http.MultipartFile.fromPath(
        'audio',
        audioPath,
        contentType: MediaType('audio', 'wav'),
      ),
    );

    if (basiraEmergencyActive) return false;

    final streamedResponse = await request.send().timeout(
      const Duration(seconds: 15),
    );

    final response = await http.Response.fromStream(streamedResponse)
        .timeout(const Duration(seconds: 15));

    if (response.statusCode != 200) {
      debugPrint('Hybrid Phone Upload Error: ${response.statusCode}');
      return false;
    }

    debugPrint('BASIRA: Phone audio uploaded');

    return true;
  } catch (e) {
    debugPrint('Hybrid Phone Audio Error: $e');
    return false;
  }
}

Future<Map<String, dynamic>?> verifyBasiraHybridSession(
    String sessionId,
    ) async {
  if (basiraEmergencyActive) return null;

  try {
    final response = await http
        .post(
      Uri.parse('$visionGuideServer/mic/session/$sessionId/verify'),
      headers: basiraHeaders,
    )
        .timeout(const Duration(seconds: 30));

    if (basiraEmergencyActive) return null;

    if (response.statusCode != 200) {
      debugPrint('Hybrid Verification Error: ${response.statusCode}');
      return null;
    }

    final data = jsonDecode(response.body);

    if (data is! Map<String, dynamic>) {
      return null;
    }

    debugPrint('BASIRA Hybrid Result: $data');

    return data;
  } catch (e) {
    debugPrint('Hybrid Verification Error: $e');
    return null;
  }
}

Future<bool> waitForBasiraHybridStart(
    Map<String, dynamic> session,
    int requestRoundTripMs,
    ) async {
  final serverTime = session['server_time'];
  final startAt = session['start_at'];

  if (serverTime is! num || startAt is! num) {
    return false;
  }

  final delayMs =
      ((startAt - serverTime) * 1000).round() - (requestRoundTripMs ~/ 2);

  if (delayMs <= 0) {
    debugPrint('BASIRA: Hybrid start time missed');
    return false;
  }

  final stopwatch = Stopwatch()..start();

  while (stopwatch.elapsedMilliseconds < delayMs) {
    if (basiraEmergencyActive || !basiraHybridRecording) {
      return false;
    }

    final remaining = delayMs - stopwatch.elapsedMilliseconds;

    await Future.delayed(
      Duration(milliseconds: remaining > 50 ? 50 : remaining),
    );
  }

  return !basiraEmergencyActive && basiraHybridRecording;
}

Future<Map<String, dynamic>?> waitForBasiraHybridResult(
    String sessionId,
    ) async {
  final stopwatch = Stopwatch()..start();

  while (stopwatch.elapsed < const Duration(seconds: 40)) {
    if (basiraEmergencyActive ||
        !basiraHybridRecording ||
        basiraHybridSessionId != sessionId) {
      return null;
    }

    final result = await verifyBasiraHybridSession(sessionId);

    if (basiraEmergencyActive ||
        !basiraHybridRecording ||
        basiraHybridSessionId != sessionId) {
      return null;
    }

    if (result != null && result['wake_detected'] is bool) {
      return result;
    }

    await Future.delayed(const Duration(seconds: 1));
  }

  debugPrint('BASIRA: Hybrid session timeout');

  return null;
}

Future<void> Function()? basiraStopAssistantRecording;
const String visionGuideServer = 'https://basira-backend-aiab.onrender.com';
final Connectivity basiraConnectivity = Connectivity();
final stt.SpeechToText basiraOfflineSpeech = stt.SpeechToText();

bool basiraOfflineSpeechReady = false;
bool basiraOfflineListening = false;
bool basiraOfflineEmergencyListening = false;
int basiraOfflineEmergencySession = 0;
final ValueNotifier<bool> basiraOfflineListeningState = ValueNotifier<bool>(
  false,
);

String basiraOfflineLocale = 'ar_EG';

Future<bool> initializeBasiraOfflineSpeech() async {
  if (basiraOfflineSpeechReady) return true;

  try {
    basiraOfflineSpeechReady = await basiraOfflineSpeech.initialize(
      onStatus: (status) {
        basiraOfflineListening = status == 'listening';

        basiraOfflineListeningState.value = basiraOfflineListening;
      },
      onError: (error) {
        basiraOfflineListening = false;
        basiraOfflineListeningState.value = false;

        debugPrint('Offline Speech Error: $error');
      },
    );

    if (!basiraOfflineSpeechReady) return false;

    final locales = await basiraOfflineSpeech.locales();

    String? arabicLocale;

    for (final locale in locales) {
      final localeId = locale.localeId.replaceAll('-', '_').toLowerCase();

      if (localeId == 'ar_eg') {
        arabicLocale = locale.localeId;
        break;
      }

      if (localeId.startsWith('ar_') || localeId == 'ar') {
        arabicLocale ??= locale.localeId;
      }
    }

    if (arabicLocale == null) {
      basiraOfflineSpeechReady = false;
      debugPrint('Arabic speech recognition is unavailable');
      return false;
    }

    basiraOfflineLocale = arabicLocale;

    return true;
  } catch (e) {
    basiraOfflineSpeechReady = false;
    debugPrint('Offline Speech Init Error: $e');
    return false;
  }
}

final ValueNotifier<bool?> basiraOnline = ValueNotifier<bool?>(null);

bool basiraConnectionChecking = false;

Future<void>? basiraConnectionFuture;

Future<void> checkBasiraConnection() {
  return basiraConnectionFuture ??= _performBasiraConnectionCheck();
}

Future<void> _performBasiraConnectionCheck() async {
  basiraConnectionChecking = true;

  try {
    final connectivity = await basiraConnectivity.checkConnectivity();

    if (connectivity.contains(ConnectivityResult.none)) {
      basiraOnline.value = false;
      return;
    }

    final response = await http
        .get(Uri.parse('$visionGuideServer/'))
        .timeout(const Duration(seconds: 15));

    final currentConnectivity = await basiraConnectivity.checkConnectivity();

    basiraOnline.value =
        !currentConnectivity.contains(ConnectivityResult.none) &&
            response.statusCode == 200;
  } catch (e) {
    basiraOnline.value = false;

    debugPrint('BASIRA Connection Error: $e');
  } finally {
    basiraConnectionChecking = false;
    basiraConnectionFuture = null;
  }
}

Timer? basiraConnectionTimer;

StreamSubscription<List<ConnectivityResult>>? basiraConnectionSubscription;

bool? basiraPreviousConnection;

String normalizeOfflineCommand(String text) {
  return text
      .toLowerCase()
      .replaceAll(RegExp(r'[ًٌٍَُِّْـ]'), '')
      .replaceAll(RegExp(r'[أإآ]'), 'ا')
      .replaceAll('ة', 'ه')
      .replaceAll('ى', 'ي')
      .replaceAll(RegExp(r'[^\u0600-\u06FFa-z0-9\s]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}
Future<void> startBasiraOfflineListening() async {
  if (basiraOfflineListening ||
      basiraOfflineSpeech.isListening ||
      basiraAssistantRecording ||
      basiraEmergencyActive) {
    return;
  }

  basiraOfflineListening = true;
  basiraOfflineListeningState.value = true;

  bool listeningStarted = false;

  try {
    final ready = await initializeBasiraOfflineSpeech();

    if (basiraEmergencyActive) return;

    if (!ready) {
      await speakVisionGuide(
        'التعرف الصوتي المحلي غير متاح على هذا الجهاز',
      );
      return;
    }

    await visionGuideTts.stop();

    if (basiraEmergencyActive ||
        basiraAssistantRecording) {
      return;
    }

    await basiraOfflineSpeech.listen(
      localeId: basiraOfflineLocale,
      listenFor: const Duration(seconds: 10),
      pauseFor: const Duration(seconds: 3),
      listenOptions: stt.SpeechListenOptions(
        onDevice: true,
        partialResults: false,
        cancelOnError: true,
      ),
      onResult: (result) async {
        if (!result.finalResult ||
            basiraEmergencyActive) {
          return;
        }

        await basiraOfflineSpeech.stop();

        basiraOfflineListening = false;
        basiraOfflineListeningState.value = false;

        if (basiraEmergencyActive) return;

        await handleOfflineCommand(
          result.recognizedWords,
        );
      },
    );

    if (basiraEmergencyActive) {
      await basiraOfflineSpeech.cancel();
      return;
    }

    listeningStarted = basiraOfflineSpeech.isListening;
  } catch (e) {
    debugPrint('Offline Listening Error: $e');

    if (!basiraEmergencyActive) {
      await speakVisionGuide(
        'تعذر تشغيل التعرف الصوتي المحلي',
      );
    }
  } finally {
    if (!listeningStarted) {
      basiraOfflineListening = false;
      basiraOfflineListeningState.value = false;
    }
  }
}

Future<void> handleOfflineCommand(String text) async {
  final command = normalizeOfflineCommand(text);

  if (command.isEmpty) return;

  if ([
    'الساعه كام',
    'كم الساعه',
    'الوقت كام',
    'الساعه دلوقتي كام',
  ].contains(command)) {
    final now = DateTime.now();

    final hour = now.hour % 12 == 0 ? 12 : now.hour % 12;

    final period = now.hour < 12 ? 'صباحا' : 'مساء';

    await speakVisionGuide('الساعة الآن $hour و${now.minute} دقيقة $period');

    return;
  }

  if ([
    'انا بخير',
    'انا كويس',
    'انا تمام',
    'الغاء الطوارئ',
    'الغي الطوارئ',
  ].contains(command)) {
    if (basiraEmergencyActive && basiraCancelEmergency != null) {
      basiraCancelEmergency?.call();
    } else {
      await speakVisionGuide('لا يوجد تنبيه طوارئ نشط حاليا');
    }

    return;
  }

  await speakVisionGuide('هذا الأمر غير متاح في الوضع المحلي حاليا');
}

bool basiraAutoWakeEnabled = false;
bool basiraAutoWakeListening = false;
bool basiraAutoWakeProcessing = false;

int basiraAutoWakeSession = 0;

final ValueNotifier<bool> basiraAutoWakeState = ValueNotifier<bool>(false);

bool isBasiraWakeWord(String text) {
  final normalized = text
      .toLowerCase()
      .replaceAll(RegExp(r'[\u064B-\u065F\u0670]'), '')
      .replaceAll(RegExp(r'[أإآ]'), 'ا')
      .replaceAll('ة', 'ه')
      .replaceAll(RegExp(r'[^\u0621-\u064A a-z]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  const phrases = [
    'يا بصيره',
    'يا بسيره',
    'يا بصيرا',
    'يا باسيرا',
    'يا basira',
    'hey basira',
  ];

  return phrases.any((phrase) => normalized == phrase);
}

Future<void> stopBasiraAutoWake() async {
  basiraAutoWakeEnabled = false;
  basiraAutoWakeSession++;

  basiraAutoWakeState.value = false;

  try {
    if (basiraAutoWakeListening && !basiraEmergencyActive) {
      await basiraOfflineSpeech.cancel();
    }
  } catch (e) {
    debugPrint('Auto Wake Stop Error: $e');
  } finally {
    basiraAutoWakeListening = false;
  }
}

Future<bool> listenForBasiraWakeWord() async {
  if (!basiraAutoWakeEnabled ||
      basiraAutoWakeListening ||
      basiraAutoWakeProcessing ||
      basiraEmergencyActive ||
      basiraHybridRecording ||
      basiraAssistantRecording ||
      basiraAssistantStarting ||
      basiraOfflineListening ||
      basiraOfflineSpeech.isListening) {
    return false;
  }

  final session = ++basiraAutoWakeSession;

  basiraAutoWakeListening = true;

  bool detected = false;

  try {
    final ready = await initializeBasiraOfflineSpeech();

    if (!ready ||
        !basiraAutoWakeEnabled ||
        basiraEmergencyActive ||
        session != basiraAutoWakeSession) {
      return false;
    }

    await basiraOfflineSpeech.listen(
      localeId: basiraOfflineLocale,
      listenFor: const Duration(seconds: 10),
      pauseFor: const Duration(seconds: 3),
      listenOptions: stt.SpeechListenOptions(
        onDevice: false,
        partialResults: true,
        cancelOnError: true,
      ),
      onResult: (result) {
        debugPrint('AUTO WAKE TEXT: ${result.recognizedWords}');
        debugPrint('AUTO WAKE FINAL: ${result.finalResult}');
        if (!basiraAutoWakeEnabled ||
            basiraEmergencyActive ||
            session != basiraAutoWakeSession ||
            !result.finalResult) {
          return;
        }

        if (isBasiraWakeWord(result.recognizedWords)) {
          detected = true;
        }
      },
    );

    final timer = Stopwatch()..start();

    while (timer.elapsedMilliseconds < 12000) {
      if (!basiraAutoWakeEnabled ||
          basiraEmergencyActive ||
          session != basiraAutoWakeSession) {
        return false;
      }

      if (detected) break;

      await Future.delayed(const Duration(milliseconds: 100));
    }

    return detected &&
        basiraAutoWakeEnabled &&
        !basiraEmergencyActive &&
        session == basiraAutoWakeSession;
  } catch (e) {
    debugPrint('Auto Wake Listening Error: $e');
    return false;
  } finally {
    if (session == basiraAutoWakeSession) {
      try {
        if (!basiraEmergencyActive) {
          await basiraOfflineSpeech.cancel();
        }
      } catch (e) {
        debugPrint('Auto Wake Cleanup Error: $e');
      }

      basiraAutoWakeListening = false;
    }
  }
}

Future<void> runBasiraAutoWakeLoop(
    Future<void> Function() onWake,
    ) async {
  if (basiraAutoWakeEnabled) return;

  basiraAutoWakeEnabled = true;
  basiraAutoWakeState.value = true;

  try {
    await startBasiraBackgroundService();

    while (basiraAutoWakeEnabled) {
      if (basiraEmergencyActive ||
          basiraHybridRecording ||
          basiraAssistantRecording ||
          basiraAssistantStarting ||
          basiraOfflineListening ||
          basiraAutoWakeProcessing) {
        await Future.delayed(
          const Duration(milliseconds: 500),
        );
        continue;
      }

      final detected = await listenForBasiraWakeWord();

      if (!basiraAutoWakeEnabled) break;

      if (detected && !basiraEmergencyActive) {
        basiraAutoWakeProcessing = true;

        try {
          await onWake();
        } finally {
          basiraAutoWakeProcessing = false;
        }
      }

      await Future.delayed(const Duration(seconds: 1));
    }
  } catch (e) {
    debugPrint('Auto Wake Loop Error: $e');
  } finally {
    basiraAutoWakeEnabled = false;
    basiraAutoWakeProcessing = false;
    basiraAutoWakeState.value = false;

    await stopBasiraBackgroundService();
  }
}

Future<void> startBasiraOfflineEmergencyListening() async {
  if (!basiraEmergencyActive ||
      basiraOfflineEmergencyListening ||
      basiraAssistantRecording ||
      basiraAssistantStarting ||
      basiraOfflineSpeech.isListening) {
    return;
  }

  basiraOfflineEmergencyListening = true;

  final session = ++basiraOfflineEmergencySession;
  final cancelEmergency = basiraCancelEmergency;

  bool isValidSession() {
    return basiraEmergencyActive &&
        basiraOfflineEmergencySession == session &&
        basiraCancelEmergency == cancelEmergency;
  }

  try {
    final ready = await initializeBasiraOfflineSpeech();

    if (!ready || !isValidSession()) return;

    await basiraOfflineSpeech.listen(
      localeId: basiraOfflineLocale,
      listenFor: const Duration(seconds: 10),
      pauseFor: const Duration(seconds: 3),
      listenOptions: stt.SpeechListenOptions(
        onDevice: true,
        partialResults: false,
        cancelOnError: true,
      ),
      onResult: (result) async {
        if (!result.finalResult || !isValidSession()) {
          return;
        }

        final command = normalizeOfflineCommand(result.recognizedWords);

        final cancelCommands = [
          'انا بخير',
          'انا كويس',
          'انا تمام',
          'الغاء الطوارئ',
          'الغي الطوارئ',
          'وقف الطوارئ',
        ];

        if (cancelCommands.any(
              (phrase) => normalizeOfflineCommand(phrase) == command,
        )) {
          await basiraOfflineSpeech.stop();

          if (isValidSession()) {
            cancelEmergency?.call();
          }
        }
      },
    );

    if (!isValidSession()) return;

    for (int i = 0; i < 120; i++) {
      if (!isValidSession()) break;

      if (i > 10 && !basiraOfflineSpeech.isListening) {
        break;
      }

      await Future.delayed(const Duration(milliseconds: 100));
    }
  } catch (e) {
    debugPrint('Offline Emergency Speech Error: $e');
  } finally {
    if (basiraOfflineEmergencySession == session) {
      try {
        await basiraOfflineSpeech.cancel();
      } catch (e) {
        debugPrint('Offline Emergency Cleanup Error: $e');
      }

      basiraOfflineEmergencyListening = false;
      basiraOfflineListening = false;
      basiraOfflineListeningState.value = false;
    }
  }
}

Future<bool> requireBasiraOnline() async {
  if (basiraOnline.value != true) {
    await checkBasiraConnection();
  }

  if (basiraOnline.value == true) {
    return true;
  }

  await speakVisionGuide(
    'هذه الخدمة تحتاج إلى الاتصال بالسيرفر. '
        'يمكنك استخدام الوظائف المحلية حاليًا.',
  );

  return false;
}

void announceBasiraConnection() {
  final online = basiraOnline.value;

  if (online == null) return;

  final previous = basiraPreviousConnection;
  basiraPreviousConnection = online;

  if (previous == online || previous == null) return;

  if (basiraEmergencyActive ||
      basiraAssistantRecording ||
      basiraAssistantStarting ||
      basiraOfflineListening ||
      basiraOfflineEmergencyListening ||
      basiraOfflineSpeech.isListening) {
    return;
  }

  if (online) {
    speakVisionGuide('تم استعادة الاتصال. خدمات بصيرة متاحة الآن');
  } else {
    speakVisionGuide(
      'الاتصال بالسيرفر غير متاح. يمكنك استخدام الوظائف المحلية',
    );
  }
}

void initializeBasiraConnection() {
  basiraOnline.removeListener(announceBasiraConnection);
  basiraOnline.addListener(announceBasiraConnection);

  basiraConnectionSubscription?.cancel();
  basiraConnectionTimer?.cancel();

  basiraConnectionSubscription = basiraConnectivity.onConnectivityChanged
      .listen(
        (results) async {
      if (results.contains(ConnectivityResult.none)) {
        basiraOnline.value = false;
        return;
      }

      await checkBasiraConnection();

      if (basiraOnline.value != true) {
        await checkBasiraConnection();
      }
    },
    onError: (error) {
      basiraOnline.value = false;
      debugPrint('Connectivity monitoring error: $error');
    },
  );

  basiraConnectionTimer = Timer.periodic(const Duration(seconds: 30), (_) {
    checkBasiraConnection();
  });

  checkBasiraConnection();
}

const String basiraApiKey = String.fromEnvironment('BASIRA_API_KEY');

Map<String, String> get basiraHeaders => {'X-API-Key': basiraApiKey};
final FlutterTts visionGuideTts = FlutterTts();
// Local voice is the default so every spoken feature works without Groq TTS.
final ValueNotifier<bool> basiraLocalVoiceOnly = ValueNotifier<bool>(true);

Future<void> initializeVisionGuideTts() async {
  await visionGuideTts.setLanguage('ar-EG');
  await visionGuideTts.setSpeechRate(0.45);
  await visionGuideTts.setPitch(1.0);
  await visionGuideTts.setVolume(1.0);
}

Future<void> speakVisionGuide(String text) async {
  if (text.trim().isEmpty) return;

  await visionGuideTts.stop();

  await visionGuideTts.awaitSpeakCompletion(true);

  await visionGuideTts.speak(text);
}

// Shared cloud TTS cooldown. Local alerts keep using Flutter TTS directly.
DateTime? _basiraGroqRetryAt;
bool _basiraGroqRequestInProgress = false;

Duration _basiraGroqRetryDelay(http.Response response) {
  final header = response.headers['retry-after'];
  final seconds = int.tryParse(header ?? '');
  if (seconds != null && seconds > 0) return Duration(seconds: seconds);
  if (header != null) {
    try {
      final delay = HttpDate.parse(header).difference(DateTime.now());
      if (delay > Duration.zero) return delay;
    } catch (_) {}
  }
  final match = RegExp(
    r'try again in\s+(?:(\d+)h)?\s*(?:(\d+)m)?\s*(?:(\d+(?:\.\d+)?)s)?',
    caseSensitive: false,
  ).firstMatch(response.body);
  if (match != null) {
    final delay = Duration(
      hours: int.tryParse(match.group(1) ?? '') ?? 0,
      minutes: int.tryParse(match.group(2) ?? '') ?? 0,
      seconds: (double.tryParse(match.group(3) ?? '') ?? 0).ceil(),
    );
    if (delay > Duration.zero) return delay;
  }
  // Render may wrap a provider 429 as 502 without exposing Retry-After.
  return const Duration(minutes: 1);
}

Future<http.Response> requestBasiraGroqTts(String text) async {
  final retryAt = _basiraGroqRetryAt;
  if (basiraLocalVoiceOnly.value ||
      basiraOnline.value == false ||
      basiraEmergencyActive ||
      _basiraGroqRequestInProgress ||
      (retryAt != null && DateTime.now().isBefore(retryAt))) {
    throw StateError('Cloud TTS unavailable; use local TTS');
  }
  _basiraGroqRequestInProgress = true;
  try {
    final response = await http.post(
      Uri.parse('$visionGuideServer/speak'),
      headers: {...basiraHeaders, 'Content-Type': 'application/json'},
      body: jsonEncode({'text': text}),
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode == 429 || response.statusCode >= 500) {
      _basiraGroqRetryAt = DateTime.now().add(_basiraGroqRetryDelay(response));
      debugPrint('BASIRA cloud TTS retry after: $_basiraGroqRetryAt');
    }
    return response;
  } catch (e) {
    _basiraGroqRetryAt = DateTime.now().add(const Duration(minutes: 1));
    rethrow;
  } finally {
    _basiraGroqRequestInProgress = false;
  }
}

Future<void> requestCallPermissions() async {
  await [Permission.phone, Permission.contacts].request();
}

Future<String> prepareEmergencyMessage() async {
  String locationLink = 'تعذر تحديد الموقع';

  try {
    Position position = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(accuracy: LocationAccuracy.high),
    ).timeout(const Duration(seconds: 10));

    locationLink =
    'https://maps.google.com/?q='
        '${position.latitude},${position.longitude}';
  } catch (e) {
    debugPrint('Emergency Location Error: $e');
  }

  final now = DateTime.now();

  return 'تنبيه طوارئ من BASIRA\n'
      'تم اكتشاف سقوط محتمل للمستخدم.\n'
      'يرجى الاطمئنان عليه فوراً.\n'
      'الموقع: $locationLink\n'
      'الوقت: $now';
}

Future<void> sendEmergencySMS() async {
  const channel = MethodChannel('basira/calls');

  const String emergencyNumber = '01508804739';

  try {
    final permission = await Permission.sms.request();

    if (!permission.isGranted) {
      await speakVisionGuide('لم يتم منح صلاحية إرسال الرسائل');
      return;
    }

    final message = await prepareEmergencyMessage();

    final success = await channel.invokeMethod<bool>('sendEmergencySMS', {
      'number': emergencyNumber,
      'message': message,
    });

    if (success == true) {
      await speakVisionGuide('تم طلب إرسال رسالة الطوارئ');
    }
  } catch (e) {
    debugPrint('Emergency SMS Error: $e');

    await speakVisionGuide('تعذر إرسال رسالة الطوارئ');
  }
}

Future<void> makeEmergencyCall() async {
  const channel = MethodChannel('basira/calls');

  const String emergencyNumber = '01508804739';

  try {
    await speakVisionGuide('جاري الاتصال بجهة الطوارئ');

    await channel.invokeMethod('emergencyCall', {'number': emergencyNumber});
  } catch (e) {
    debugPrint('Emergency Call Error: $e');
    await speakVisionGuide('تعذر إجراء مكالمة الطوارئ');
  }
}

Future<void> configureNativeApiKey() async {
  const channel = MethodChannel('basira/calls');

  try {
    await channel.invokeMethod('configureApiKey', {'apiKey': basiraApiKey});
  } catch (e) {
    debugPrint('API Configuration Error: $e');
  }
}

final FaceRecognitionService faceRecognitionService = FaceRecognitionService();

@pragma('vm:entry-point')
void basiraBackgroundCallback() {
  FlutterForegroundTask.setTaskHandler(BasiraBackgroundTask());
}

class BasiraBackgroundTask extends TaskHandler {
  @override
  Future<void> onStart(
      DateTime timestamp,
      TaskStarter starter,
      ) async {}

  @override
  void onRepeatEvent(DateTime timestamp) {}

  @override
  Future<void> onDestroy(
      DateTime timestamp,
      bool isTimeout,
      ) async {}
}
void initializeBasiraBackgroundService() {
  FlutterForegroundTask.init(
    androidNotificationOptions: AndroidNotificationOptions(
      channelId: 'basira_background',
      channelName: 'BASIRA Voice Assistant',
      channelDescription: 'تشغيل المساعد الصوتي في الخلفية',
      onlyAlertOnce: true,
    ),
    iosNotificationOptions: const IOSNotificationOptions(
      showNotification: false,
      playSound: false,
    ),
    foregroundTaskOptions: ForegroundTaskOptions(
      eventAction: ForegroundTaskEventAction.repeat(5000),
      autoRunOnBoot: false,
      autoRunOnMyPackageReplaced: false,
      allowWakeLock: true,
      allowWifiLock: true,
    ),
  );
}
Future<void> startBasiraBackgroundService() async {
  if (await FlutterForegroundTask.isRunningService) return;

  await FlutterForegroundTask.startService(
    serviceId: 100,
    notificationTitle: 'BASIRA',
    notificationText: 'المساعد الصوتي يعمل في الخلفية',
    callback: basiraBackgroundCallback,
  );

  if (!await FlutterForegroundTask.isRunningService) {
    throw Exception('تعذر تشغيل خدمة بصيرة');
  }
}

Future<void> stopBasiraBackgroundService() async {
  if (await FlutterForegroundTask.isRunningService) {
    await FlutterForegroundTask.stopService();
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  FlutterForegroundTask.initCommunicationPort();
  initializeBasiraBackgroundService();
  initializeBasiraConnection();

  await configureNativeApiKey();
  await requestCallPermissions();

  await initializeVisionGuideTts();

  try {
    await SmartReminder.initialize();
  } catch (e) {
    debugPrint('Smart Reminder Error: $e');
  }

  try {
    await faceRecognitionService.initialize();
    debugPrint('FACE MODEL LOADED SUCCESSFULLY');
  } catch (e) {
    debugPrint('Face Recognition Model Error: $e');
  }

  runApp(const VisionGuideApp());
}

const Color bgColor = Color(0xFF0B1220);
const Color cardColor = Color(0xFF172337);
const Color primaryColor = Color(0xFF20D6B0);
const Color secondaryColor = Color(0xFF8B9BB4);

class VisionGuideApp extends StatelessWidget {
  const VisionGuideApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'VisionGuide',
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        scaffoldBackgroundColor: bgColor,
        colorScheme: ColorScheme.fromSeed(
          seedColor: primaryColor,
          brightness: Brightness.dark,
        ),
        fontFamily: 'Roboto',
      ),
      home: const MainScreen(),
    );
  }
}

class MainScreen extends StatefulWidget {
  const MainScreen({super.key});

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> {
  int selectedIndex = 0;

  final List<Widget> pages = const [
    HomePage(),
    FeaturesPage(),
    AssistantPage(),
    SmartReminderPage(),
    SettingsPage(),
  ];

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        body: SafeArea(
          child: Column(
            children: [
              ValueListenableBuilder<bool?>(
                valueListenable: basiraOnline,
                builder: (context, online, child) {
                  final color = online == null
                      ? Colors.orange
                      : online
                      ? Colors.green
                      : Colors.red;

                  final status = online == null
                      ? 'جاري التحقق من الاتصال'
                      : online
                      ? 'متصل بسيرفر BASIRA'
                      : 'السيرفر غير متاح - الوضع المحلي';

                  return Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      vertical: 8,
                      horizontal: 12,
                    ),
                    color: color.withValues(alpha: 0.12),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          online == null
                              ? Icons.sync
                              : online
                              ? Icons.cloud_done
                              : Icons.cloud_off,
                          color: color,
                          size: 18,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          status,
                          style: TextStyle(
                            color: color,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
              Expanded(
                child: IndexedStack(index: selectedIndex, children: pages),
              ),
            ],
          ),
        ),
        bottomNavigationBar: NavigationBar(
          backgroundColor: const Color(0xFF111C2D),
          indicatorColor: primaryColor.withValues(alpha: 0.18),
          selectedIndex: selectedIndex,
          onDestinationSelected: (index) {
            setState(() => selectedIndex = index);
          },
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.home_outlined),
              selectedIcon: Icon(Icons.home, color: primaryColor),
              label: 'الرئيسية',
            ),
            NavigationDestination(
              icon: Icon(Icons.grid_view_rounded),
              label: 'المميزات',
            ),
            NavigationDestination(
              icon: Icon(Icons.mic_none_rounded),
              label: 'المساعد',
            ),
            NavigationDestination(
              icon: Icon(Icons.alarm_rounded),
              label: 'المواعيد',
            ),
            NavigationDestination(
              icon: Icon(Icons.settings_outlined),
              label: 'الإعدادات',
            ),
          ],
        ),
      ),
    );
  }
}

// ================= HOME PAGE =================

class HomePage extends StatelessWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: primaryColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(15),
                ),
                child: const Icon(
                  Icons.visibility_rounded,
                  color: primaryColor,
                  size: 29,
                ),
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'VisionGuide',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 0.5,
                      ),
                    ),
                    Text(
                      'مساعدك الذكي في كل خطوة',
                      style: TextStyle(fontSize: 12, color: secondaryColor),
                    ),
                  ],
                ),
              ),
              IconButton(
                onPressed: () {},
                tooltip: 'الإشعارات',
                icon: const Icon(
                  Icons.notifications_none_rounded,
                  color: Colors.white70,
                  size: 27,
                ),
              ),
            ],
          ),

          const SizedBox(height: 30),

          const Text(
            'أهلاً بيك 👋',
            style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 7),
          const Text(
            'إزاي نقدر نساعدك النهارده؟',
            style: TextStyle(fontSize: 16, color: secondaryColor),
          ),

          const SizedBox(height: 24),

          // Main AI Card
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(26),
              gradient: const LinearGradient(
                colors: [Color(0xFF087F78), Color(0xFF164B59)],
                begin: Alignment.topRight,
                end: Alignment.bottomLeft,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Icons.auto_awesome_rounded,
                  color: Colors.white,
                  size: 34,
                ),
                const SizedBox(height: 18),
                const Text(
                  'الرؤية الذكية',
                  style: TextStyle(fontSize: 23, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                const Text(
                  'خلّي التطبيق يساعدك تفهم العالم اللي حواليك.',
                  style: TextStyle(fontSize: 14, color: Colors.white70),
                ),
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) => const AIVisionPage(),
                        ),
                      );
                    },
                    icon: const Icon(Icons.arrow_back_rounded),
                    label: const Text(
                      'ابدأ الآن',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: const Color(0xFF087F78),
                      padding: const EdgeInsets.symmetric(vertical: 15),
                    ),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 30),

          const SectionTitle(
            title: 'الخدمات الرئيسية',
            subtitle: 'اختار الخدمة اللي محتاجها',
          ),

          const SizedBox(height: 16),

          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisSpacing: 13,
            mainAxisSpacing: 13,
            childAspectRatio: 1.05,
            children: [
              FeatureCard(
                title: 'اكتشاف العوائق',
                subtitle: 'تجنب الاصطدام',
                icon: Icons.radar_rounded,
                color: const Color(0xFF35C6B1),
                onTap: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => const ObstaclesPage(),
                    ),
                  );
                },
              ),

              FeatureCard(
                title: 'قارئ العملات',
                subtitle: 'اعرف قيمة العملة',
                icon: Icons.payments_outlined,
                color: const Color(0xFFFFC46B),
                onTap: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => const AIVisionPage(),
                    ),
                  );
                },
              ),

              FeatureCard(
                title: 'التعرف على الأشخاص',
                subtitle: 'التعرف على الأشخاص من حولك',
                icon: Icons.people_outline,
                color: const Color(0xFF80CBC4),
                onTap: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(builder: (context) => const PeoplePage()),
                  );
                },
              ),

              FeatureCard(
                title: 'مساعد المرور',
                subtitle: 'المساعدة في فهم الطريق وإشارات المرور',
                icon: Icons.traffic_rounded,
                color: const Color(0xFFEF9A9A),
                onTap: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => const TrafficPage(),
                    ),
                  );
                },
              ),

              FeatureCard(
                title: 'الملاحة',
                subtitle: 'المساعدة في تحديد الاتجاهات',
                icon: Icons.navigation_rounded,
                color: const Color(0xFF90CAF9),
                onTap: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => const NavigationPage(),
                    ),
                  );
                },
              ),

              FeatureCard(
                title: 'المساعدة الداخلية',
                subtitle: 'التعرف على الأماكن داخل المباني',
                icon: Icons.meeting_room_outlined,
                color: const Color(0xFFCE93D8),
                onTap: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(builder: (context) => const IndoorPage()),
                  );
                },
              ),
            ],
          ),

          const SizedBox(height: 26),

          // Emergency Button
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () => makeEmergencyCall(),
              icon: const Icon(Icons.sos_rounded, size: 25),
              label: const Text(
                'طلب المساعدة في حالة الطوارئ',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
              ),
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFFFF7777),
                side: const BorderSide(color: Color(0xFFFF7777)),
                padding: const EdgeInsets.symmetric(vertical: 18),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(17),
                ),
              ),
            ),
          ),

          const SizedBox(height: 15),

          const Center(
            child: Text(
              'VisionGuide • Technology for a better life',
              style: TextStyle(color: secondaryColor, fontSize: 11),
            ),
          ),
        ],
      ),
    );
  }
}

// ================= FEATURES PAGE =================

class FeaturesPage extends StatelessWidget {
  const FeaturesPage({super.key});

  @override
  Widget build(BuildContext context) {
    final features = [
      ('الرؤية الذكية', 'وصف المشهد والأشياء', Icons.camera_alt_rounded),
      ('اكتشاف العوائق', 'تحديد اتجاه العائق', Icons.radar_rounded),
      ('قارئ العملات', 'التعرف على النقود المصرية', Icons.payments_outlined),
      ('مساعد المرور', 'التعرف على الإشارات', Icons.traffic_rounded),
      ('التعرف على الأشخاص', 'الوجوه المألوفة', Icons.face_rounded),
      (
      'إدارة الأشخاص المعروفين',
      'تسجيل وحذف الوجوه المألوفة',
      Icons.people_alt_rounded,
      ),
      ('المساعدة الداخلية', 'الأبواب والسلالم', Icons.meeting_room_rounded),
      ('الملاحة', 'المساعدة في الوصول', Icons.map_rounded),
      ('المساعد الصوتي', 'التحكم بالصوت', Icons.mic_rounded),
    ];

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const Text(
          'كل المميزات',
          style: TextStyle(fontSize: 27, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        const Text(
          'كل أدوات VisionGuide في مكان واحد',
          style: TextStyle(color: secondaryColor, fontSize: 15),
        ),
        const SizedBox(height: 24),
        ...features.map(
              (feature) => Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: FeatureListTile(
              title: feature.$1,
              subtitle: feature.$2,
              icon: feature.$3,
              onTap: () {
                if (feature.$1 == 'إدارة الأشخاص المعروفين') {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) =>
                          KnownPeoplePage(service: faceRecognitionService),
                    ),
                  );
                } else {
                  openFeature(context, feature.$1, feature.$2, feature.$3);
                }
              },
            ),
          ),
        ),
      ],
    );
  }
}

// ================= VOICE ASSISTANT PAGE =================

class AssistantPage extends StatefulWidget {
  const AssistantPage({super.key});

  @override
  State<AssistantPage> createState() => _AssistantPageState();
}

class _AssistantPageState extends State<AssistantPage> {
  final AudioRecorder _recorder = AudioRecorder();
  final AudioPlayer _player = AudioPlayer();

  bool _listening = false;
  bool _loading = false;
  bool _playing = false;

  String _recognizedText = 'اضغط على الميكروفون وتحدث معي';
  String _reply = 'أنا VisionGuide، مساعدك الذكي';

  String? _audioPath;

  @override
  void initState() {
    super.initState();

    basiraStopAssistantRecording = () async {
      if (!mounted) return;

      try {
        if (await _recorder.isRecording()) {
          await _recorder.cancel();
        }

        basiraAssistantRecording = false;

        if (mounted) {
          setState(() {
            _listening = false;
            _loading = false;
            _recognizedText = 'تم إيقاف التسجيل بسبب تنبيه الطوارئ';
            _reply = 'الأولوية الآن لنظام الطوارئ';
          });
        }
      } catch (e) {
        debugPrint('Emergency Stop Assistant Error: $e');
        rethrow;
      }
    };

    _player.onPlayerComplete.listen((_) {
      if (mounted) {
        setState(() => _playing = false);
      }
    });
  }

  Future<void> _handleAutomaticWake() async {
    if (!mounted ||
        !basiraAutoWakeEnabled ||
        basiraEmergencyActive ||
        basiraHybridRecording ||
        basiraAssistantRecording ||
        basiraAssistantStarting ||
        _loading) {
      return;
    }

    if (!await requireBasiraOnline()) return;

    if (!mounted || !basiraAutoWakeEnabled || basiraEmergencyActive) {
      return;
    }

    setState(() {
      _recognizedText = 'يا بصيرة';
      _reply = 'تم التنشيط تلقائياً';
    });

    await speakVisionGuide('أيوه، أنا معاك');

    if (!mounted || !basiraAutoWakeEnabled || basiraEmergencyActive) {
      return;
    }

    await _recordAutomaticCommand();
  }

  Future<void> _recordAutomaticCommand() async {
    if (!mounted ||
        basiraEmergencyActive ||
        basiraHybridRecording ||
        basiraAssistantRecording ||
        basiraAssistantStarting ||
        basiraOfflineListening ||
        _loading ||
        _playing ||
        basiraOnline.value != true) {
      return;
    }

    try {
      await _startListening();

      if (!mounted ||
          basiraEmergencyActive ||
          !basiraAssistantRecording) {
        return;
      }

      final timer = Stopwatch()..start();

      int lastSpeechTime = 0;
      bool speechDetected = false;

      const double silenceThreshold = -40.0;
      const int silenceDuration = 2000;
      const int maxRecordingDuration = 20000;
      const int initialWaitDuration = 5000;

      while (timer.elapsedMilliseconds < maxRecordingDuration) {
        if (!mounted ||
            basiraEmergencyActive ||
            !basiraAssistantRecording) {
          return;
        }

        final amplitude = await _recorder.getAmplitude();

        final currentTime = timer.elapsedMilliseconds;

        if (amplitude.current > silenceThreshold) {
          speechDetected = true;
          lastSpeechTime = currentTime;
        }

        if (speechDetected &&
            currentTime - lastSpeechTime >= silenceDuration) {
          break;
        }

        if (!speechDetected &&
            currentTime >= initialWaitDuration) {
          break;
        }

        await Future.delayed(
          const Duration(milliseconds: 100),
        );
      }

      if (mounted &&
          !basiraEmergencyActive &&
          basiraAssistantRecording) {
        await _stopListening();
      }
    } catch (e) {
      if (mounted && !basiraEmergencyActive) {
        _showError('تعذر تسجيل السؤال تلقائياً: $e');
      }
    }
  }

  Future<void> _startHybridListening() async {
    if (!mounted ||
        basiraAutoWakeEnabled ||
        basiraEmergencyActive ||
        basiraHybridRecording ||
        basiraAssistantRecording ||
        basiraAssistantStarting ||
        basiraOfflineListening ||
        _loading) {
      return;
    }

    basiraHybridRecording = true;
    basiraAssistantStarting = true;

    String? audioPath;
    bool startAutomaticCommand = false;

    try {
      if (!await requireBasiraOnline()) return;

      if (!await _recorder.hasPermission()) {
        _showError('من فضلك اسمح باستخدام الميكروفون');
        return;
      }

      final directory = await getTemporaryDirectory();

      audioPath = '${directory.path}/basira_hybrid_phone.wav';

      await _player.stop();
      await visionGuideTts.stop();

      if (!mounted || basiraEmergencyActive) return;

      setState(() {
        _loading = true;
        _playing = false;
        _reply = 'جاري الاتصال بالنظارة...';
      });

      final stopwatch = Stopwatch()..start();

      final session = await createBasiraHybridSession();

      stopwatch.stop();

      if (session == null || !mounted || basiraEmergencyActive) {
        return;
      }

      final sessionId = session['session_id'];
      final duration = session['duration'];

      if (sessionId is! String ||
          duration is! num ||
          duration <= 0 ||
          duration > 5) {
        return;
      }

      basiraHybridSessionId = sessionId;

      setState(() {
        _reply = 'جاري مزامنة الميكروفونات...';
      });

      final ready = await waitForBasiraHybridStart(
        session,
        stopwatch.elapsedMilliseconds,
      );

      if (!ready || !mounted || basiraEmergencyActive) {
        return;
      }

      await _recorder.start(
        const RecordConfig(
          encoder: AudioEncoder.wav,
          sampleRate: 16000,
          numChannels: 1,
        ),
        path: audioPath,
      );

      basiraAssistantRecording = true;
      basiraAssistantStarting = false;

      if (!mounted || basiraEmergencyActive) return;

      setState(() {
        _listening = true;
        _recognizedText = 'المايكات بتسجل الآن';
        _reply = 'قول يا بصيرة';
      });

      final recordingTimer = Stopwatch()..start();

      while (recordingTimer.elapsedMilliseconds < (duration * 1000).round()) {
        if (!mounted || basiraEmergencyActive || !basiraAssistantRecording) {
          return;
        }

        await Future.delayed(const Duration(milliseconds: 50));
      }

      basiraAssistantStarting = true;

      final recordedPath = await _recorder.stop();

      basiraAssistantRecording = false;
      basiraAssistantStarting = false;

      if (!mounted || basiraEmergencyActive || recordedPath == null) {
        return;
      }

      setState(() {
        _listening = false;
        _reply = 'جاري تحليل تسجيل الميكروفونات...';
      });

      final uploaded = await uploadBasiraHybridPhoneAudio(
        sessionId,
        recordedPath,
      );

      if (!uploaded || !mounted || basiraEmergencyActive) {
        return;
      }

      final result = await waitForBasiraHybridResult(sessionId);

      if (!mounted || basiraEmergencyActive) return;

      if (result == null) {
        _showError('تعذر إكمال التسجيل المزدوج');
        return;
      }

      final wakeDetected = result['wake_detected'] == true;

      setState(() {
        _recognizedText = result['transcription']?.toString() ?? '';

        _reply = wakeDetected
            ? 'تم التعرف على كلمة التنشيط'
            : 'لم يتم التعرف على كلمة التنشيط';
      });

      if (wakeDetected && !basiraEmergencyActive) {
        await speakVisionGuide('أيوه، أنا معاك');

        startAutomaticCommand = mounted && !basiraEmergencyActive;
      }
    } catch (e) {
      if (mounted && !basiraEmergencyActive) {
        _showError('خطأ في التسجيل المزدوج: $e');
      }
    } finally {
      try {
        if (await _recorder.isRecording()) {
          await _recorder.cancel();
        }

        if (audioPath != null) {
          final file = File(audioPath);

          if (await file.exists()) {
            await file.delete();
          }
        }
      } catch (e) {
        debugPrint('Hybrid cleanup error: $e');
      }

      basiraAssistantRecording = false;
      basiraAssistantStarting = false;
      basiraHybridRecording = false;
      basiraHybridSessionId = null;

      if (mounted) {
        setState(() {
          _listening = false;
          _loading = false;
        });
      }
    }

    // Automatic command recording
    if (startAutomaticCommand && mounted && !basiraEmergencyActive) {
      await _recordAutomaticCommand();
    }
  }

  Future<void> _startListening() async {
    if (!mounted ||
        (basiraAutoWakeEnabled && !basiraAutoWakeProcessing) ||
        basiraAutoWakeListening ||
        basiraEmergencyActive ||
        basiraAssistantRecording ||
        basiraAssistantStarting ||
        basiraOfflineListening ||
        _loading) {
      return;
    }

    basiraAssistantStarting = true;

    try {
      if (basiraOnline.value != true) {
        await checkBasiraConnection();
      }

      if (!mounted || basiraEmergencyActive) {
        return;
      }

      if (basiraOnline.value != true) {
        await _player.stop();

        if (!mounted || basiraEmergencyActive) {
          return;
        }

        await startBasiraOfflineListening();
        return;
      }

      final hasPermission = await _recorder.hasPermission();

      if (!mounted || basiraEmergencyActive) {
        return;
      }

      if (!hasPermission) {
        _showError('من فضلك اسمح للتطبيق باستخدام الميكروفون');
        return;
      }

      final directory = await getTemporaryDirectory();

      _audioPath = '${directory.path}/visionguide_recording.wav';

      await _player.stop();

      if (!mounted || basiraEmergencyActive) {
        return;
      }

      await _recorder.start(
        const RecordConfig(
          encoder: AudioEncoder.wav,
          sampleRate: 16000,
          numChannels: 1,
        ),
        path: _audioPath!,
      );

      basiraAssistantRecording = true;

      if (!mounted || basiraEmergencyActive) {
        await _recorder.cancel();
        basiraAssistantRecording = false;
        return;
      }

      setState(() {
        _listening = true;
        _playing = false;
        _recognizedText = 'أنا بسمعك... اتكلم براحتك';
        _reply = 'مستني أسمعك';
      });
    } catch (e) {
      try {
        if (await _recorder.isRecording()) {
          await _recorder.cancel();
        }

        basiraAssistantRecording = false;
      } catch (cleanupError) {
        debugPrint('Recorder cleanup error: $cleanupError');
      }

      if (mounted && !basiraEmergencyActive) {
        _showError('تعذر تشغيل الميكروفون: $e');
      }
    } finally {
      basiraAssistantStarting = false;
    }
  }

  Future<void> _stopListening() async {
    if (basiraEmergencyActive || basiraAssistantStarting || _loading) {
      return;
    }

    if (basiraOfflineListening || basiraOfflineSpeech.isListening) {
      try {
        await basiraOfflineSpeech.stop();
      } catch (e) {
        debugPrint('Offline speech stop error: $e');
      } finally {
        basiraOfflineListening = false;
        basiraOfflineListeningState.value = false;

        if (mounted) {
          setState(() {
            _listening = false;
            _loading = false;
          });
        }
      }

      return;
    }

    if (!basiraAssistantRecording) {
      return;
    }

    basiraAssistantStarting = true;

    String? path;

    try {
      path = await _recorder.stop();

      basiraAssistantRecording = false;
      basiraAssistantStarting = false;

      if (!mounted || basiraEmergencyActive) {
        return;
      }

      setState(() {
        _listening = false;
        _loading = true;
        _recognizedText = 'تم تسجيل صوتك';
        _reply = 'جاري فهم كلامك...';
      });

      if (path == null) {
        throw Exception('لم يتم حفظ التسجيل');
      }

      if (basiraEmergencyActive) {
        return;
      }

      await _sendVoice(path);
    } catch (e) {
      if (mounted && !basiraEmergencyActive) {
        _showError('حصلت مشكلة أثناء التسجيل: $e');
      }
    } finally {
      try {
        if (basiraAssistantRecording && await _recorder.isRecording()) {
          await _recorder.cancel();
        }

        basiraAssistantRecording = false;

        if (path != null) {
          final file = File(path);

          if (await file.exists()) {
            await file.delete();
          }
        }
      } catch (e) {
        debugPrint('Recorder cleanup error: $e');
      }

      basiraAssistantStarting = false;

      if (mounted) {
        setState(() {
          _listening = false;
          _loading = false;
        });
      }
    }
  }

  Future<Map<String, dynamic>> _verifyHybridWake(
      String glassesPath,
      String phonePath,
      ) async {
    final request = http.MultipartRequest(
      'POST',
      Uri.parse('$visionGuideServer/mic/wake'),
    );

    request.headers.addAll(basiraHeaders);

    request.files.add(
      await http.MultipartFile.fromPath(
        'audio',
        glassesPath,
        contentType: MediaType('audio', 'wav'),
      ),
    );

    request.files.add(
      await http.MultipartFile.fromPath(
        'phone_audio',
        phonePath,
        contentType: MediaType('audio', 'wav'),
      ),
    );

    final response = await request.send().timeout(const Duration(seconds: 30));

    final body = await response.stream.bytesToString();

    if (response.statusCode != 200) {
      throw Exception('Hybrid microphone error: $body');
    }

    return Map<String, dynamic>.from(jsonDecode(body));
  }

  Future<void> _sendVoice(String path) async {
    if (!await requireBasiraOnline()) return;
    if (!mounted) return;

    try {
      final voiceUri = Uri.parse('$visionGuideServer/voice');

      final voiceRequest = http.MultipartRequest('POST', voiceUri);

      voiceRequest.headers.addAll(basiraHeaders);

      voiceRequest.files.add(
        await http.MultipartFile.fromPath(
          'audio',
          path,
          contentType: MediaType('audio', 'wav'),
        ),
      );

      final voiceResponse = await voiceRequest.send().timeout(
        const Duration(seconds: 90),
      );

      final voiceBody = await voiceResponse.stream.bytesToString();

      if (voiceResponse.statusCode != 200) {
        throw Exception(voiceBody);
      }

      final voiceData = jsonDecode(voiceBody);

      await _handleVoiceResponse(Map<String, dynamic>.from(voiceData));
    } catch (e) {
      if (!mounted) return;
      _showError('تعذر تنفيذ طلب BASIRA: $e');
    }
  }

  Future<Position> _voicePosition() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw Exception('GPS disabled');
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission != LocationPermission.always && permission != LocationPermission.whileInUse) {
      throw Exception('Location permission denied');
    }
    return Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(accuracy: LocationAccuracy.high),
    ).timeout(const Duration(seconds: 15));
  }

  Future<String> _voiceCamera(String action) async {
    cam.CameraController? controller;
    XFile? image;
    try {
      await speakVisionGuide('وجه كاميرا الموبايل ناحية الحاجة اللي عايز تعرفها');
      if (!mounted || basiraEmergencyActive) return '';
      final cameraPermission = await Permission.camera.request();
      if (!mounted || basiraEmergencyActive) return '';
      if (!cameraPermission.isGranted) return 'من فضلك اسمح باستخدام الكاميرا';
      final cameras = await cam.availableCameras();
      final back = cameras.where((c) => c.lensDirection == cam.CameraLensDirection.back);
      if (back.isEmpty) return 'الكاميرا الخلفية غير متاحة';
      controller = cam.CameraController(back.first, cam.ResolutionPreset.high, enableAudio: false);
      await controller.initialize();
      await Future.delayed(const Duration(milliseconds: 800));
      if (!mounted || basiraEmergencyActive) return '';
      final captured = await controller.takePicture();
      image = captured;
      await controller.dispose();
      controller = null;
      if (action == 'recognize_people') {
        final names = await faceRecognitionService.recognizeFacesInImage(image.path);
        if (names.isEmpty) return 'لم يتم اكتشاف أي وجه';
        return names.map((name) => name == null ? 'شخص غير معروف' : 'قد يكون هذا الشخص $name').join('. ');
      }
      final endpoint = const {
        'read_ocr': 'ocr',
        'read_currency': 'currency',
        'describe_traffic': 'traffic',
      }[action] ?? 'vision';
      final request = http.MultipartRequest('POST', Uri.parse('$visionGuideServer/$endpoint'));
      request.headers.addAll(basiraHeaders);
      request.files.add(await http.MultipartFile.fromPath('image', image.path, contentType: MediaType('image', 'jpeg')));
      final response = await http.Response.fromStream(await request.send()).timeout(const Duration(seconds: 45));
      if (response.statusCode != 200) throw Exception('Camera analysis failed');
      return jsonDecode(response.body)['reply']?.toString() ?? 'تعذر تحليل الصورة';
    } finally {
      await controller?.dispose();
      if (image != null) {
        try { await File(image.path).delete(); } catch (_) {}
      }
    }
  }

  Future<void> _runVoiceFeature(String action, Map<String, dynamic> data) async {
    if (!mounted || basiraEmergencyActive) return;
    String message;
    try {
      switch (action) {
        case 'list_reminders':
          message = await SmartReminder.todayAppointments();
          break;
        case 'get_time':
          final now = DateTime.now();
          final hour = now.hour % 12 == 0 ? 12 : now.hour % 12;
          message = 'الساعة $hour و${now.minute} دقيقة ${now.hour < 12 ? 'صباحا' : 'مساء'}، التاريخ ${now.day} شهر ${now.month} سنة ${now.year}';
          break;
        case 'get_location':
          final pos = await _voicePosition();
          message = 'تم تحديد موقعك بإحداثيات ${pos.latitude.toStringAsFixed(5)} و${pos.longitude.toStringAsFixed(5)}. سأفتح موقعك على الخريطة';
          if (!mounted || basiraEmergencyActive) return;
          final opened = await launchUrl(Uri.https('www.google.com', '/maps/search/', {'api':'1','query':'${pos.latitude},${pos.longitude}'}), mode: LaunchMode.externalApplication);
          if (!opened) message = 'تم تحديد الإحداثيات لكن تعذر فتح الخريطة';
          break;
        case 'navigate':
          final destination = data['destination']?.toString().trim() ?? '';
          if (destination.isEmpty) throw Exception('Missing destination');
          final pos = await _voicePosition();
          if (!mounted || basiraEmergencyActive) return;
          final opened = await launchUrl(Uri.https('www.google.com', '/maps/dir/', {'api':'1','origin':'${pos.latitude},${pos.longitude}','destination':destination,'travelmode':'walking'}), mode: LaunchMode.externalApplication);
          message = opened ? 'تم فتح الخرائط، تحقق من الوجهة قبل التحرك' : 'تعذر فتح الخرائط';
          break;
        case 'read_obstacles':
          final response = await http.get(Uri.parse('$visionGuideServer/sensors/latest'), headers: basiraHeaders).timeout(const Duration(seconds: 8));
          if (response.statusCode != 200) throw Exception('Sensor request failed');
          final body = jsonDecode(response.body);
          final age = body['age_seconds'];
          if (body['status'] != 'success' || age is! num || age > 5) {
            message = 'لا توجد قراءة حديثة من النظارة، لا تعتمد عليها للتحرك';
            break;
          }
          final sensor = body['data'];
          final distances = [sensor['sensor1_cm'], sensor['sensor2_cm']].whereType<num>().where((d) => d.isFinite && d > 0).toList()..sort();
          message = distances.isEmpty ? 'لا توجد قراءة مسافة صالحة' : 'أقرب مسافة مقاسة ${distances.first.round()} سنتيمتر';
          message += '. القياسات لا تضمن خلو الطريق من العوائق';
          break;
        default:
          message = await _voiceCamera(action);
      }
    } catch (e) {
      debugPrint('Voice feature error: $e');
      message = 'تعذر تنفيذ الطلب، تأكد من الصلاحيات والاتصال وحاول مرة تانية';
    }
    if (!mounted || basiraEmergencyActive || message.isEmpty) return;
    setState(() => _reply = message);
    await speakVisionGuide(message);
  }

  Future<void> _handleVoiceResponse(Map<String, dynamic> voiceData) async {
    try {
      if (!mounted) return;

      final action = voiceData['action']?.toString() ?? 'chat';
      debugPrint('BASIRA VOICE ACTION: $action');

      final transcription = voiceData['transcription']?.toString() ?? '';

      final answer = voiceData['reply']?.toString();

      if (answer == null || answer.trim().isEmpty) {
        throw Exception('لم يصل رد من BASIRA');
      }

      if (!mounted) return;

      setState(() {
        _recognizedText = transcription;
        _reply = answer;
      });

      const channel = MethodChannel('basira/calls');

      switch (action) {
        case 'list_reminders':
        case 'get_time':
        case 'get_location':
        case 'navigate':
        case 'read_obstacles':
        case 'read_ocr':
        case 'describe_scene':
        case 'recognize_people':
        case 'read_currency':
        case 'describe_traffic':
          await _runVoiceFeature(action, voiceData);
          return;
        case 'add_reminder':
          final title = voiceData['reminder_title']?.toString() ?? '';
          final timeText = voiceData['reminder_time']?.toString() ?? '';

          final appointmentTime = DateTime.tryParse(timeText)?.toLocal();

          if (title.trim().isEmpty ||
              appointmentTime == null ||
              !appointmentTime.isAfter(DateTime.now())) {
            await _speakReply(
              'من فضلك حدد اسم الموعد واليوم والساعة بشكل واضح',
            );
            return;
          }

          try {
            await SmartReminder.addVoiceAppointment(
              title: title,
              appointmentTime: appointmentTime,
            );

            const message =
                'تمام، سجلتلك الموعد وهفكرك بيه في الوقت المحدد';

            if (!mounted) return;

            setState(() => _reply = message);

            await _speakReply(message);
          } catch (e) {
            debugPrint('VOICE REMINDER ERROR: $e');

            if (!mounted) return;

            await _speakReply(
              'تعذر تسجيل الموعد، تأكد من صلاحيات التنبيهات',
            );
          }

          return;

        case 'cancel_emergency':
          if (basiraCancelEmergency != null) {
            basiraCancelEmergency!();
          } else {
            await speakVisionGuide('لا يوجد تنبيه طوارئ نشط');
          }
          return;
        case 'answer_call':
        case 'reject_call':
        case 'end_call':
          final methods = {
            'answer_call': 'answerCall',
            'reject_call': 'rejectCall',
            'end_call': 'endCall',
          };

          try {
            final success = await channel.invokeMethod<bool>(methods[action]!);

            if (success != true) {
              await speakVisionGuide('تعذر تنفيذ أمر المكالمة');
            }
          } on PlatformException catch (e) {
            await speakVisionGuide(e.message ?? 'تعذر تنفيذ أمر المكالمة');
          }

          return;

        case 'make_call':
          final contactName = voiceData['contact_name']?.toString() ?? '';

          if (contactName.trim().isEmpty) {
            await _speakReply('من فضلك حدد اسم الشخص');
            return;
          }

          final contacts = await channel.invokeMethod<List<dynamic>>(
            'findContact',
            {'name': contactName},
          );

          if (!mounted) return;

          if (contacts == null || contacts.isEmpty) {
            await _speakReply('لم أجد شخص باسم $contactName في جهات الاتصال');
            return;
          }

          if (contacts.length > 1) {
            await _speakReply('وجدت أكثر من نتيجة، من فضلك قل الاسم بالكامل');
            return;
          }

          final contact = Map<String, dynamic>.from(contacts.first as Map);

          final name = contact['name'].toString();
          final number = contact['number'].toString();

          await speakVisionGuide('هل تريد الاتصال ب $name؟');

          if (!mounted) return;

          final confirmed = await showDialog<bool>(
            context: context,
            builder: (dialogContext) => AlertDialog(
              title: const Text('تأكيد الاتصال'),
              content: Text('هل تريد الاتصال بـ $name؟'),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext, false),
                  child: const Text('إلغاء'),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext, true),
                  child: const Text('اتصال'),
                ),
              ],
            ),
          );

          if (confirmed == true && mounted) {
            await channel.invokeMethod('emergencyCall', {'number': number});
          }

          return;

        default:
          await _speakReply(answer);
      }
    } catch (e) {
      if (!mounted) return;
      _showError('تعذر تنفيذ طلب BASIRA: $e');
    }
  }

  Future<void> _speakReply(String answer) async {
    if (answer.trim().isEmpty || !mounted || basiraEmergencyActive) return;

    if (basiraLocalVoiceOnly.value) {
      try {
        await _player.stop();
        if (!mounted || basiraEmergencyActive) return;
        setState(() => _playing = true);
        await speakVisionGuide(answer);
      } catch (e) {
        if (mounted) _showError('تعذر تشغيل الصوت المحلي: $e');
      } finally {
        if (mounted) setState(() => _playing = false);
      }
      return;
    }

    try {
      await _player.stop();

      final response = await requestBasiraGroqTts(answer);

      debugPrint('GROQ TTS STATUS: ${response.statusCode}');
      debugPrint('GROQ AUDIO SIZE: ${response.bodyBytes.length}');
      debugPrint('GROQ CONTENT TYPE: ${response.headers['content-type']}');

      if (response.statusCode != 200) {
        debugPrint('GROQ ERROR BODY: ${response.body}');
      }
      if (response.statusCode != 200) {
        throw Exception('Groq TTS Error: ${response.statusCode}');
      }

      if (response.bodyBytes.isEmpty) {
        throw Exception('ملف الصوت فارغ');
      }

      final directory = await getTemporaryDirectory();

      final file = File('${directory.path}/visionguide_reply.wav');

      await file.writeAsBytes(response.bodyBytes, flush: true);

      if (!mounted) return;

      setState(() => _playing = true);

      final playbackCompleted = _player.onPlayerComplete.first;

      await _player.play(DeviceFileSource(file.path));

      await playbackCompleted.timeout(
        const Duration(minutes: 2),
      );

      if (mounted) {
        setState(() => _playing = false);
      }
      debugPrint('GROQ AUDIO PLAYBACK STARTED');
    } catch (e) {
      debugPrint('Groq TTS failed: $e');
      debugPrint('Switching to Local TTS');

      if (!mounted) return;

      try {
        await _player.stop();

        setState(() => _playing = true);

        await speakVisionGuide(answer);
      } catch (localError) {
        if (mounted) {
          _showError('تعذر تشغيل الصوت: $localError');
        }
      } finally {
        if (mounted) {
          setState(() => _playing = false);
        }
      }
    }
  }

  Future<void> _stopAll() async {
    try {
      if (_listening) {
        await _recorder.stop();
      }

      await _player.stop();
      await visionGuideTts.stop();

      if (!mounted) return;

      setState(() {
        _listening = false;
        _playing = false;
      });
    } catch (e) {
      _showError('تعذر إيقاف الصوت: $e');
    }
  }

  void _showError(String message) {
    if (!mounted) return;

    setState(() {
      _listening = false;
      _loading = false;
      _playing = false;
      _reply = message;
    });

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), duration: const Duration(seconds: 5)),
    );
  }

  @override
  void dispose() {
    basiraStopAssistantRecording = null;

    final wasAutoWakeListening = basiraAutoWakeListening;

    stopBasiraAutoWake();

    if (!wasAutoWakeListening &&
        !basiraEmergencyActive &&
        (basiraOfflineListening ||
            basiraOfflineSpeech.isListening)) {
      basiraOfflineSpeech.cancel();
    }

    if (!basiraEmergencyActive) {
      basiraOfflineListening = false;
      basiraOfflineListeningState.value = false;
    }

    _recorder.dispose().whenComplete(() {
      basiraAssistantRecording = false;
      basiraAssistantStarting = false;
    });

    _player.dispose();

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: basiraOfflineListeningState,
      builder: (context, offlineListening, child) {
        final isListening = _listening || offlineListening;

        return Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(25),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  height: 145,
                  width: 145,
                  decoration: BoxDecoration(
                    color: primaryColor.withValues(alpha: 0.12),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: primaryColor.withValues(alpha: 0.5),
                      width: 2,
                    ),
                  ),
                  child: Icon(
                    isListening
                        ? Icons.graphic_eq
                        : _loading
                        ? Icons.hourglass_top_rounded
                        : _playing
                        ? Icons.volume_up_rounded
                        : Icons.mic_rounded,
                    color: primaryColor,
                    size: 75,
                  ),
                ),

                const SizedBox(height: 30),

                const Text(
                  'المساعد الصوتي',
                  style: TextStyle(fontSize: 27, fontWeight: FontWeight.bold),
                ),

                const SizedBox(height: 12),

                Text(
                  offlineListening
                      ? 'بصيرة بيسمعك بدون إنترنت 🎙️'
                      : isListening
                      ? 'أنا بسمعك دلوقتي 🎙️'
                      : _loading
                      ? 'جاري معالجة صوتك بالذكاء الاصطناعي...'
                      : _playing
                      ? 'BASIRA بيتكلم معاك 🔊'
                      : _recognizedText,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 15,
                    height: 1.8,
                    color: secondaryColor,
                  ),
                ),

                const SizedBox(height: 25),

                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: cardColor,
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Column(
                    children: [
                      const Text(
                        'رد BASIRA',
                        style: TextStyle(
                          color: primaryColor,
                          fontWeight: FontWeight.bold,
                        ),
                      ),

                      const SizedBox(height: 10),

                      Text(
                        _reply,
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 16, height: 1.7),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 28),

                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed:
                    basiraHybridRecording ||
                        basiraAssistantStarting ||
                        basiraEmergencyActive
                        ? null
                        : isListening
                        ? _stopListening
                        : _loading
                        ? null
                        : _startListening,

                    icon: Icon(
                      isListening ? Icons.stop_rounded : Icons.mic_rounded,
                    ),

                    label: Text(
                      offlineListening
                          ? 'إيقاف الاستماع المحلي'
                          : isListening
                          ? 'إنهاء التسجيل وإرسال صوتي'
                          : _loading
                          ? 'جاري المعالجة...'
                          : 'اتكلم مع BASIRA',
                    ),

                    style: FilledButton.styleFrom(
                      backgroundColor: primaryColor,
                      foregroundColor: bgColor,
                      padding: const EdgeInsets.symmetric(vertical: 18),
                    ),
                  ),
                ),
                const SizedBox(height: 12),

                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed:
                    _loading ||
                        isListening ||
                        basiraHybridRecording ||
                        basiraAssistantStarting ||
                        basiraEmergencyActive
                        ? null
                        : _startHybridListening,

                    icon: const Icon(Icons.multitrack_audio_rounded),

                    label: Text(
                      basiraHybridRecording
                          ? 'جاري التسجيل المزدوج...'
                          : 'التسجيل بمايك النظارة والموبايل',
                    ),
                  ),
                ),

                const SizedBox(height: 12),

                ValueListenableBuilder<bool>(
                  valueListenable: basiraAutoWakeState,
                  builder: (context, enabled, child) {
                    return SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: enabled
                            ? () async {
                          await stopBasiraAutoWake();
                        }
                            : (_loading ||
                            basiraEmergencyActive ||
                            basiraHybridRecording ||
                            basiraAssistantRecording ||
                            basiraAssistantStarting)
                            ? null
                            : () async {
                          await runBasiraAutoWakeLoop(
                            _handleAutomaticWake,
                          );
                        },
                        icon: Icon(
                          enabled
                              ? Icons.mic_off_rounded
                              : Icons.record_voice_over_rounded,
                          color: enabled ? Colors.green : null,
                        ),
                        label: Text(
                          enabled
                              ? 'إيقاف التنشيط التلقائي'
                              : 'تشغيل التنشيط التلقائي',
                        ),
                      ),
                    );
                  },
                ),
                const SizedBox(height: 12),

                if (_playing)
                  TextButton.icon(
                    onPressed: _stopAll,
                    icon: const Icon(Icons.volume_off_rounded),
                    label: const Text('إيقاف الصوت'),
                  ),

                const SizedBox(height: 10),

                const Text(
                  'اتكلم بالعربي، وبصيرة هيساعدك ويرد عليك بصوت',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: secondaryColor),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

// ================= SETTINGS PAGE =================

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const Text(
          'الإعدادات',
          style: TextStyle(fontSize: 27, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        const Text(
          'خصص تجربة الاستخدام الخاصة بك',
          style: TextStyle(color: secondaryColor),
        ),
        const SizedBox(height: 25),
        ValueListenableBuilder<bool>(
          valueListenable: basiraLocalVoiceOnly,
          builder: (context, localOnly, child) => SettingsTile(
            icon: Icons.volume_up_rounded,
            title: 'الإعدادات الصوتية',
            subtitle: localOnly
                ? 'Flutter TTS لكل النتائج الصوتية - اضغط للتبديل'
                : 'Groq مع بديل Flutter TTS - اضغط للتبديل',
            onTap: () => basiraLocalVoiceOnly.value = !localOnly,
          ),
        ),
        const SettingsTile(
          icon: Icons.accessibility_new_rounded,
          title: 'إمكانية الوصول',
          subtitle: 'دعم قارئ الشاشة والأزرار الكبيرة',
        ),
        const SettingsTile(
          icon: Icons.bluetooth_rounded,
          title: 'اتصال النظارة',
          subtitle: 'سيتم ربط ESP32 في مرحلة الهاردوير',
        ),
        const SettingsTile(
          icon: Icons.security_rounded,
          title: 'الخصوصية والأمان',
          subtitle: 'إعدادات حماية البيانات',
        ),
        const SettingsTile(
          icon: Icons.info_outline_rounded,
          title: 'عن التطبيق',
          subtitle: 'VisionGuide Smart Assistant',
        ),
        SettingsTile(
          icon: Icons.sensors_rounded,
          title: 'حالة النظارة',
          subtitle: 'عرض قراءات الحساسات والاتصال المباشر',
          onTap: () {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (context) => const SensorDashboardPage(),
              ),
            );
          },
        ),
        const SizedBox(height: 25),
        const Center(
          child: Text(
            'Version 1.0.0 • VisionGuide',
            style: TextStyle(color: secondaryColor),
          ),
        ),
      ],
    );
  }
}

// ================= REUSABLE WIDGETS =================

class SectionTitle extends StatelessWidget {
  final String title;
  final String subtitle;

  const SectionTitle({super.key, required this.title, required this.subtitle});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 5),
        Text(
          subtitle,
          style: const TextStyle(fontSize: 13, color: secondaryColor),
        ),
      ],
    );
  }
}

class FeatureCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  const FeatureCard({
    super.key,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: '$title، $subtitle',
      child: Material(
        color: cardColor,
        borderRadius: BorderRadius.circular(21),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(15),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  height: 48,
                  width: 48,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(15),
                  ),
                  child: Icon(icon, color: color, size: 27),
                ),
                const Spacer(),
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11, color: secondaryColor),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class FeatureListTile extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final VoidCallback onTap;

  const FeatureListTile({
    super.key,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: cardColor,
      borderRadius: BorderRadius.circular(17),
      child: ListTile(
        onTap: onTap,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
        leading: CircleAvatar(
          backgroundColor: primaryColor.withValues(alpha: 0.12),
          child: Icon(icon, color: primaryColor),
        ),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
        subtitle: Text(subtitle, style: const TextStyle(color: secondaryColor)),
        trailing: const Icon(Icons.arrow_back_ios_new_rounded, size: 17),
      ),
    );
  }
}

class SettingsTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  const SettingsTile({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      color: cardColor,
      margin: const EdgeInsets.only(bottom: 12),
      child: ListTile(
        onTap: onTap,
        contentPadding: const EdgeInsets.all(12),
        leading: Icon(icon, color: primaryColor, size: 28),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
        subtitle: Text(subtitle, style: const TextStyle(color: secondaryColor)),
        trailing: const Icon(Icons.chevron_left_rounded),
      ),
    );
  }
}

// ================= FEATURE DETAILS =================

void openFeature(
    BuildContext context,
    String title,
    String description,
    IconData icon,
    ) {
  Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) =>
          FeatureDetailPage(title: title, description: description, icon: icon),
    ),
  );
}

class FeatureDetailPage extends StatelessWidget {
  final String title;
  final String description;
  final IconData icon;

  const FeatureDetailPage({
    super.key,
    required this.title,
    required this.description,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: Text(title), backgroundColor: bgColor),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  height: 120,
                  width: 120,
                  decoration: BoxDecoration(
                    color: primaryColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(35),
                  ),
                  child: Icon(icon, size: 65, color: primaryColor),
                ),
                const SizedBox(height: 28),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 25,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 15),
                Text(
                  description,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 16,
                    height: 1.8,
                    color: secondaryColor,
                  ),
                ),
                const SizedBox(height: 30),
                const Text(
                  'هذه الميزة قيد التجهيز',
                  style: TextStyle(
                    color: primaryColor,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 10),
                const Text(
                  'سيتم ربط الوظائف الفعلية في مراحل التطوير القادمة.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: secondaryColor, fontSize: 12),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ================= EMERGENCY =================

void showEmergencyDialog(BuildContext context) {
  showDialog(
    context: context,
    builder: (dialogContext) => Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        backgroundColor: cardColor,
        icon: const Icon(
          Icons.warning_amber_rounded,
          color: Color(0xFFFF7777),
          size: 45,
        ),
        title: const Text('طلب مساعدة طارئة'),
        content: const Text(
          'زر الطوارئ لم يتم ربطه بخدمة إرسال الرسائل أو الموقع بعد. '
              'سيتم تفعيل هذه الوظيفة بعد إعداد الاتصال والموقع.',
          textAlign: TextAlign.center,
          style: TextStyle(height: 1.7),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('إغلاق', style: TextStyle(color: primaryColor)),
          ),
        ],
      ),
    ),
  );
}

class AIVisionPage extends StatefulWidget {
  const AIVisionPage({super.key});

  @override
  State<AIVisionPage> createState() => _AIVisionPageState();
}

class _AIVisionPageState extends State<AIVisionPage>
    with WidgetsBindingObserver {
  final ImagePicker _picker = ImagePicker();

  XFile? _selectedImage;
  bool _loading = false;
  String _result = '';

  final FlutterTts _tts = FlutterTts();

  final AudioPlayer _groqPlayer = AudioPlayer();
  cam.CameraController? _autoCameraController;

  bool _autoVisionEnabled = false;
  bool _autoVisionProcessing = false;
  bool _autoCameraInitializing = false;
  bool _autoVisionStopping = false;
  bool _autoVisionLoopRunning = false;

  String _lastAutoDescription = '';

  static const Duration _autoVisionInterval = Duration(seconds: 10);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      if (_autoVisionEnabled) {
        _stopAutoVision();
      }
    }
  }

  Future<void> _initializeAutoCamera() async {
    if (_autoCameraInitializing || _autoCameraController != null) {
      return;
    }

    _autoCameraInitializing = true;

    cam.CameraController? controller;

    try {
      final cameras = await cam.availableCameras();

      if (cameras.isEmpty) {
        throw StateError('No cameras available');
      }

      final camera = cameras.firstWhere(
            (camera) => camera.lensDirection == cam.CameraLensDirection.back,
        orElse: () => cameras.first,
      );

      controller = cam.CameraController(
        camera,
        cam.ResolutionPreset.medium,
        enableAudio: false,
      );

      await controller.initialize();

      if (!mounted) {
        await controller.dispose();
        return;
      }

      setState(() {
        _autoCameraController = controller;
      });
    } catch (e) {
      await controller?.dispose();
      debugPrint('Auto Camera Error: $e');
      rethrow;
    } finally {
      _autoCameraInitializing = false;
    }
  }

  Future<void> _analyzeAutoFrame() async {
    final controller = _autoCameraController;

    if (!_autoVisionEnabled ||
        _autoVisionProcessing ||
        _loading ||
        controller == null ||
        !controller.value.isInitialized ||
        controller.value.isTakingPicture) {
      return;
    }

    _autoVisionProcessing = true;

    XFile? image;

    try {
      image = await controller.takePicture();

      if (!mounted || !_autoVisionEnabled) return;

      final request = http.MultipartRequest(
        'POST',
        Uri.parse('$visionGuideServer/vision'),
      );

      request.headers.addAll(basiraHeaders);

      request.files.add(
        await http.MultipartFile.fromPath(
          'image',
          image.path,
          contentType: MediaType('image', 'jpeg'),
        ),
      );

      final streamedResponse = await request.send().timeout(
        const Duration(seconds: 30),
      );

      final response = await http.Response.fromStream(streamedResponse)
          .timeout(const Duration(seconds: 30));

      if (!mounted || !_autoVisionEnabled) return;

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);

        final description = (data['reply'] ?? '').toString().trim();

        if (description.isNotEmpty && description != _lastAutoDescription) {
          _lastAutoDescription = description;

          setState(() {
            _result = description;
          });

          await speakVisionGuide(description);
        }
      }
    } catch (e) {
      debugPrint('Auto Vision Error: $e');
    } finally {
      if (image != null) {
        try {
          await File(image.path).delete();
        } catch (e) {
          debugPrint('Auto Image Cleanup Error: $e');
        }
      }

      _autoVisionProcessing = false;
    }
  }

  Future<void> _startAutoVision() async {
    if (!mounted ||
        _autoVisionEnabled ||
        _autoCameraInitializing ||
        _autoVisionProcessing ||
        _autoVisionStopping ||
        _autoVisionLoopRunning ||
        _loading) {
      return;
    }
    if (!await requireBasiraOnline()) return;

    if (!mounted ||
        _autoVisionEnabled ||
        _autoVisionStopping ||
        _autoVisionLoopRunning ||
        _loading) {
      return;
    }

    _autoVisionLoopRunning = true;

    setState(() {
      _autoVisionEnabled = true;
      _lastAutoDescription = '';
      _result = 'جاري تشغيل الوصف التلقائي...';
    });

    try {
      await _initializeAutoCamera();

      if (!mounted || !_autoVisionEnabled) return;

      await speakVisionGuide('تم تشغيل الوصف التلقائي للمحيط');

      while (mounted && _autoVisionEnabled) {
        if (basiraOnline.value == false) {
          await _stopAutoVision();
          break;
        }
        await _analyzeAutoFrame();

        if (!mounted || !_autoVisionEnabled) break;

        await Future.delayed(_autoVisionInterval);
      }
    } catch (e) {
      debugPrint('Auto Vision Start Error: $e');

      if (mounted && !_autoVisionStopping) {
        await _stopAutoVision();

        if (mounted) {
          setState(() {
            _result = 'تعذر تشغيل الوصف التلقائي';
          });
        }
      }
    } finally {
      _autoVisionLoopRunning = false;

      if (mounted) {
        setState(() {});
      }
    }
  }

  Future<void> _stopAutoVision() async {
    if (!mounted || !_autoVisionEnabled || _autoVisionStopping) {
      return;
    }

    setState(() {
      _autoVisionStopping = true;
      _autoVisionEnabled = false;
      _result = 'جاري إيقاف الوصف التلقائي...';
    });

    try {
      while (_autoVisionProcessing || _autoCameraInitializing) {
        await Future.delayed(const Duration(milliseconds: 100));

        if (!mounted) return;
      }

      final controller = _autoCameraController;
      _autoCameraController = null;

      await controller?.dispose();

      if (!mounted) return;

      setState(() {
        _result = 'تم إيقاف الوصف التلقائي';
      });

      await speakVisionGuide('تم إيقاف الوصف التلقائي للمحيط');
    } catch (e) {
      debugPrint('Auto Vision Stop Error: $e');
    } finally {
      _autoVisionStopping = false;

      if (mounted) {
        setState(() {});
      }
    }
  }

  Future<void> _speakResult(String text) async {
    if (text.trim().isEmpty || !mounted || basiraEmergencyActive) return;
    if (basiraLocalVoiceOnly.value) {
      await _groqPlayer.stop();
      if (!mounted || basiraEmergencyActive) return;
      await speakVisionGuide(text);
      return;
    }
    try {
      await _tts.stop();
      await _groqPlayer.stop();
      final response = await requestBasiraGroqTts(text);
      if (!mounted || basiraEmergencyActive) return;
      if (response.statusCode != 200 || response.bodyBytes.isEmpty) {
        throw Exception('Groq TTS Error: ${response.statusCode}');
      }
      await _groqPlayer.setVolume(1.0);
      await _groqPlayer.play(
        BytesSource(response.bodyBytes, mimeType: 'audio/wav'),
      );
    } catch (e) {
      debugPrint('Groq Audio ERROR: $e; switching to Local TTS');
      if (!mounted || basiraEmergencyActive) return;
      try {
        await _groqPlayer.stop();
      } catch (stopError) {
        debugPrint('Groq stop error: $stopError');
      }
      if (!mounted || basiraEmergencyActive) return;
      await speakVisionGuide(text);
    }
  }

  Future<void> _analyzeImage() async {
    if (_autoVisionEnabled ||
        _autoVisionStopping ||
        _autoVisionLoopRunning ||
        _autoCameraInitializing ||
        _autoVisionProcessing ||
        _loading) {
      return;
    }
    if (!await requireBasiraOnline()) return;

    if (!mounted || _loading || _autoVisionEnabled || _autoVisionLoopRunning) {
      return;
    }
    try {
      setState(() {
        _loading = true;
        _result = '';
      });

      final image = await _picker.pickImage(
        source: ImageSource.camera,
        imageQuality: 75,
        maxWidth: 1600,
      );

      if (image == null) {
        setState(() => _loading = false);
        return;
      }

      setState(() => _selectedImage = image);

      final request = http.MultipartRequest(
        'POST',
        Uri.parse('$visionGuideServer/vision'),
      );
      request.headers.addAll(basiraHeaders);

      request.files.add(
        await http.MultipartFile.fromPath(
          'image',
          image.path,
          contentType: MediaType('image', 'jpeg'),
        ),
      );

      final streamedResponse = await request.send();
      final response = await http.Response.fromStream(streamedResponse);

      final data = jsonDecode(response.body);

      if (response.statusCode == 200) {
        final resultText = data['reply'] ?? 'لم يصل وصف للصورة.';

        setState(() {
          _result = resultText;
        });

        await _speakResult(resultText);
      } else {
        setState(() {
          _result = 'حدث خطأ: ${data['detail'] ?? response.statusCode}';
        });
      }
    } catch (e) {
      setState(() {
        _result = 'تعذر تحليل الصورة: $e';
      });
      if (mounted && !basiraEmergencyActive) {
        await speakVisionGuide('تعذر تحليل الصورة');
      }
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _readTextFromImage() async {
    if (_autoVisionEnabled ||
        _autoVisionStopping ||
        _autoVisionLoopRunning ||
        _autoCameraInitializing ||
        _autoVisionProcessing ||
        _loading) {
      return;
    }
    if (!await requireBasiraOnline()) return;

    if (!mounted || _loading || _autoVisionEnabled || _autoVisionLoopRunning) {
      return;
    }
    if (_loading || !mounted) return;

    try {
      setState(() {
        _loading = true;
        _result = '';
      });

      final image = await _picker.pickImage(
        source: ImageSource.camera,
        imageQuality: 90,
        maxWidth: 2048,
      );

      if (!mounted || image == null) return;

      setState(() => _selectedImage = image);

      final request = http.MultipartRequest(
        'POST',
        Uri.parse('$visionGuideServer/ocr'),
      );

      request.headers.addAll(basiraHeaders);

      request.files.add(
        await http.MultipartFile.fromPath(
          'image',
          image.path,
          contentType: MediaType('image', 'jpeg'),
        ),
      );

      final streamedResponse = await request.send().timeout(
        const Duration(seconds: 60),
      );

      final response = await http.Response.fromStream(streamedResponse)
          .timeout(const Duration(seconds: 60));

      final data = jsonDecode(response.body);

      if (!mounted) return;

      if (response.statusCode == 200) {
        final resultText = (data['reply'] ?? 'لم يتم العثور على نص واضح.')
            .toString();

        setState(() {
          _result = resultText;
        });

        await _speakResult(resultText);
      } else {
        setState(() {
          _result = 'حدث خطأ أثناء قراءة النص.';
        });

        await speakVisionGuide(_result);
      }
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _result = 'تعذر قراءة النص من الصورة.';
      });

      await speakVisionGuide(_result);

      debugPrint('OCR ERROR: $e');
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _recognizeCurrency() async {
    if (_autoVisionEnabled ||
        _autoVisionStopping ||
        _autoVisionLoopRunning ||
        _autoCameraInitializing ||
        _autoVisionProcessing ||
        _loading) {
      return;
    }
    if (!await requireBasiraOnline()) return;

    if (!mounted || _loading || _autoVisionEnabled || _autoVisionLoopRunning) {
      return;
    }
    try {
      setState(() {
        _loading = true;
        _result = '';
      });

      final image = await _picker.pickImage(
        source: ImageSource.camera,
        imageQuality: 75,
        maxWidth: 1600,
      );

      if (image == null) return;

      setState(() {
        _selectedImage = image;
      });

      final request = http.MultipartRequest(
        'POST',
        Uri.parse('$visionGuideServer/currency'),
      );
      request.headers.addAll(basiraHeaders);

      request.files.add(
        await http.MultipartFile.fromPath(
          'image',
          image.path,
          contentType: MediaType('image', 'jpeg'),
        ),
      );

      final streamedResponse = await request.send();
      final response = await http.Response.fromStream(streamedResponse);

      final data = jsonDecode(response.body);
      if (response.statusCode == 200) {
        if (!mounted) return;

        final resultText = (data['reply'] ?? 'لم يتم التعرف على العملة.')
            .toString();

        setState(() {
          _result = resultText;
        });

        await speakVisionGuide(resultText);
      } else {
        setState(() {
          _result = 'حدث خطأ: ${data['detail'] ?? response.statusCode}';
        });
      }
    } catch (e) {
      setState(() {
        _result = 'تعذر التعرف على العملة: $e';
      });
      if (mounted && !basiraEmergencyActive) {
        await speakVisionGuide('تعذر التعرف على العملة');
      }
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);

    _autoVisionEnabled = false;

    final controller = _autoCameraController;
    _autoCameraController = null;

    controller?.dispose();

    _tts.stop();
    _groqPlayer.dispose();

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('الرؤية الذكية AI Vision')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Icon(
              Icons.remove_red_eye_rounded,
              color: primaryColor,
              size: 65,
            ),
            const SizedBox(height: 15),
            const Text(
              'خلّي VisionGuide يوصفلك العالم حواليك',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 22),

            if (_selectedImage != null)
              ClipRRect(
                borderRadius: BorderRadius.circular(18),
                child: Image.file(
                  File(_selectedImage!.path),
                  height: 250,
                  fit: BoxFit.cover,
                ),
              ),

            const SizedBox(height: 20),

            FilledButton.icon(
              onPressed:
              (_loading ||
                  _autoVisionEnabled ||
                  _autoVisionStopping ||
                  _autoVisionLoopRunning)
                  ? null
                  : _analyzeImage,
              icon: const Icon(Icons.camera_alt_rounded),
              label: const Text('وصف المشهد بالذكاء الاصطناعي'),
            ),
            const SizedBox(height: 12),

            FilledButton.icon(
              onPressed: _autoVisionEnabled
                  ? (_autoVisionStopping ? null : _stopAutoVision)
                  : (_loading ||
                  _autoCameraInitializing ||
                  _autoVisionStopping ||
                  _autoVisionProcessing ||
                  _autoVisionLoopRunning
                  ? null
                  : _startAutoVision),
              icon: Icon(
                _autoVisionEnabled
                    ? Icons.stop_circle_rounded
                    : Icons.visibility_rounded,
              ),
              label: Text(
                _autoVisionEnabled
                    ? 'إيقاف الوصف التلقائي'
                    : 'تشغيل الوصف التلقائي للمحيط',
              ),
            ),
            if (_autoVisionEnabled) ...[
              const SizedBox(height: 12),
              const LinearProgressIndicator(),
              const SizedBox(height: 8),
              const Text(
                'الوصف التلقائي للمحيط نشط',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.green,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],

            const SizedBox(height: 12),

            OutlinedButton.icon(
              onPressed: _loading ? null : _readTextFromImage,
              icon: const Icon(Icons.document_scanner_rounded),
              label: const Text('قراءة النصوص والكتابات OCR'),
            ),

            const SizedBox(height: 12),

            OutlinedButton.icon(
              onPressed: _loading ? null : _recognizeCurrency,
              icon: const Icon(Icons.payments_rounded),
              label: const Text('التعرف على العملات المصرية'),
            ),

            if (_loading) ...[
              const SizedBox(height: 25),
              const Center(child: CircularProgressIndicator()),
              const SizedBox(height: 10),
              const Text(
                'جاري تحليل الصورة بالذكاء الاصطناعي...',
                textAlign: TextAlign.center,
              ),
            ],

            if (_result.isNotEmpty) ...[
              const SizedBox(height: 25),
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: cardColor,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'وصف VisionGuide',
                      style: TextStyle(
                        color: primaryColor,
                        fontWeight: FontWeight.bold,
                        fontSize: 17,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      _result,
                      style: const TextStyle(fontSize: 15, height: 1.7),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class ObstaclesPage extends StatefulWidget {
  const ObstaclesPage({super.key});

  @override
  State<ObstaclesPage> createState() => _ObstaclesPageState();
}

class _ObstaclesPageState extends State<ObstaclesPage> {
  final ImagePicker _picker = ImagePicker();

  XFile? _selectedImage;
  bool _loading = false;
  String _result = '';

  Future<void> _detectObstacles() async {
    try {
      setState(() {
        _loading = true;
        _result = '';
      });

      final image = await _picker.pickImage(
        source: ImageSource.camera,
        imageQuality: 75,
        maxWidth: 1600,
      );

      if (image == null) return;

      setState(() {
        _selectedImage = image;
      });

      final request = http.MultipartRequest(
        'POST',
        Uri.parse('$visionGuideServer/obstacles'),
      );
      request.headers.addAll(basiraHeaders);

      request.files.add(
        await http.MultipartFile.fromPath(
          'image',
          image.path,
          contentType: MediaType('image', 'jpeg'),
        ),
      );

      final streamedResponse = await request.send();
      final response = await http.Response.fromStream(streamedResponse);

      final data = jsonDecode(response.body);

      if (response.statusCode == 200) {
        setState(() {
          _result = data['reply'] ?? 'لم يتم اكتشاف العوائق.';
        });

        await speakVisionGuide(_result);
      }
    } catch (e) {
      setState(() {
        _result = 'تعذر اكتشاف العوائق: $e';
      });
      if (mounted && !basiraEmergencyActive) {
        await speakVisionGuide('تعذر اكتشاف العوائق');
      }
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('اكتشاف العوائق')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Icon(
              Icons.warning_amber_rounded,
              color: primaryColor,
              size: 65,
            ),
            const SizedBox(height: 15),
            const Text(
              'اكتشف العوائق من حولك باستخدام الذكاء الاصطناعي',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 22),

            if (_selectedImage != null)
              ClipRRect(
                borderRadius: BorderRadius.circular(18),
                child: Image.file(
                  File(_selectedImage!.path),
                  height: 250,
                  fit: BoxFit.cover,
                ),
              ),

            const SizedBox(height: 20),

            FilledButton.icon(
              onPressed: _loading ? null : _detectObstacles,
              icon: const Icon(Icons.camera_alt_rounded),
              label: const Text('افحص الطريق واكتشف العوائق'),
            ),

            if (_loading) ...[
              const SizedBox(height: 25),
              const Center(child: CircularProgressIndicator()),
              const SizedBox(height: 10),
              const Text(
                'جاري فحص الصورة واكتشاف العوائق...',
                textAlign: TextAlign.center,
              ),
            ],

            if (_result.isNotEmpty) ...[
              const SizedBox(height: 25),
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: cardColor,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'نتيجة اكتشاف العوائق',
                      style: TextStyle(
                        color: primaryColor,
                        fontWeight: FontWeight.bold,
                        fontSize: 17,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          _result,
                          style: const TextStyle(fontSize: 15, height: 1.7),
                        ),
                        const SizedBox(height: 15),
                        FilledButton.icon(
                          onPressed: () {
                            speakVisionGuide(_result);
                          },
                          icon: const Icon(Icons.volume_up_rounded),
                          label: const Text('إعادة سماع النتيجة'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class PeoplePage extends StatefulWidget {
  const PeoplePage({super.key});

  @override
  State<PeoplePage> createState() => _PeoplePageState();
}

class _PeoplePageState extends State<PeoplePage> {
  final ImagePicker _picker = ImagePicker();

  XFile? _selectedImage;
  bool _loading = false;
  String _result = '';

  Future<void> _recognizeKnownPeople() async {
    if (_loading) return;

    setState(() {
      _loading = true;
      _result = '';
    });

    try {
      final image = await _picker.pickImage(
        source: ImageSource.camera,
        imageQuality: 90,
        maxWidth: 1600,
      );

      if (image == null || !mounted) return;

      setState(() {
        _selectedImage = null;
      });

      late final List<String?> results;

      try {
        results = await faceRecognitionService.recognizeFacesInImage(
          image.path,
        );
      } finally {
        try {
          final file = File(image.path);

          if (await file.exists()) {
            await file.delete();
          }
        } catch (e) {
          debugPrint('Face image cleanup error: $e');
        }
      }

      final messages = <String>[];

      if (results.isEmpty) {
        messages.add('لم يتم اكتشاف أي وجه');
      } else {
        messages.add('تم اكتشاف ${results.length} وجه');

        for (final name in results) {
          if (name == null) {
            messages.add('شخص غير معروف');
          } else {
            messages.add('قد يكون هذا الشخص $name');
          }
        }
      }

      final reply = messages.join('. ');

      if (!mounted) return;

      setState(() {
        _result = reply;
      });

      await speakVisionGuide(reply);
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _result = 'تعذر التعرف على الأشخاص';
      });

      await speakVisionGuide(_result);
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
        });
      }
    }
  }

  Future<void> _detectPeople() async {
    try {
      setState(() {
        _loading = true;
        _result = '';
      });

      final image = await _picker.pickImage(
        source: ImageSource.camera,
        imageQuality: 75,
        maxWidth: 1600,
      );

      if (image == null) return;

      setState(() {
        _selectedImage = image;
      });

      final request = http.MultipartRequest(
        'POST',
        Uri.parse('$visionGuideServer/people'),
      );
      request.headers.addAll(basiraHeaders);

      request.files.add(
        await http.MultipartFile.fromPath(
          'image',
          image.path,
          contentType: MediaType('image', 'jpeg'),
        ),
      );

      final streamedResponse = await request.send();
      final response = await http.Response.fromStream(streamedResponse);

      final data = jsonDecode(response.body);

      if (response.statusCode == 200) {
        setState(() {
          _result = data['reply'] ?? 'لم يتم التعرف على الأشخاص.';
        });
      } else {
        setState(() {
          _result = 'حدث خطأ: ${data['detail'] ?? response.statusCode}';
        });
      }
      if (mounted && !basiraEmergencyActive) {
        await speakVisionGuide(_result);
      }
    } catch (e) {
      setState(() {
        _result = 'تعذر تحليل الأشخاص: $e';
      });
      if (mounted && !basiraEmergencyActive) {
        await speakVisionGuide('تعذر تحليل الأشخاص');
      }
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('التعرف على الأشخاص')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Icon(Icons.people_alt_rounded, color: primaryColor, size: 65),
            const SizedBox(height: 15),
            const Text(
              'اعرف الأشخاص الموجودين حولك ومكانهم',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 22),

            if (_selectedImage != null)
              ClipRRect(
                borderRadius: BorderRadius.circular(18),
                child: Image.file(
                  File(_selectedImage!.path),
                  height: 250,
                  fit: BoxFit.cover,
                ),
              ),

            const SizedBox(height: 20),

            FilledButton.icon(
              onPressed: _loading ? null : _detectPeople,
              icon: const Icon(Icons.camera_alt_rounded),
              label: const Text('وصف الأشخاص حولك'),
            ),

            const SizedBox(height: 12),

            FilledButton.icon(
              onPressed: _loading ? null : _recognizeKnownPeople,
              icon: const Icon(Icons.face_rounded),
              label: const Text('التعرف على الأشخاص المعروفين'),
            ),

            const SizedBox(height: 12),

            OutlinedButton.icon(
              onPressed: _loading
                  ? null
                  : () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) =>
                        KnownPeoplePage(service: faceRecognitionService),
                  ),
                );
              },
              icon: const Icon(Icons.person_add_rounded),
              label: const Text('إدارة الأشخاص المعروفين'),
            ),

            if (_loading) ...[
              const SizedBox(height: 25),
              const Center(child: CircularProgressIndicator()),
              const SizedBox(height: 10),
              const Text('جاري تحليل الصورة...', textAlign: TextAlign.center),
            ],

            if (_result.isNotEmpty) ...[
              const SizedBox(height: 25),
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: cardColor,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'نتيجة التعرف على الأشخاص',
                      style: TextStyle(
                        color: primaryColor,
                        fontWeight: FontWeight.bold,
                        fontSize: 17,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      _result,
                      style: const TextStyle(fontSize: 15, height: 1.7),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class TrafficPage extends StatefulWidget {
  const TrafficPage({super.key});

  @override
  State<TrafficPage> createState() => _TrafficPageState();
}

class _TrafficPageState extends State<TrafficPage> {
  final ImagePicker _picker = ImagePicker();

  XFile? _selectedImage;
  bool _loading = false;
  String _result = '';

  Future<void> _analyzeTraffic() async {
    try {
      setState(() {
        _loading = true;
        _result = '';
      });

      final image = await _picker.pickImage(
        source: ImageSource.camera,
        imageQuality: 75,
        maxWidth: 1600,
      );

      if (image == null) return;

      setState(() {
        _selectedImage = image;
      });

      final request = http.MultipartRequest(
        'POST',
        Uri.parse('$visionGuideServer/traffic'),
      );
      request.headers.addAll(basiraHeaders);

      request.files.add(
        await http.MultipartFile.fromPath(
          'image',
          image.path,
          contentType: MediaType('image', 'jpeg'),
        ),
      );

      final streamedResponse = await request.send();
      final response = await http.Response.fromStream(streamedResponse);

      final data = jsonDecode(response.body);

      if (response.statusCode == 200) {
        setState(() {
          _result = data['reply'] ?? 'لم يتم تحليل مشهد المرور.';
        });
      } else {
        setState(() {
          _result = 'حدث خطأ: ${data['detail'] ?? response.statusCode}';
        });
      }
      if (mounted && !basiraEmergencyActive) {
        await speakVisionGuide(_result);
      }
    } catch (e) {
      setState(() {
        _result = 'تعذر تحليل مشهد المرور: $e';
      });
      if (mounted && !basiraEmergencyActive) {
        await speakVisionGuide('تعذر تحليل مشهد المرور');
      }
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('مساعد المرور')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Icon(Icons.traffic_rounded, color: primaryColor, size: 65),
            const SizedBox(height: 15),
            const Text(
              'افهم إشارات المرور والمشهد من حولك',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 22),

            if (_selectedImage != null)
              ClipRRect(
                borderRadius: BorderRadius.circular(18),
                child: Image.file(
                  File(_selectedImage!.path),
                  height: 250,
                  fit: BoxFit.cover,
                ),
              ),

            const SizedBox(height: 20),

            FilledButton.icon(
              onPressed: _loading ? null : _analyzeTraffic,
              icon: const Icon(Icons.camera_alt_rounded),
              label: const Text('حلل مشهد المرور'),
            ),

            if (_loading) ...[
              const SizedBox(height: 25),
              const Center(child: CircularProgressIndicator()),
              const SizedBox(height: 10),
              const Text(
                'جاري تحليل إشارات المرور...',
                textAlign: TextAlign.center,
              ),
            ],

            if (_result.isNotEmpty) ...[
              const SizedBox(height: 25),
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: cardColor,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'نتيجة مساعد المرور',
                      style: TextStyle(
                        color: primaryColor,
                        fontWeight: FontWeight.bold,
                        fontSize: 17,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      _result,
                      style: const TextStyle(fontSize: 15, height: 1.7),
                    ),
                  ],
                ),
              ),
            ],

            const SizedBox(height: 15),
            const Text(
              'تنبيه: لا تعتمد على تحليل الصورة وحده لتحديد أمان عبور الطريق.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: secondaryColor,
                fontSize: 13,
                height: 1.6,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class NavigationPage extends StatefulWidget {
  const NavigationPage({super.key});

  @override
  State<NavigationPage> createState() => _NavigationPageState();
}

class _NavigationPageState extends State<NavigationPage> {
  final TextEditingController _destinationController = TextEditingController();

  Position? _currentPosition;
  bool _loading = false;
  String _status = 'اضغط على الزر لتحديد موقعك الحالي';

  @override
  void dispose() {
    _destinationController.dispose();
    super.dispose();
  }

  Future<void> _getCurrentLocation() async {
    setState(() {
      _loading = true;
      _status = 'جاري تحديد موقعك...';
    });

    try {
      bool serviceEnabled = await Geolocator.isLocationServiceEnabled();

      if (!serviceEnabled) {
        setState(() {
          _status = 'يرجى تشغيل خدمة الموقع GPS';
        });
        if (mounted && !basiraEmergencyActive) await speakVisionGuide('يرجى تشغيل خدمة الموقع GPS');
        return;
      }

      LocationPermission permission = await Geolocator.checkPermission();

      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }

      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        setState(() {
          _status = 'لم يتم السماح للتطبيق باستخدام الموقع';
        });
        if (mounted && !basiraEmergencyActive) await speakVisionGuide('لم يتم السماح للتطبيق باستخدام الموقع');
        return;
      }

      Position position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
        ),
      );

      setState(() {
        _currentPosition = position;
        _status = 'تم تحديد موقعك بنجاح';
      });
      if (mounted && !basiraEmergencyActive) await speakVisionGuide('تم تحديد موقعك بنجاح');
    } catch (e) {
      setState(() {
        _status = 'حدث خطأ أثناء تحديد الموقع: $e';
      });
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
        });
      }
    }
  }

  Future<void> _startNavigation() async {
    final destination = _destinationController.text.trim();

    if (destination.isEmpty) {
      setState(() {
        _status = 'من فضلك اكتب الوجهة أولاً';
      });
      if (mounted && !basiraEmergencyActive) await speakVisionGuide('من فضلك اكتب الوجهة أولاً');
      return;
    }

    if (_currentPosition == null) {
      await _getCurrentLocation();

      if (_currentPosition == null) return;
    }

    final url = Uri.parse(
      'https://www.google.com/maps/dir/?api=1'
          '&origin=${_currentPosition!.latitude},${_currentPosition!.longitude}'
          '&destination=${Uri.encodeComponent(destination)}'
          '&travelmode=walking',
    );

    try {
      final opened = await launchUrl(url, mode: LaunchMode.externalApplication);

      if (!opened) {
        setState(() {
          _status = 'تعذر فتح خرائط Google';
        });
        if (mounted && !basiraEmergencyActive) await speakVisionGuide('تعذر فتح خرائط Google');
      }
    } catch (e) {
      setState(() {
        _status = 'حدث خطأ أثناء فتح الخرائط';
      });
      if (mounted && !basiraEmergencyActive) await speakVisionGuide('حدث خطأ أثناء فتح الخرائط');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('الملاحة الذكية'),
        backgroundColor: primaryColor,
        foregroundColor: Colors.white,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Icon(Icons.navigation_rounded, size: 85, color: primaryColor),
            const SizedBox(height: 20),
            const Text(
              'مساعد الملاحة VisionGuide',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 23, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            const Text(
              'حدد موقعك الحالي واكتب المكان الذي تريد الوصول إليه.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 16),
            ),
            const SizedBox(height: 25),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: cardColor,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                children: [
                  const Icon(
                    Icons.location_on_rounded,
                    size: 35,
                    color: primaryColor,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    _status,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 15),
                  ),
                  if (_currentPosition != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      'خط العرض: ${_currentPosition!.latitude.toStringAsFixed(5)}\n'
                          'خط الطول: ${_currentPosition!.longitude.toStringAsFixed(5)}',
                      textAlign: TextAlign.center,
                      textDirection: TextDirection.ltr,
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 20),
            ElevatedButton.icon(
              onPressed: _loading ? null : _getCurrentLocation,
              icon: const Icon(Icons.my_location),
              label: const Text('تحديد موقعي الحالي'),
              style: ElevatedButton.styleFrom(
                backgroundColor: primaryColor,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.all(16),
              ),
            ),
            const SizedBox(height: 25),
            TextField(
              controller: _destinationController,
              textDirection: TextDirection.rtl,
              decoration: InputDecoration(
                labelText: 'اكتب الوجهة',
                hintText: 'مثال: جامعة قناة السويس',
                prefixIcon: const Icon(Icons.search),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(15),
                ),
              ),
            ),
            const SizedBox(height: 18),
            ElevatedButton.icon(
              onPressed: _loading ? null : _startNavigation,
              icon: const Icon(Icons.directions_walk),
              label: const Text('ابدأ الملاحة'),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.teal,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.all(17),
              ),
            ),
            const SizedBox(height: 20),
            const Text(
              'تنبيه مهم: الملاحة عبر الهاتف أداة مساعدة فقط. '
                  'يجب استخدام العصا البيضاء أو وسيلة المساعدة المعتادة، '
                  'والانتباه للطريق وعدم الاعتماد على الخرائط وحدها عند عبور الشارع.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Colors.redAccent,
                fontSize: 14,
                height: 1.6,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class IndoorPage extends StatefulWidget {
  const IndoorPage({super.key});

  @override
  State<IndoorPage> createState() => _IndoorPageState();
}

class _IndoorPageState extends State<IndoorPage> {
  final ImagePicker _picker = ImagePicker();

  XFile? _selectedImage;
  bool _loading = false;
  String _result = '';

  Future<void> _analyzeIndoorScene() async {
    try {
      final image = await _picker.pickImage(
        source: ImageSource.camera,
        imageQuality: 85,
      );

      if (image == null) return;

      setState(() {
        _selectedImage = image;
        _loading = true;
        _result = '';
      });

      final request = http.MultipartRequest(
        'POST',
        Uri.parse('$visionGuideServer/vision'),
      );
      request.headers.addAll(basiraHeaders);

      request.files.add(
        await http.MultipartFile.fromPath(
          'image',
          image.path,
          contentType: MediaType('image', 'jpeg'),
        ),
      );

      final streamedResponse = await request.send();
      final response = await http.Response.fromStream(streamedResponse);

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);

        setState(() {
          _result = data['reply'] ?? 'لم يتم العثور على وصف للمكان';
        });

        await speakVisionGuide(_result);
      } else {
        setState(() {
          _result = 'حدث خطأ أثناء تحليل الصورة: ${response.body}';
        });
      }
    } catch (e) {
      setState(() {
        _result = 'تعذر تحليل المكان: $e';
      });
      if (mounted && !basiraEmergencyActive) {
        await speakVisionGuide('تعذر تحليل المكان');
      }
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('المساعدة الداخلية'),
        backgroundColor: primaryColor,
        foregroundColor: Colors.white,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Icon(
              Icons.meeting_room_rounded,
              size: 85,
              color: primaryColor,
            ),
            const SizedBox(height: 15),
            const Text(
              'المساعد الذكي داخل المباني',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            const Text(
              'التقط صورة للمكان للحصول على وصف للأبواب '
                  'والممرات والأثاث والعوائق الظاهرة.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 15, height: 1.6),
            ),
            const SizedBox(height: 25),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: cardColor,
                borderRadius: BorderRadius.circular(18),
              ),
              child: _selectedImage == null
                  ? const Column(
                children: [
                  Icon(
                    Icons.camera_alt_rounded,
                    size: 55,
                    color: primaryColor,
                  ),
                  SizedBox(height: 10),
                  Text('لم يتم التقاط صورة بعد'),
                ],
              )
                  : ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Image.file(
                  File(_selectedImage!.path),
                  height: 220,
                  width: double.infinity,
                  fit: BoxFit.cover,
                ),
              ),
            ),
            const SizedBox(height: 20),
            ElevatedButton.icon(
              onPressed: _loading ? null : _analyzeIndoorScene,
              icon: const Icon(Icons.camera_alt),
              label: const Text('تصوير وتحليل المكان'),
              style: ElevatedButton.styleFrom(
                backgroundColor: primaryColor,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.all(17),
              ),
            ),
            if (_loading) ...[
              const SizedBox(height: 25),
              const Center(child: CircularProgressIndicator()),
              const SizedBox(height: 12),
              const Text(
                'جاري تحليل المكان بالذكاء الاصطناعي...',
                textAlign: TextAlign.center,
              ),
            ],
            if (_result.isNotEmpty) ...[
              const SizedBox(height: 25),
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: cardColor,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'وصف المكان',
                      style: TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.bold,
                        color: primaryColor,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      _result,
                      style: const TextStyle(fontSize: 16, height: 1.7),
                      textDirection: TextDirection.rtl,
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 20),
            const Text(
              'تنبيه: وصف الصورة قد لا يكتشف كل العوائق أو المخاطر. '
                  'لا تتحرك اعتمادًا على الوصف وحده، واستخدم العصا البيضاء '
                  'أو وسيلة المساعدة المعتادة.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Colors.redAccent,
                fontSize: 13,
                height: 1.6,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class SensorDashboardPage extends StatefulWidget {
  const SensorDashboardPage({super.key});

  @override
  State<SensorDashboardPage> createState() => _SensorDashboardPageState();
}

class _SensorDashboardPageState extends State<SensorDashboardPage> {
  Timer? _timer;

  Future<void> _checkObstacleAlert() async {
    if (_sensorData == null || _isSpeaking) return;

    final d1 = (_sensorData!['sensor1_cm'] as num?)?.toDouble() ?? -1;
    final d2 = (_sensorData!['sensor2_cm'] as num?)?.toDouble() ?? -1;

    final distances = [d1, d2].where((d) => d >= 0).toList();

    if (distances.isEmpty) return;

    final nearest = distances.reduce((a, b) => a < b ? a : b);

    String alert = '';

    if (nearest < 50) {
      alert = 'خطر، عائق قريب جدا';
    } else if (nearest <= 100) {
      alert = 'خلي بالك، يوجد عائق أمامك';
    }

    if (alert == _lastAlert) return;

    _lastAlert = alert;

    if (alert.isNotEmpty) {
      _isSpeaking = true;
      try {
        await speakVisionGuide(alert);
      } finally {
        _isSpeaking = false;
      }
    }
  }

  Map<String, dynamic>? _sensorData;

  bool _connected = false;
  bool _loading = true;
  bool _fetching = false;
  String _lastAlert = '';
  bool _isSpeaking = false;

  String _statusMessage = 'جاري الاتصال بالنظارة...';
  DateTime? _lastUpdate;

  @override
  void initState() {
    super.initState();

    _fetchSensors();

    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _fetchSensors());
  }

  Future<void> _fetchSensors() async {
    if (_fetching) return;

    _fetching = true;

    try {
      final response = await http
          .get(
        Uri.parse('$visionGuideServer/sensors/latest'),
        headers: basiraHeaders,
      )
          .timeout(const Duration(seconds: 5));

      if (response.statusCode != 200) {
        throw Exception('Server error: ${response.statusCode}');
      }

      final body = jsonDecode(response.body);

      if (body['status'] == 'success' && body['data'] != null) {
        final newData = Map<String, dynamic>.from(body['data']);

        if (!mounted) return;

        setState(() {
          _sensorData = newData;
          _connected = true;
          _loading = false;
          _statusMessage = 'النظارة متصلة وتستقبل البيانات';
          _lastUpdate = DateTime.now();
        });
        // إضافة التنبيه الصوتي
        if (!_fallAlertActive) {
          _checkObstacleAlert();
          _checkFallAlert();
        }
      } else {
        if (!mounted) return;

        setState(() {
          _connected = false;
          _loading = false;
          _statusMessage = 'السيرفر متصل، في انتظار بيانات ESP32';
        });
      }
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _connected = false;
        _loading = false;
        _statusMessage = 'تعذر الاتصال بالسيرفر';
      });
    } finally {
      _fetching = false;
    }
  }

  String? _lastFallEventId;
  bool _fallAlertActive = false;
  BuildContext? _fallDialogContext;
  bool _fallCancelledByVoice = false;
  final AudioRecorder _emergencyRecorder = AudioRecorder();

  bool _emergencyListening = false;

  Future<bool> _analyzeEmergencyAudio(String path) async {
    try {
      final request = http.MultipartRequest(
        'POST',
        Uri.parse('$visionGuideServer/voice'),
      );

      request.headers.addAll(basiraHeaders);

      request.files.add(
        await http.MultipartFile.fromPath(
          'audio',
          path,
          contentType: MediaType('audio', 'wav'),
        ),
      );

      final response = await request.send().timeout(
        const Duration(seconds: 10),
      );

      final body = await response.stream.bytesToString().timeout(
        const Duration(seconds: 10),
      );

      if (response.statusCode != 200) return false;

      final data = jsonDecode(body);

      return data['action'] == 'cancel_emergency';
    } catch (e) {
      debugPrint('Emergency voice analysis error: $e');
      return false;
    }
  }

  Future<void> _listenForEmergencyCancel() async {
    if (_emergencyListening ||
        !_fallAlertActive ||
        !mounted ||
        _fallDialogContext == null) {
      return;
    }

    _emergencyListening = true;

    final emergencyContext = _fallDialogContext;

    bool isEmergencyActive() {
      return mounted &&
          _fallAlertActive &&
          _fallDialogContext == emergencyContext;
    }

    try {
      // انتظار انتهاء تهيئة الميكروفون العادي
      while (basiraAssistantStarting) {
        if (!isEmergencyActive()) return;

        await Future.delayed(const Duration(milliseconds: 100));
      }

      if (!isEmergencyActive()) return;

      // إيقاف تسجيل المساعد الذكي
      if (basiraAssistantRecording) {
        await basiraStopAssistantRecording?.call();
      }

      if (!isEmergencyActive() || basiraAssistantRecording) {
        return;
      }

      // إيقاف الاستماع المحلي
      if (basiraOfflineListening || basiraOfflineSpeech.isListening) {
        await basiraOfflineSpeech.cancel();

        basiraOfflineListening = false;
        basiraOfflineListeningState.value = false;
      }

      if (!isEmergencyActive()) return;

      final hasPermission = await _emergencyRecorder.hasPermission();

      if (!hasPermission || !isEmergencyActive()) {
        return;
      }

      final directory = await getTemporaryDirectory();

      while (isEmergencyActive()) {
        if (basiraOnline.value == false) {
          await startBasiraOfflineEmergencyListening();

          if (!isEmergencyActive()) break;

          await Future.delayed(const Duration(milliseconds: 500));

          continue;
        }
        if (basiraAssistantRecording ||
            basiraAssistantStarting ||
            basiraOfflineListening ||
            basiraOfflineSpeech.isListening) {
          await Future.delayed(const Duration(milliseconds: 200));
          continue;
        }

        final path = '${directory.path}/basira_emergency.wav';

        try {
          await _emergencyRecorder.start(
            const RecordConfig(
              encoder: AudioEncoder.wav,
              sampleRate: 16000,
              numChannels: 1,
            ),
            path: path,
          );

          if (!isEmergencyActive()) {
            await _emergencyRecorder.cancel();
            break;
          }

          await Future.delayed(const Duration(seconds: 3));

          if (!isEmergencyActive()) {
            if (await _emergencyRecorder.isRecording()) {
              await _emergencyRecorder.cancel();
            }
            break;
          }

          final recordedPath = await _emergencyRecorder.stop();

          if (!isEmergencyActive()) break;

          if (recordedPath != null) {
            final cancelled = await _analyzeEmergencyAudio(recordedPath);

            if (cancelled && isEmergencyActive()) {
              basiraCancelEmergency?.call();
              break;
            }
          }
        } finally {
          try {
            if (await _emergencyRecorder.isRecording()) {
              await _emergencyRecorder.cancel();
            }

            final file = File(path);

            if (await file.exists()) {
              await file.delete();
            }
          } catch (e) {
            debugPrint('Emergency cleanup error: $e');
          }
        }
      }
    } catch (e) {
      debugPrint('Emergency listening error: $e');
    } finally {
      try {
        if (await _emergencyRecorder.isRecording()) {
          await _emergencyRecorder.cancel();
        }
      } catch (e) {
        debugPrint('Emergency recorder error: $e');
      }

      _emergencyListening = false;
    }
  }

  Future<void> _checkFallAlert() async {
    if (!mounted || _fallAlertActive) return;

    try {
      final response = await http
          .get(
        Uri.parse('$visionGuideServer/fall/latest'),
        headers: basiraHeaders,
      )
          .timeout(const Duration(seconds: 5));

      if (response.statusCode != 200) return;

      final body = jsonDecode(response.body);

      if (body['status'] != 'success') return;

      final event = body['event'];

      if (event == null) return;
      if (event['status'] != 'pending') return;

      final eventId = event['event_id']?.toString();

      if (eventId == null || eventId == _lastFallEventId || !mounted) return;

      _lastFallEventId = eventId;
      _fallAlertActive = true;

      await _showFallEmergency(eventId);
    } catch (e) {
      debugPrint('Fall detection error: $e');
    } finally {
      _fallAlertActive = false;
      basiraEmergencyActive = false;
    }
  }

  Future<void> _showFallEmergency(String eventId) async {
    if (!mounted) return;

    basiraEmergencyActive = true;

// Stop automatic wake listening
    final wasAutoWakeListening = basiraAutoWakeListening;

    await stopBasiraAutoWake();

    if (wasAutoWakeListening) {
      try {
        await basiraOfflineSpeech.cancel();

        basiraOfflineListening = false;
        basiraOfflineListeningState.value = false;
      } catch (e) {
        debugPrint('Emergency Auto Wake Stop Error: $e');
      }
    }

    if (!mounted) {
      basiraEmergencyActive = false;
      return;
    }

    bool cancelled = false;
    bool dialogClosing = false;

    _fallCancelledByVoice = false;

    int remainingSeconds = 30;

    final countdownStream = Stream<int>.periodic(
      const Duration(seconds: 1),
          (index) => 29 - index,
    ).take(30);

    await speakVisionGuide(
      'تم اكتشاف سقوط محتمل. هل أنت بخير؟ '
          'لو أنت بخير، قول أنا بخير لإلغاء الطوارئ.',
    );

    if (!mounted) return;

    try {
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) {
          _fallDialogContext = dialogContext;

          void closeEmergencyDialog({
            bool byVoice = false,
            bool byUser = false,
          }) {
            if (dialogClosing ||
                !_fallAlertActive ||
                !dialogContext.mounted ||
                _fallDialogContext != dialogContext ||
                ModalRoute.of(dialogContext)?.isCurrent != true) {
              return;
            }

            dialogClosing = true;

            if (byVoice) {
              _fallCancelledByVoice = true;
            }

            if (byVoice || byUser) {
              cancelled = true;
            }

            basiraCancelEmergency = null;
            _fallDialogContext = null;

            Navigator.of(dialogContext).pop();
          }

          basiraCancelEmergency = () {
            closeEmergencyDialog(byVoice: true);
          };

          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted &&
                _fallAlertActive &&
                !dialogClosing &&
                _fallDialogContext == dialogContext &&
                !_emergencyListening) {
              _listenForEmergencyCancel();
            }
          });

          return PopScope(
            canPop: false,
            child: AlertDialog(
              title: const Text('⚠️ تم اكتشاف سقوط محتمل'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('هل أنت بخير؟'),

                  const SizedBox(height: 20),

                  StreamBuilder<int>(
                    stream: countdownStream,
                    initialData: 30,
                    builder: (context, snapshot) {
                      remainingSeconds = snapshot.data ?? 30;

                      if (remainingSeconds == 0 && !dialogClosing) {
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          closeEmergencyDialog();
                        });
                      }

                      return Text(
                        '$remainingSeconds',
                        style: const TextStyle(
                          fontSize: 48,
                          fontWeight: FontWeight.bold,
                          color: Colors.red,
                        ),
                      );
                    },
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () {
                    closeEmergencyDialog(byUser: true);
                  },
                  child: const Text('أنا بخير - إلغاء'),
                ),
              ],
            ),
          );
        },
      );
    } finally {
      _fallDialogContext = null;
      basiraCancelEmergency = null;

      // إلغاء صلاحية جلسة الطوارئ المحلية
      basiraOfflineEmergencySession++;

      // إيقاف التعرف الصوتي المحلي
      try {
        if (basiraOfflineEmergencyListening ||
            basiraOfflineListening ||
            basiraOfflineSpeech.isListening) {
          await basiraOfflineSpeech.cancel();
        }
      } catch (e) {
        debugPrint('Offline emergency stop error: $e');
      } finally {
        basiraOfflineEmergencyListening = false;
        basiraOfflineListening = false;
        basiraOfflineListeningState.value = false;
      }

      // إيقاف تسجيل الطوارئ
      try {
        if (await _emergencyRecorder.isRecording()) {
          await _emergencyRecorder.cancel();
        }
      } catch (e) {
        debugPrint('Emergency recorder stop error: $e');
      }
    }

    if (_fallCancelledByVoice) {
      cancelled = true;
    }

    if (!mounted) return;

    if (cancelled) {
      await speakVisionGuide('تم إلغاء تنبيه الطوارئ');
    } else if (remainingSeconds == 0) {
      await speakVisionGuide(
        'انتهت مهلة الاستجابة. '
            'تم اكتشاف حالة طوارئ محتملة',
      );

      const bool enableAutomaticSOS = false;

      if (enableAutomaticSOS) {
        await sendEmergencySMS();
        await makeEmergencyCall();
      } else {
        debugPrint('BASIRA: Emergency SMS - TEST MODE');

        debugPrint('BASIRA: Automatic SOS - TEST MODE');
      }
    }

    try {
      await http
          .post(
        Uri.parse('$visionGuideServer/fall/$eventId/ack'),
        headers: basiraHeaders,
      )
          .timeout(const Duration(seconds: 5));
    } catch (e) {
      debugPrint('Fall acknowledgement error: $e');
    }
  }

  String _value(String key, {String unit = ''}) {
    final value = _sensorData?[key];

    if (value == null) return '--';

    if (value is num && value == -1) {
      return 'غير متاح';
    }

    return '$value$unit';
  }

  Widget _readingCard(String title, String value, IconData icon) {
    return Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(17),
      ),
      child: Row(
        children: [
          Icon(icon, color: primaryColor, size: 27),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(color: secondaryColor, fontSize: 13),
                ),
                const SizedBox(height: 6),
                Text(
                  value,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                  ),
                  textDirection: TextDirection.ltr,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionTitle(String title) {
    return Padding(
      padding: const EdgeInsets.only(top: 22, bottom: 12),
      child: Text(
        title,
        style: const TextStyle(
          fontSize: 19,
          fontWeight: FontWeight.bold,
          color: primaryColor,
        ),
      ),
    );
  }

  @override
  void dispose() {
    _timer?.cancel();

    _fallAlertActive = false;
    _fallDialogContext = null;
    basiraCancelEmergency = null;

    _emergencyRecorder.dispose().whenComplete(() {
      _emergencyListening = false;
      basiraEmergencyActive = false;
    });

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final distance1 = _sensorData?['sensor1_cm'];
    final distance2 = _sensorData?['sensor2_cm'];

    String obstacleStatus = 'في انتظار القراءات';

    if (_sensorData != null) {
      if ((distance1 is num && distance1 >= 0 && distance1 < 50) ||
          (distance2 is num && distance2 >= 0 && distance2 < 50)) {
        obstacleStatus = 'خطر: يوجد عائق قريب';
      } else if ((distance1 is num && distance1 >= 0 && distance1 <= 100) ||
          (distance2 is num && distance2 >= 0 && distance2 <= 100)) {
        obstacleStatus = 'تحذير: يوجد عائق أمامك';
      } else {
        obstacleStatus = 'المسافة آمنة حسب قراءات الحساسات';
      }
    }

    return Scaffold(
      appBar: AppBar(title: const Text('حالة النظارة')),
      body: RefreshIndicator(
        onRefresh: _fetchSensors,
        child: ListView(
          padding: const EdgeInsets.all(18),
          children: [
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: cardColor,
                borderRadius: BorderRadius.circular(18),
              ),
              child: Column(
                children: [
                  Icon(
                    _connected ? Icons.wifi_rounded : Icons.wifi_off_rounded,
                    color: _connected ? primaryColor : Colors.redAccent,
                    size: 45,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    _statusMessage,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                    ),
                  ),
                  if (_lastUpdate != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      'آخر تحديث: ${_lastUpdate!.hour.toString().padLeft(2, '0')}:'
                          '${_lastUpdate!.minute.toString().padLeft(2, '0')}:'
                          '${_lastUpdate!.second.toString().padLeft(2, '0')}',
                      style: const TextStyle(
                        color: secondaryColor,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ],
              ),
            ),

            if (_loading) ...[
              const SizedBox(height: 25),
              const Center(child: CircularProgressIndicator()),
            ],

            _sectionTitle('المسافات والعوائق'),

            _readingCard(
              'الحساس الأول',
              _value('sensor1_cm', unit: ' cm'),
              Icons.sensors,
            ),
            const SizedBox(height: 10),
            _readingCard(
              'الحساس الثاني',
              _value('sensor2_cm', unit: ' cm'),
              Icons.sensors,
            ),
            const SizedBox(height: 10),
            _readingCard(
              'حالة العوائق',
              obstacleStatus,
              Icons.warning_amber_rounded,
            ),

            _sectionTitle('حركة النظارة - MPU6050'),

            _readingCard('Accelerometer AX', _value('ax'), Icons.swap_horiz),
            const SizedBox(height: 10),
            _readingCard('Accelerometer AY', _value('ay'), Icons.swap_vert),
            const SizedBox(height: 10),
            _readingCard('Accelerometer AZ', _value('az'), Icons.height),
            const SizedBox(height: 10),
            _readingCard('Gyroscope GX', _value('gx'), Icons.rotate_right),
            const SizedBox(height: 10),
            _readingCard('Gyroscope GY', _value('gy'), Icons.rotate_left),
            const SizedBox(height: 10),
            _readingCard('Gyroscope GZ', _value('gz'), Icons.screen_rotation),

            _sectionTitle('الميكروفونات'),

            _readingCard(
              'مستوى صوت المايك الأول',
              _value('sound_level1'),
              Icons.mic,
            ),
            const SizedBox(height: 10),
            _readingCard(
              'مستوى صوت المايك الثاني',
              _value('sound_level2'),
              Icons.mic_none,
            ),

            const SizedBox(height: 25),

            FilledButton.icon(
              onPressed: _fetchSensors,
              icon: const Icon(Icons.refresh),
              label: const Text('تحديث القراءات الآن'),
            ),

            const SizedBox(height: 15),

            const Text(
              'القراءات دي للمراقبة والاختبار. لا تعتمد عليها وحدها '
                  'لتحديد أمان الحركة أو تجنب العوائق.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: secondaryColor,
                fontSize: 12,
                height: 1.6,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
