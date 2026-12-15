import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tz;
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
  void Function(Map<String, dynamic> payload)? onDeepLinkTriggered;

  // قنوات إشعارات جديدة بصوت النظام الافتراضي (System Notification Sound)
  static const String _generalChannelId = 'sanaa_uni_general_sys_v1';
  static const String _generalChannelName = 'إشعارات رفيق الطالب الجامعي';
  static const String _scheduleChannelId = 'sanaa_uni_schedule_sys_v1';
  static const String _scheduleChannelName = 'تنبيهات المحاضرات والجدول';
  static const String _securityChannelId = 'sanaa_uni_security_sys_v1';
  static const String _securityChannelName = 'تنبيهات الأمان والتحضير';

  static List<String> customDhikrList = [
    'سبحان الله وبحمده، سبحان الله العظيم 🌿',
    'اللهم انفعني بما علمتني، وعلمني ما ينفعني، وزدني علماً 🤲',
    'اللهم صلِّ وسلم على نبينا محمد ﷺ',
    'لا إله إلا أنت سبحانك إني كنت من الظالمين ✨',
    'ربِّ اشرح لي صدري ويسّر لي أمري واحلل عقدة من لساني يفقهوا قولي 📖',
    'أستغفر الله العظيم الذي لا إله إلا هو الحي القيوم وأتوب إليه 🤍',
  ];

  Future<void> initialize() async {
    if (_initialized) return;

    try {
      tz.initializeTimeZones();
      tz.setLocalLocation(tz.getLocation('Asia/Aden'));
    } catch (_) {}

    const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
    const darwinInit = DarwinInitializationSettings(
      requestAlertPermission: true,
      requestBadgePermission: true,
      requestSoundPermission: true,
    );

    const initSettings = InitializationSettings(
      android: androidInit,
      iOS: darwinInit,
      macOS: darwinInit,
    );

    await _plugin.initialize(
      initSettings,
      onDidReceiveNotificationResponse: (NotificationResponse response) {
        final raw = response.payload;
        if (raw != null && raw.isNotEmpty) {
          try {
            final map = Map<String, dynamic>.from(jsonDecode(raw) as Map);
            onDeepLinkTriggered?.call(map);
          } catch (_) {}
        }
      },
    );

    final androidPlugin =
        _plugin.resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>();
    if (androidPlugin != null) {
      await androidPlugin.requestNotificationsPermission();
      await androidPlugin.createNotificationChannel(
        const AndroidNotificationChannel(
          _generalChannelId,
          _generalChannelName,
          description: 'الإشعارات العامة والأذكار بصوت نظام الهاتف',
          importance: Importance.high,
          playSound: true,
        ),
      );
      await androidPlugin.createNotificationChannel(
        const AndroidNotificationChannel(
          _scheduleChannelId,
          _scheduleChannelName,
          description: 'تذكير مواعيد المحاضرات والقاعات بصوت نظام الهاتف',
          importance: Importance.max,
          playSound: true,
        ),
      );
      await androidPlugin.createNotificationChannel(
        const AndroidNotificationChannel(
          _securityChannelId,
          _securityChannelName,
          description: 'رموز التحقق وتأكيد التحضير بصوت نظام الهاتف',
          importance: Importance.max,
          playSound: true,
        ),
      );
    }

    _initialized = true;
  }

  NotificationDetails _buildSystemSoundDetails({
    required String channelId,
    required String channelName,
    Importance importance = Importance.high,
    Priority priority = Priority.high,
  }) {
    final androidDetails = AndroidNotificationDetails(
      channelId,
      channelName,
      importance: importance,
      priority: priority,
      playSound: true, // صوت نظام التطبيق الافتراضي
      enableVibration: AppPrefs.vibrationEnabled,
      icon: '@mipmap/ic_launcher',
    );

    const darwinDetails = DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentSound: true, // صوت نظام iOS الافتراضي
    );

    return NotificationDetails(
      android: androidDetails,
      iOS: darwinDetails,
      macOS: darwinDetails,
    );
  }

  Future<void> showInstantNotification({
    required String title,
    required String body,
    bool bypassMute = false,
    String channelType = 'general',
    Map<String, dynamic>? payload,
  }) async {
    if (!bypassMute && !AppPrefs.notifyAll) return;
    if (!_initialized) {
      await initialize();
    }

    String chId = _generalChannelId;
    String chName = _generalChannelName;
    if (channelType == 'schedule') {
      chId = _scheduleChannelId;
      chName = _scheduleChannelName;
    } else if (channelType == 'security') {
      chId = _securityChannelId;
      chName = _securityChannelName;
    }

    final id = DateTime.now().millisecondsSinceEpoch.remainder(1000000);
    await _plugin.show(
      id,
      title,
      body,
      _buildSystemSoundDetails(
        channelId: chId,
        channelName: chName,
        importance: bypassMute ? Importance.max : Importance.high,
        priority: bypassMute ? Priority.max : Priority.high,
      ),
      payload: payload != null ? jsonEncode(payload) : null,
    );
  }

  Future<void> playSelectedTonePreview(String _) async {
    await SystemSound.play(SystemSoundType.alert);
    if (AppPrefs.vibrationEnabled) {
      await HapticFeedback.mediumImpact();
    }
    await showInstantNotification(
      title: AppPrefs.tr(
        '🔔 تجربة صوت إشعارات النظام',
        '🔔 System Notification Sound Test',
      ),
      body: AppPrefs.tr(
        'تم ضبط جميع إشعارات التطبيق على صوت النظام الافتراضي بنجاح.',
        'All app notifications are set to the default system sound.',
      ),
      bypassMute: true,
    );
  }

  static Future<void> sendPushNotification({
    required String title,
    required String body,
    String? targetGender,
    String? targetStudentId,
    String category = 'general',
    Map<String, dynamic>? data,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await UniversityCloudRouter.activeClient.from('announcements').insert({
        'title': title,
        'description': body,
        'target_gender': targetGender ?? 'all',
        'college_code': prefs.getString('college_code') ?? 'PHAR',
        'department_id': prefs.getString('department_id') ?? 'all',
        'level_number': prefs.getInt('level_number') ?? 0,
      });
    } catch (_) {}
  }

  void startPeriodicDhikrReminder({BuildContext? context}) {
    _dhikrTimer?.cancel();
    final mins = AppPrefs.dhikrIntervalMinutes;
    if (mins <= 0 || customDhikrList.isEmpty) return;

    _dhikrTimer = Timer.periodic(Duration(minutes: mins), (_) async {
      if (!AppPrefs.notifyAll || customDhikrList.isEmpty) return;
      final idx = Random().nextInt(customDhikrList.length);
      final dhikr = customDhikrList[idx];
      try {
        await showInstantNotification(
          title: AppPrefs.tr('🌿 ذكر وتذكير', '🌿 Daily Reminder'),
          body: dhikr,
          channelType: 'general',
        );
      } catch (_) {}
    });
  }

  void stopPeriodicDhikrReminder() {
    _dhikrTimer?.cancel();
    _dhikrTimer = null;
  }

  Future<void> syncScheduleOfflineAlarms(
      List<Map<String, dynamic>> schedules) async {
    if (!AppPrefs.notifyAll || !AppPrefs.notifyAcademic) return;
    if (!_initialized) {
      await initialize();
    }

    const dayMap = {
      'الاثنين': DateTime.monday,
      'الإثنين': DateTime.monday,
      'Monday': DateTime.monday,
      'الثلاثاء': DateTime.tuesday,
      'Tuesday': DateTime.tuesday,
      'الأربعاء': DateTime.wednesday,
      'Wednesday': DateTime.wednesday,
      'الخميس': DateTime.thursday,
      'Thursday': DateTime.thursday,
      'الجمعة': DateTime.friday,
      'Friday': DateTime.friday,
      'السبت': DateTime.saturday,
      'Saturday': DateTime.saturday,
      'الأحد': DateTime.sunday,
      'Sunday': DateTime.sunday,
    };

    try {
      await _plugin.cancelAll();
      int alarmId = 100;
      final now = tz.TZDateTime.now(tz.local);

      for (final lec in schedules) {
        final dayStr = (lec['day_name'] ?? lec['day'] ?? '').toString().trim();
        final targetWeekday = dayMap[dayStr];
        if (targetWeekday == null) continue;

        final timeRange = (lec['time_range'] ?? '').toString();
        final startMatch = RegExp(r'(\d{1,2}):(\d{2})').firstMatch(timeRange);
        if (startMatch == null) continue;

        final hour = int.tryParse(startMatch.group(1)!) ?? 8;
        final minute = int.tryParse(startMatch.group(2)!) ?? 0;

        var scheduled = tz.TZDateTime(
          tz.local,
          now.year,
          now.month,
          now.day,
          hour,
          minute,
        ).subtract(const Duration(minutes: 15));

        while (scheduled.weekday != targetWeekday || scheduled.isBefore(now)) {
          scheduled = scheduled.add(const Duration(days: 1));
        }

        final subj = (lec['subject_name'] ?? 'محاضرة').toString();
        final hall = (lec['hall'] ?? '---').toString();

        await _plugin.zonedSchedule(
          alarmId++,
          '⏰ تذكير محاضرة: $subj',
          'تبدأ المحاضرة بعد 15 دقيقة • القاعة: $hall',
          scheduled,
          _buildSystemSoundDetails(
            channelId: _scheduleChannelId,
            channelName: _scheduleChannelName,
            importance: Importance.max,
            priority: Priority.max,
          ),
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          uiLocalNotificationDateInterpretation:
              UILocalNotificationDateInterpretation.absoluteTime,
          matchDateTimeComponents: DateTimeComponents.dayOfWeekAndTime,
        );
      }
    } catch (_) {}
  }

  Future<void> triggerStudentCheckedInNotification({
    required String sessionId,
    required String subjectName,
    required String supervisorName,
  }) async {
    try {
      await showInstantNotification(
        title: AppPrefs.tr('✅ تم تأكيد حضورك', '✅ Attendance Confirmed'),
        body: AppPrefs.tr(
          'تم تسجيل حضورك في ($subjectName) بواسطة $supervisorName',
          'Checked in for ($subjectName) by $supervisorName',
        ),
        bypassMute: true,
        channelType: 'security',
        payload: {
          'resolved_target': 'student_fast_attendance_sheet',
          'session_id': sessionId,
        },
      );
    } catch (_) {}
  }

  Future<void> triggerRadarStartedNotification({
    required String sessionId,
    required String subjectName,
    String targetGender = 'all',
  }) async {
    try {
      await showInstantNotification(
        title: AppPrefs.tr('📡 جلسة تحضير نشطة', '📡 Active Attendance Radar'),
        body: AppPrefs.tr(
          'بدأت جلسة التحضير لمادة ($subjectName) — افتح أداة التحضير الآن',
          'Attendance started for ($subjectName) — open attendance tool now',
        ),
        bypassMute: true,
        channelType: 'security',
        payload: {
          'resolved_target': 'student_fast_attendance_sheet',
          'session_id': sessionId,
        },
      );
    } catch (_) {}
  }
}
