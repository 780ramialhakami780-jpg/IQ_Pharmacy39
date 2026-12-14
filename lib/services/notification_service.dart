import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:timezone/data/latest.dart' as tz;
import 'package:timezone/timezone.dart' as tz;
import '../app_prefs.dart';
import 'university_cloud_router.dart';

class NotificationService {
  NotificationService._();
  static final NotificationService instance = NotificationService._();

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  bool _initialized = false;
  Timer? _dhikrTimer;
  Timer? _onlineSyncTimer;
  RealtimeChannel? _notifChannel;
  void Function(Map<String, dynamic> payload)? onDeepLinkTriggered;

  static List<String> customDhikrList = [
    'سبحان الله وبحمده، سبحان الله العظيم 🌿',
    'اللهم صلِّ وسلم على نبينا محمد ﷺ',
    'اللهم علمنا ما ينفعنا وانفعنا بما علمتنا 🤲',
    'أستغفر الله العظيم وأتوب إليه ✨',
    'لا إله إلا الله وحده لا شريك له، له الملك وله الحمد 💚',
  ];

  static const String _academicChannelId = 'sonaa_academic_channel_v2';
  static const String _alarmChannelId = 'sonaa_schedule_alarms_v2';
  static const String _dhikrChannelId = 'sonaa_dhikr_channel_v2';

  Future<void> initialize() async {
    if (_initialized) return;

    tz.initializeTimeZones();
    try {
      tz.setLocalLocation(tz.getLocation('Asia/Aden'));
    } catch (_) {}

    const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
    const initSettings = InitializationSettings(android: androidInit);

    await _plugin.initialize(
      initSettings,
      onDidReceiveNotificationResponse: (details) {
        final raw = details.payload ?? '';
        if (raw.isNotEmpty) {
          try {
            final map = jsonDecode(raw) as Map<String, dynamic>;
            onDeepLinkTriggered?.call(map);
          } catch (_) {}
        }
      },
    );

    final androidPlugin = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    if (androidPlugin != null) {
      await androidPlugin.requestNotificationsPermission();
      await androidPlugin.requestExactAlarmsPermission();

      await androidPlugin.createNotificationChannel(
        const AndroidNotificationChannel(
          _academicChannelId,
          'إشعارات الجامعة والدفعة',
          description: 'إشعارات المحاضرات، التحضير، وأكواد استعادة الحساب',
          importance: Importance.max,
          playSound: true,
          sound: RawResourceAndroidNotificationSound('sonaa_chime'),
          enableVibration: true,
        ),
      );

      await androidPlugin.createNotificationChannel(
        const AndroidNotificationChannel(
          _alarmChannelId,
          'منبهات الجدول الدراسي (تعمل بدون نت)',
          description: 'تنبيهات مجدولة تلقائياً قبل المحاضرات حتى والتطبيق مغلق',
          importance: Importance.max,
          playSound: true,
          sound: RawResourceAndroidNotificationSound('sonaa_chime'),
          enableVibration: true,
        ),
      );

      await androidPlugin.createNotificationChannel(
        const AndroidNotificationChannel(
          _dhikrChannelId,
          'التذكير بالأذكار',
          description: 'تنبيهات الأذكار الدورية في الخلفية',
          importance: Importance.high,
          playSound: true,
          sound: RawResourceAndroidNotificationSound('sonaa_chime'),
        ),
      );
    }

    _initialized = true;

    await restoreOfflineSchedulesFromCache();
    await scheduleBackgroundDhikrAlarms();
    startOnlineNotificationListener();
  }

  Future<void> playSelectedTonePreview(String toneId) async {
    await showInstantNotification(
      title: '🔔 تجربة نغمة الإشعارات',
      body: 'هكذا ستصلك تنبيهات المحاضرات والإشعارات العامة',
      channelId: _academicChannelId,
      bypassMute: true,
    );
  }

  Future<void> showInstantNotification({
    required String title,
    required String body,
    String channelId = _academicChannelId,
    Map<String, dynamic>? payload,
    bool bypassMute = false,
  }) async {
    if (!bypassMute && !AppPrefs.notifyAll) return;
    if (!_initialized) await initialize();

    final details = NotificationDetails(
      android: AndroidNotificationDetails(
        channelId,
        channelId == _alarmChannelId
            ? 'منبهات الجدول الدراسي'
            : 'إشعارات الجامعة والدفعة',
        importance: Importance.max,
        priority: Priority.high,
        playSound: true,
        sound: const RawResourceAndroidNotificationSound('sonaa_chime'),
        enableVibration: AppPrefs.vibrationEnabled,
        styleInformation: BigTextStyleInformation(body),
      ),
    );

    final id = DateTime.now().millisecondsSinceEpoch.remainder(100000);
    await _plugin.show(
      id,
      title,
      body,
      details,
      payload: payload != null ? jsonEncode(payload) : null,
    );
  }

  Future<void> syncScheduleOfflineAlarms(
      List<Map<String, dynamic>> schedules) async {
    if (!_initialized) await initialize();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('offline_saved_schedules_alarms', jsonEncode(schedules));

    for (int i = 1000; i < 1200; i++) {
      await _plugin.cancel(i);
    }

    if (!AppPrefs.notifyAll || !AppPrefs.notifyAcademic) return;

    final dayMap = {
      'الإثنين': DateTime.monday,
      'الاثنين': DateTime.monday,
      'الثلاثاء': DateTime.tuesday,
      'الأربعاء': DateTime.wednesday,
      'الخميس': DateTime.thursday,
      'الجمعة': DateTime.friday,
      'السبت': DateTime.saturday,
      'الأحد': DateTime.sunday,
    };

    int alarmId = 1001;
    final now = tz.TZDateTime.now(tz.local);

    for (final lec in schedules) {
      final dayStr = (lec['day_name'] ?? lec['day'] ?? '').toString().trim();
      final targetWeekday = dayMap[dayStr];
      if (targetWeekday == null) continue;

      final timeRange = (lec['time_range'] ?? '').toString();
      final match = RegExp(r'(\d{1,2}):(\d{2})').firstMatch(timeRange);
      int hour = 8;
      int minute = 0;
      if (match != null) {
        hour = int.tryParse(match.group(1) ?? '8') ?? 8;
        minute = int.tryParse(match.group(2) ?? '0') ?? 0;
      }

      int daysUntil = (targetWeekday - now.weekday + 7) % 7;
      var scheduled = tz.TZDateTime(
        tz.local,
        now.year,
        now.month,
        now.day,
        hour,
        minute,
      ).add(Duration(days: daysUntil)).subtract(const Duration(minutes: 15));

      if (scheduled.isBefore(now)) {
        scheduled = scheduled.add(const Duration(days: 7));
      }

      final subName = (lec['subject_name'] ?? 'محاضرة دراسية').toString();
      final hall = (lec['hall'] ?? '').toString();

      try {
        await _plugin.zonedSchedule(
          alarmId++,
          '⏰ تذكير محاضرة: $subName',
          'تبدأ المحاضرة بعد 15 دقيقة${hall.isNotEmpty ? ' • القاعة: $hall' : ''}',
          scheduled,
          NotificationDetails(
            android: AndroidNotificationDetails(
              _alarmChannelId,
              'منبهات الجدول الدراسي (تعمل بدون نت)',
              importance: Importance.max,
              priority: Priority.high,
              playSound: true,
              sound: const RawResourceAndroidNotificationSound('sonaa_chime'),
              enableVibration: AppPrefs.vibrationEnabled,
            ),
          ),
          androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
          uiLocalNotificationDateInterpretation:
              UILocalNotificationDateInterpretation.absoluteTime,
          matchDateTimeComponents: DateTimeComponents.dayOfWeekAndTime,
        );
      } catch (_) {}
    }
  }

  Future<void> restoreOfflineSchedulesFromCache() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('offline_saved_schedules_alarms');
      if (raw != null && raw.isNotEmpty) {
        final list = (jsonDecode(raw) as List)
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
        if (list.isNotEmpty) {
          await syncScheduleOfflineAlarms(list);
        }
      }
    } catch (_) {}
  }

  Future<void> scheduleBackgroundDhikrAlarms() async {
    if (!_initialized) await initialize();
    for (int i = 2000; i < 2010; i++) {
      await _plugin.cancel(i);
    }
    if (!AppPrefs.notifyAll ||
        AppPrefs.dhikrIntervalMinutes <= 0 ||
        customDhikrList.isEmpty) {
      return;
    }

    final now = tz.TZDateTime.now(tz.local);
    final hours = [9, 13, 17, 21];
    for (int i = 0; i < hours.length; i++) {
      var target = tz.TZDateTime(
          tz.local, now.year, now.month, now.day, hours[i], 0);
      if (target.isBefore(now)) {
        target = target.add(const Duration(days: 1));
      }
      final text = customDhikrList[i % customDhikrList.length];
      try {
        await _plugin.zonedSchedule(
          2001 + i,
          '🌿 ذكر وتذكير',
          text,
          target,
          const NotificationDetails(
            android: AndroidNotificationDetails(
              _dhikrChannelId,
              'التذكير بالأذكار',
              importance: Importance.high,
              priority: Priority.high,
              playSound: true,
              sound: RawResourceAndroidNotificationSound('sonaa_chime'),
            ),
          ),
          androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
          uiLocalNotificationDateInterpretation:
              UILocalNotificationDateInterpretation.absoluteTime,
          matchDateTimeComponents: DateTimeComponents.time,
        );
      } catch (_) {}
    }
  }

  void startPeriodicDhikrReminder({BuildContext? context}) {
    _dhikrTimer?.cancel();
    final mins = AppPrefs.dhikrIntervalMinutes;
    if (!AppPrefs.notifyAll || mins <= 0) return;

    _dhikrTimer = Timer.periodic(Duration(minutes: mins), (_) async {
      if (!AppPrefs.notifyAll ||
          AppPrefs.dhikrIntervalMinutes <= 0 ||
          customDhikrList.isEmpty) {
        return;
      }
      final msg = customDhikrList[Random().nextInt(customDhikrList.length)];
      await showInstantNotification(
        title: '🌿 ذكر وتذكير',
        body: msg,
        channelId: _dhikrChannelId,
      );
    });
  }

  void stopPeriodicDhikrReminder() {
    _dhikrTimer?.cancel();
  }

  Future<void> triggerStudentCheckedInNotification({
    required String sessionId,
    required String subjectName,
    required String supervisorName,
  }) async {
    await showInstantNotification(
      title: '✅ تم تأكيد حضورك',
      body: 'المقرر: $subjectName • بواسطة: $supervisorName',
      payload: {'session_id': sessionId},
    );
  }

  static Future<void> sendPushNotification({
    required String title,
    required String body,
    String targetGender = 'all',
    String targetStudentId = '',
    String category = 'academic',
    Map<String, dynamic>? data,
  }) async {
    try {
      await UniversityCloudRouter.activeClient
          .from('push_notifications')
          .insert({
        'title': title,
        'body': body,
        'target_gender': targetGender,
        'target_student_id': targetStudentId,
        'category': category,
        'payload_json': jsonEncode(data ?? {}),
      });
    } catch (_) {}
  }

  void startOnlineNotificationListener() {
    _onlineSyncTimer?.cancel();
    _checkNewOnlineNotifications();
    _onlineSyncTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      _checkNewOnlineNotifications();
    });

    try {
      _notifChannel?.unsubscribe();
      _notifChannel = UniversityCloudRouter.activeClient
          .channel('public:push_notifications')
          .onPostgresChanges(
            event: PostgresChangeEvent.insert,
            schema: 'public',
            table: 'push_notifications',
            callback: (_) => _checkNewOnlineNotifications(),
          )
          .subscribe();
    } catch (_) {}
  }

  Future<void> _checkNewOnlineNotifications() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final myId = prefs.getString('student_id') ?? '';
      final myGender = prefs.getString('student_gender') ?? 'male';
      final lastSeenId = prefs.getInt('last_seen_push_notif_id') ?? 0;

      final rows = await UniversityCloudRouter.activeClient
          .from('push_notifications')
          .select()
          .gt('id', lastSeenId)
          .order('id', ascending: true)
          .limit(20)
          .timeout(const Duration(seconds: 7));

      if (rows.isEmpty) return;

      int maxId = lastSeenId;
      for (final r in rows) {
        final id = (r['id'] as num?)?.toInt() ?? 0;
        if (id > maxId) maxId = id;

        final targetSid = (r['target_student_id'] ?? '').toString().trim();
        final targetGen = (r['target_gender'] ?? 'all').toString().trim();
        final category = (r['category'] ?? 'academic').toString().trim();

        final isSecurityOtp = targetSid.isNotEmpty && category == 'security';

        if (targetSid.isNotEmpty) {
          if (myId.isEmpty || targetSid != myId) continue;
        } else if (targetGen != 'all' && targetGen != myGender) {
          continue;
        }

        if (!isSecurityOtp &&
            category == 'academic' &&
            !AppPrefs.notifyAcademic) {
          continue;
        }

        final title = (r['title'] ?? 'إشعار جديد').toString();
        final body = (r['body'] ?? '').toString();
        Map<String, dynamic> payload = {};
        try {
          payload = jsonDecode((r['payload_json'] ?? '{}').toString())
              as Map<String, dynamic>;
        } catch (_) {}

        await showInstantNotification(
          title: title,
          body: body,
          payload: payload,
          bypassMute: isSecurityOtp,
        );
      }

      await prefs.setInt('last_seen_push_notif_id', maxId);
    } catch (_) {}
  }
}
