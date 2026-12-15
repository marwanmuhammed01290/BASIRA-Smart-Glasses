import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tz;
import 'package:timezone/timezone.dart' as tz;
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/services.dart';

import 'dart:convert';

class SmartReminder {
  static const MethodChannel _voiceChannel =
  MethodChannel('basira/reminders');
  static final ValueNotifier<int> appointmentsChanged =
  ValueNotifier<int>(0);

  static Future<void> addVoiceAppointment({
    required String title,
    required DateTime appointmentTime,
  }) async {
    title = title.trim();

    if (title.isEmpty) {
      throw Exception('اسم الموعد غير محدد');
    }

    if (!appointmentTime.isAfter(DateTime.now())) {
      throw Exception('الموعد يجب أن يكون في المستقبل');
    }

    final prefs = await SharedPreferences.getInstance();

    final saved = prefs.getString('basira_appointments');

    final appointments = saved == null
        ? <Map<String, dynamic>>[]
        : List<Map<String, dynamic>>.from(jsonDecode(saved));

    final id = (prefs.getInt('basira_reminder_id') ?? 0) + 1;

    if (!await prefs.setInt('basira_reminder_id', id)) {
      throw Exception('تعذر حفظ رقم الموعد');
    }

    try {
      await scheduleAppointment(
        id: id,
        title: title,
        appointmentTime: appointmentTime,
      );

      appointments.add({
        'id': id,
        'title': title,
        'time': appointmentTime.toIso8601String(),
      });

      final success = await prefs.setString(
        'basira_appointments',
        jsonEncode(appointments),
      );

      if (!success) {
        throw Exception('تعذر حفظ الموعد');
      }

      appointmentsChanged.value++;

    } catch (e) {
      await cancelAppointment(id);
      rethrow;
    }
  }
  static final FlutterLocalNotificationsPlugin _notifications =
  FlutterLocalNotificationsPlugin();

  static Future<void> initialize() async {
    tz.initializeTimeZones();

    final localTimezone = await FlutterTimezone.getLocalTimezone();
    tz.setLocalLocation(tz.getLocation(localTimezone.identifier));

    const settings = InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
    );

    await _notifications.initialize(settings: settings);

    final android = _notifications
        .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
    >();

    await android?.requestNotificationsPermission();
    await android?.requestExactAlarmsPermission();
  }

  static Future<void> scheduleAppointment({
    required int id,
    required String title,
    required DateTime appointmentTime,
  }) async {
    final reminders = <int, String>{
      30: 'باقي نصف ساعة',
      15: 'باقي ربع ساعة',
      5: 'باقي خمس دقائق',
      1: 'باقي دقيقة واحدة',
      0: 'حان الآن موعدك',
    };

    for (final reminder in reminders.entries) {
      final notificationTime = appointmentTime.subtract(
        Duration(minutes: reminder.key),
      );

      if (!notificationTime.isAfter(DateTime.now())) {
        continue;
      }

      await _notifications.zonedSchedule(
        id: id * 100 + reminder.key,
        title: 'BASIRA - تذكير بالموعد',
        body: '${reminder.value}: $title',
        scheduledDate: tz.TZDateTime.from(notificationTime, tz.local),
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            'basira_reminders',
            'Smart Reminders',
            channelDescription: 'Appointment reminders',
            importance: Importance.max,
            priority: Priority.high,
            playSound: true,
            enableVibration: true,
          ),
        ),
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
      );
      await _voiceChannel.invokeMethod('scheduleReminder', {
        'id': id * 100 + reminder.key,
        'time': notificationTime.millisecondsSinceEpoch,
        'message': '${reminder.value}: $title',
      });
    }
  }

  static Future<String> todayAppointments() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString('basira_appointments');
    final now = DateTime.now();
    final items = saved == null ? <Map<String, dynamic>>[] :
    List<Map<String, dynamic>>.from(jsonDecode(saved));
    final today = items.where((item) {
      final t = DateTime.tryParse(item['time'].toString())?.toLocal();
      return t != null && t.year == now.year && t.month == now.month && t.day == now.day;
    }).toList()..sort((a,b) => DateTime.parse(a['time']).compareTo(DateTime.parse(b['time'])));
    if (today.isEmpty) return 'مفيش مواعيد مسجلة النهارده';
    return today.map((item) {
      final t = DateTime.parse(item['time']).toLocal();
      final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
      return "${item['title']} الساعة $h و${t.minute} دقيقة ${t.hour < 12 ? 'صباحا' : 'مساء'}";
    }).join('. ');
  }

  static Future<void> cancelAppointment(int id) async {
    for (final minute in [30, 15, 5, 1, 0]) {
      await _notifications.cancel(
        id: id * 100 + minute,
      );

      await _voiceChannel.invokeMethod('cancelReminder', {
        'id': id * 100 + minute,
      });
    }
  }

}

class SmartReminderPage extends StatefulWidget {
  const SmartReminderPage({super.key});

  @override
  State<SmartReminderPage> createState() => _SmartReminderPageState();
}

class _SmartReminderPageState extends State<SmartReminderPage> {
  final TextEditingController _titleController = TextEditingController();

  List<Map<String, dynamic>> _appointments = [];
  bool _saving = false;

  @override
  void initState() {
    super.initState();

    SmartReminder.appointmentsChanged.addListener(
      _loadAppointments,
    );

    _loadAppointments();
  }

  Future<void> _loadAppointments() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString('basira_appointments');

    if (saved != null && mounted) {
      setState(() {
        _appointments = List<Map<String, dynamic>>.from(jsonDecode(saved));
      });
    }
  }

  Future<void> _saveAppointments() async {
    final prefs = await SharedPreferences.getInstance();

    await prefs.setString('basira_appointments', jsonEncode(_appointments));
  }

  Future<void> _addAppointment() async {
    final title = _titleController.text.trim();

    if (title.isEmpty || _saving) return;

    final date = await showDatePicker(
      context: context,
      initialDate: DateTime.now(),
      firstDate: DateTime.now(),
      lastDate: DateTime(2100),
    );

    if (date == null || !mounted) return;

    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.now(),
    );

    if (time == null || !mounted) return;

    final appointmentTime = DateTime(
      date.year,
      date.month,
      date.day,
      time.hour,
      time.minute,
    );

    if (!appointmentTime.isAfter(DateTime.now())) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('اختار موعد في المستقبل')));
      return;
    }

    setState(() => _saving = true);

    final prefs = await SharedPreferences.getInstance();
    final id = (prefs.getInt('basira_reminder_id') ?? 0) + 1;
    await prefs.setInt('basira_reminder_id', id);

    try {
      await SmartReminder.scheduleAppointment(
        id: id,
        title: title,
        appointmentTime: appointmentTime,
      );

      _appointments.add({
        'id': id,
        'title': title,
        'time': appointmentTime.toIso8601String(),
      });

      await _saveAppointments();

      if (!mounted) return;

      _titleController.clear();

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم تسجيل الموعد والتنبيهات بنجاح')),
      );
    } catch (e) {
      await SmartReminder.cancelAppointment(id);

      if (!mounted) return;

      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('تعذر تسجيل الموعد: $e')));
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  Future<void> _deleteAppointment(int id) async {
    await SmartReminder.cancelAppointment(id);

    _appointments.removeWhere((appointment) => appointment['id'] == id);

    await _saveAppointments();

    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    SmartReminder.appointmentsChanged.removeListener(
      _loadAppointments,
    );

    _titleController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('المواعيد الذكية'), centerTitle: true),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            const Icon(Icons.alarm_rounded, size: 65, color: Color(0xFF20D6B0)),

            const SizedBox(height: 15),

            const Text(
              'بصيرة هتفكرك بمواعيدك المهمة',
              style: TextStyle(fontSize: 18),
            ),

            const SizedBox(height: 20),

            TextField(
              controller: _titleController,
              decoration: const InputDecoration(
                labelText: 'اسم الموعد',
                hintText: 'مثلاً: موعد الدكتور',
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.event),
              ),
            ),

            const SizedBox(height: 15),

            SizedBox(
              width: double.infinity,
              height: 50,
              child: ElevatedButton.icon(
                onPressed: _saving ? null : _addAppointment,
                icon: const Icon(Icons.add_alarm),
                label: const Text('إضافة موعد جديد'),
              ),
            ),

            const SizedBox(height: 20),

            const Divider(),

            const Text(
              'مواعيدي',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
            ),

            const SizedBox(height: 10),

            Expanded(
              child: _appointments.isEmpty
                  ? const Center(child: Text('لا توجد مواعيد مسجلة'))
                  : ListView.builder(
                itemCount: _appointments.length,
                itemBuilder: (context, index) {
                  final appointment = _appointments[index];

                  final time = DateTime.parse(appointment['time']);

                  final formattedTime = TimeOfDay.fromDateTime(time)
                      .format(context);

                  return Card(
                    child: ListTile(
                      leading: const Icon(
                        Icons.access_time,
                        color: Color(0xFF20D6B0),
                      ),
                      title: Text(appointment['title']),
                      subtitle: Text(
                        '${time.day}/${time.month}/${time.year}'
                            ' - $formattedTime',
                      ),
                      trailing: IconButton(
                        tooltip: 'حذف الموعد',
                        icon: const Icon(
                          Icons.delete_outline,
                          color: Colors.redAccent,
                        ),
                        onPressed: () =>
                            _deleteAppointment(appointment['id']),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
