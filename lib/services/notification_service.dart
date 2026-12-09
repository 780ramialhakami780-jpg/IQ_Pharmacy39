import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;
import '../app_prefs.dart';

class NotificationService {
  NotificationService._();
  static final NotificationService instance = NotificationService._();

  final FlutterLocalNotificationsPlugin _localPlugin =
      FlutterLocalNotificationsPlugin();

  Timer? _dhikrTimer;
  bool _initialized = false;
  static final GlobalKey<NavigatorState> navigatorKey =
      GlobalKey<NavigatorState>();

  static const String _unifiedChannelId = 'sonaa_aldawa_unified_v6';
  static const String _lectureChannelId = 'sonaa_aldawa_lectures_v6';
  static const String _attendanceChannelId = 'sonaa_aldawa_attendance_v6';
  static const String _dhikrChannelId = 'sonaa_aldawa_dhikr_v6';
  static const String _savedOfflineAlarmsKey = 'sonaa_offline_exact_alarms_v6';

  static List<String> customDhikrList = [
    'اذكر الله: سبحان الله وبحمده، سبحان الله العظيم 🌿',
    'صلِّ على النبي: اللهم صلِّ وسلم وبارك على نبينا محمد ﷺ 🤍',
    'دعاء: اللهم علمنا ما ينفعنا، وانفعنا بما علمتنا، وزدنا علماً 🤲',
    'اذكر الله: لا إله إلا الله وحده لا شريك له، له الملك وله الحمد ✨',
    'صلِّ على النبي: اللهم صلِّ على محمد وعلى آل محمد كما صليت على إبراهيم وعلى آل إبراهيم ﷺ',
    'دعاء: ربِّ اشرح لي صدري ويسّر لي أمري واحلل عقدة من لساني 🤲',
    'اذكر الله: أستغفر الله العظيم الذي لا إله إلا هو الحي القيوم وأتوب إليه 🌸',
    'دعاء: اللهم بارك لنا في أوقاتنا وجهودنا واجعلنا من صناع الدواء النافعين لأمتهم 💊🤲',
  ];

  void Function(Map<String, dynamic> payload)? onDeepLinkTriggered;

  static Future<void> showLocalAlert({
    required String title,
    required String body,
    String? payload,
    String? category,
  }) async {
    await instance.showInstantLocalNotification(
      id: DateTime.now().millisecondsSinceEpoch.remainder(100000),
      title: title,
      body: body,
      payload: payload != null
          ? {'raw': payload, if (category != null) 'category': category}
          : {
              'route': 'radar_alert',
              if (category != null) 'category': category
            },
    );
  }

  static Future<void> sendPushNotification({
    required String title,
    required String body,
    String? targetGender,
    String? targetExternalId,
    String? category,
    Map<String, dynamic>? data,
  }) async {
    await instance.showInstantLocalNotification(
      id: DateTime.now().millisecondsSinceEpoch.remainder(100000),
      title: title,
      body: body,
      payload: {
        ...?data,
        'route': data?['route'] ?? 'push_alert',
        if (category != null) 'category': category,
        if (targetExternalId != null) 'target_external_id': targetExternalId,
      },
    );
  }

  AndroidNotificationSound _getUnifiedAndroidSound() {
    return const RawResourceAndroidNotificationSound('sonaa_chime');
  }

  Future<void> initialize() async {
    if (_initialized) return;

    await AppPrefs.ensureUnifiedChimeFile();

    tz.initializeTimeZones();
    try {
      tz.setLocalLocation(tz.getLocation('Asia/Aden'));
    } catch (_) {
      tz.setLocalLocation(tz.UTC);
    }

    const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
    const iosInit = DarwinInitializationSettings(
      requestAlertPermission: true,
      requestBadgePermission: true,
      requestSoundPermission: true,
    );
    const initSettings = InitializationSettings(
      android: androidInit,
      iOS: iosInit,
    );

    await _localPlugin.initialize(
      initSettings,
      onDidReceiveNotificationResponse: (NotificationResponse response) {
        if (response.payload != null && response.payload!.isNotEmpty) {
          handleNotificationPayload(response.payload!);
        }
      },
    );

    final androidPlugin = _localPlugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    if (androidPlugin != null) {
      final unifiedSound = _getUnifiedAndroidSound();

      await androidPlugin.createNotificationChannel(
        AndroidNotificationChannel(
          _unifiedChannelId,
          'إشعارات صناع الدواء',
          description: 'إشعارات الدفعة والإعلانات والرسائل بنغمة موحدة',
          importance: Importance.max,
          playSound: true,
          sound: unifiedSound,
          enableVibration: true,
        ),
      );
      await androidPlugin.createNotificationChannel(
        AndroidNotificationChannel(
          _lectureChannelId,
          'تذكير وبدء المحاضرات (أوفلاين)',
          description: 'تنبيهات المحاضرات والتذكير المسبق حتى والتطبيق مغلق',
          importance: Importance.max,
          playSound: true,
          sound: unifiedSound,
          enableVibration: true,
        ),
      );
      await androidPlugin.createNotificationChannel(
        AndroidNotificationChannel(
          _attendanceChannelId,
          'بدء وقت التحضير (أوفلاين)',
          description: 'تنبيهات فتح التحضير للمحاضرات حتى والتطبيق مغلق',
          importance: Importance.max,
          playSound: true,
          sound: unifiedSound,
          enableVibration: true,
        ),
      );
      await androidPlugin.createNotificationChannel(
        AndroidNotificationChannel(
          _dhikrChannelId,
          'الأذكار والتذكير الدوري (أوفلاين)',
          description: 'تنبيهات الأذكار الدورية حتى والتطبيق مغلق',
          importance: Importance.high,
          playSound: true,
          sound: unifiedSound,
          enableVibration: true,
        ),
      );

      // طلب إذن الإشعارات القياسي فقط (Android 13+) دون فتح شاشة Alarms & reminders إطلاقاً
      await androidPlugin.requestNotificationsPermission();
    }

    _initialized = true;

    await _restorePersistedOfflineAlarms();

    final launchDetails =
        await _localPlugin.getNotificationAppLaunchDetails();
    if (launchDetails?.didNotificationLaunchApp == true &&
        launchDetails?.notificationResponse?.payload != null) {
      Future.delayed(const Duration(milliseconds: 500), () {
        handleNotificationPayload(
            launchDetails!.notificationResponse!.payload!);
      });
    }
  }

  /// جدولة إشعار محلي في الخلفية بالنغمة الموحدة ويعمل حتى والتطبيق مغلق
  Future<void> scheduleExactOfflineNotification({
    required int id,
    required String title,
    required String body,
    required DateTime scheduledTime,
    required String channelId,
    required String channelName,
    Map<String, dynamic> payload = const {},
    bool persist = true,
  }) async {
    if (!AppPrefs.notifyAll) return;
    if (!_initialized) await initialize();
    if (scheduledTime.isBefore(DateTime.now())) return;

    final tzDate = tz.TZDateTime.from(scheduledTime, tz.local);
    final unifiedSound = _getUnifiedAndroidSound();

    final androidDetails = AndroidNotificationDetails(
      channelId,
      channelName,
      channelDescription: channelName,
      importance: Importance.max,
      priority: Priority.max,
      playSound: true,
      sound: unifiedSound,
      enableVibration: AppPrefs.vibrationEnabled,
      category: AndroidNotificationCategory.alarm,
      visibility: NotificationVisibility.public,
      fullScreenIntent: true,
    );

    final details = NotificationDetails(
      android: androidDetails,
      iOS: const DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
      ),
    );

    try {
      await _localPlugin.zonedSchedule(
        id,
        title,
        body,
        tzDate,
        details,
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        uiLocalNotificationDateInterpretation:
            UILocalNotificationDateInterpretation.absoluteTime,
        payload: jsonEncode(payload),
      );
    } catch (_) {
      try {
        await _localPlugin.zonedSchedule(
          id,
          title,
          body,
          tzDate,
          details,
          androidScheduleMode: AndroidScheduleMode.alarmClock,
          uiLocalNotificationDateInterpretation:
              UILocalNotificationDateInterpretation.absoluteTime,
          payload: jsonEncode(payload),
        );
      } catch (_) {
        await _localPlugin.zonedSchedule(
          id,
          title,
          body,
          tzDate,
          details,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          uiLocalNotificationDateInterpretation:
              UILocalNotificationDateInterpretation.absoluteTime,
          payload: jsonEncode(payload),
        );
      }
    }

    if (persist) {
      await _persistAlarm({
        'id': id,
        'title': title,
        'body': body,
        'timestamp': scheduledTime.millisecondsSinceEpoch,
        'channelId': channelId,
        'channelName': channelName,
        'payload': payload,
      });
    }
  }

  /// جدولة تنبيهات الجدول الدراسي تلقائياً (التذكير قبل المحاضرة بـ 15 دقيقة + وقت بدء المحاضرة + وقت بدء التحضير) 100% أوفلاين
  Future<void> syncScheduleOfflineAlarms(
      List<Map<String, dynamic>> schedules) async {
    if (!AppPrefs.notifyAll || !AppPrefs.notifyAcademic) return;
    if (!_initialized) await initialize();

    const dayMap = {
      'الإثنين': DateTime.monday,
      'الاثنين': DateTime.monday,
      'الثلاثاء': DateTime.tuesday,
      'الأربعاء': DateTime.wednesday,
      'الاربعاء': DateTime.wednesday,
      'الخميس': DateTime.thursday,
      'الجمعة': DateTime.friday,
      'السبت': DateTime.saturday,
      'الأحد': DateTime.sunday,
      'الاحد': DateTime.sunday,
      'Monday': DateTime.monday,
      'Tuesday': DateTime.tuesday,
      'Wednesday': DateTime.wednesday,
      'Thursday': DateTime.thursday,
      'Friday': DateTime.friday,
      'Saturday': DateTime.saturday,
      'Sunday': DateTime.sunday,
    };

    for (int idx = 0; idx < schedules.length; idx++) {
      final lec = schedules[idx];
      final dayName = (lec['day_name'] ?? lec['day'] ?? '').toString().trim();
      final weekday = dayMap[dayName];
      if (weekday == null) continue;

      final subject =
          (lec['subject_name'] ?? lec['title'] ?? 'محاضرة').toString().trim();
      final hall = (lec['hall'] ?? 'القاعة').toString().trim();
      final timeRange = (lec['time_range'] ?? '').toString().trim();

      final parsed = _parseStartHourMinute(timeRange);
      if (parsed == null) continue;

      final nextStart = _nextInstanceOfWeekdayTime(
        weekday: weekday,
        hour: parsed.hour,
        minute: parsed.minute,
      );

      final int baseId = 40000 + ((lec['id'] ?? idx).hashCode.abs() % 5000);

      final reminderTime = nextStart.subtract(const Duration(minutes: 15));
      if (reminderTime.isAfter(DateTime.now())) {
        await scheduleExactOfflineNotification(
          id: baseId * 10 + 1,
          title: '⏰ تذكير بمحاضرة $subject',
          body: 'تبدأ المحاضرة بعد 15 دقيقة في $hall',
          scheduledTime: reminderTime,
          channelId: _lectureChannelId,
          channelName: 'تذكير وبدء المحاضرات (أوفلاين)',
          payload: {'route': 'lecture_reminder', 'category': 'academic'},
        );
      }

      await scheduleExactOfflineNotification(
        id: baseId * 10 + 2,
        title: '📚 بدأت الآن محاضرة $subject',
        body: 'المكان: $hall — نتمنى لك محاضرة موفقة',
        scheduledTime: nextStart,
        channelId: _lectureChannelId,
        channelName: 'تذكير وبدء المحاضرات (أوفلاين)',
        payload: {'route': 'lecture_start', 'category': 'academic'},
      );

      await scheduleExactOfflineNotification(
        id: baseId * 10 + 3,
        title: '📡 بدء وقت التحضير — $subject',
        body: 'افتح أداة التحضير الآن لتسجيل حضورك في $hall',
        scheduledTime: nextStart,
        channelId: _attendanceChannelId,
        channelName: 'بدء وقت التحضير (أوفلاين)',
        payload: {'route': 'attendance_open', 'category': 'academic'},
      );
    }
  }

  /// عرض الشريط العائم الأسود للأذكار داخل التطبيق لمدة 5 ثوانٍ
  void _showFloatingDhikrSnackBar(String text, {BuildContext? context}) {
    final targetCtx = context ?? navigatorKey.currentContext;
    if (targetCtx == null || !targetCtx.mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(targetCtx);
    if (messenger == null) return;

    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Row(
          children: [
            const Icon(Icons.auto_awesome_rounded,
                color: Colors.amberAccent, size: 20),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                text,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 13.5,
                ),
              ),
            ),
          ],
        ),
        backgroundColor: const Color(0xFF1E1E1E),
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        duration: const Duration(seconds: 5),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    );
  }

  /// تذكير الأذكار الدوري: يظهر كشريط أسود عائم لمدة 5 ثوانٍ داخل التطبيق بالإضافة لإشعارات الخلفية بالنغمة الموحدة
  void startPeriodicDhikrReminder({BuildContext? context}) {
    _dhikrTimer?.cancel();
    final mins = AppPrefs.dhikrIntervalMinutes;
    if (mins <= 0 || !AppPrefs.notifyAll) return;

    _scheduleBackgroundDhikrBatch(mins);

    final list = customDhikrList.isNotEmpty
        ? customDhikrList
        : ['سبحان الله وبحمده، سبحان الله العظيم 🌿'];

    // إظهار الذكر مباشرة في الشريط العائم الأسود لمدة 5 ثوانٍ عند الدخول للتطبيق
    Future.delayed(const Duration(seconds: 2), () {
      if (!AppPrefs.notifyAll) return;
      final firstText = list[Random().nextInt(list.length)];
      _showFloatingDhikrSnackBar(firstText, context: context);
    });

    _dhikrTimer = Timer.periodic(Duration(minutes: mins), (_) async {
      if (!AppPrefs.notifyAll) return;
      final randomText = list[Random().nextInt(list.length)];

      _showFloatingDhikrSnackBar(randomText, context: context);

      await showInstantLocalNotification(
        id: DateTime.now().millisecondsSinceEpoch.remainder(100000),
        title: '🌿 أذكار وتذكير • صناع الدواء',
        body: randomText,
        payload: {'route': 'dhikr_reminder'},
        customChannelId: _dhikrChannelId,
        customChannelName: 'الأذكار والتذكير الدوري (أوفلاين)',
      );
    });
  }

  Future<void> _scheduleBackgroundDhikrBatch(int intervalMinutes) async {
    if (!_initialized) await initialize();
    final list = customDhikrList.isNotEmpty
        ? customDhikrList
        : ['سبحان الله وبحمده، سبحان الله العظيم 🌿'];
    final now = DateTime.now();

    for (int i = 1; i <= 48; i++) {
      final fireTime = now.add(Duration(minutes: intervalMinutes * i));
      final text = list[(i - 1) % list.length];
      await scheduleExactOfflineNotification(
        id: 39100 + i,
        title: '🌿 أذكار وتذكير • صناع الدواء',
        body: text,
        scheduledTime: fireTime,
        channelId: _dhikrChannelId,
        channelName: 'الأذكار والتذكير الدوري (أوفلاين)',
        payload: {'route': 'dhikr_reminder'},
      );
    }
  }

  void stopPeriodicDhikrReminder() {
    _dhikrTimer?.cancel();
    _dhikrTimer = null;
  }

  Future<void> playSelectedTonePreview(String soundKey) async {
    await showInstantLocalNotification(
      id: 99887,
      title: '🔔 معاينة نغمة إشعارات صناع الدواء',
      body: 'هذه هي النغمة الموحدة المعتمدة لكافة إشعارات التطبيق.',
      payload: {'route': 'tone_preview'},
    );
  }

  Future<void> showInstantLocalNotification({
    required int id,
    required String title,
    required String body,
    required Map<String, dynamic> payload,
    String? customChannelId,
    String? customChannelName,
  }) async {
    if (!AppPrefs.notifyAll) return;
    if (!_initialized) await initialize();

    final cat = payload['category']?.toString() ?? '';
    if (cat == 'academic' && !AppPrefs.notifyAcademic) return;
    if (cat == 'private' && !AppPrefs.notifyPrivate) return;
    if (cat == 'chat' && AppPrefs.muteBatchChat) return;

    final unifiedSound = _getUnifiedAndroidSound();
    final chId = customChannelId ?? _unifiedChannelId;
    final chName = customChannelName ?? 'إشعارات صناع الدواء';

    final androidDetails = AndroidNotificationDetails(
      chId,
      chName,
      channelDescription: 'إشعارات المحاضرات والتحضير والتذكيرات المحلية',
      importance: Importance.max,
      priority: Priority.max,
      playSound: true,
      sound: unifiedSound,
      enableVibration: AppPrefs.vibrationEnabled,
    );
    const iosDetails = DarwinNotificationDetails();
    final details = NotificationDetails(
      android: androidDetails,
      iOS: iosDetails,
    );

    await _localPlugin.show(
      id,
      title,
      body,
      details,
      payload: jsonEncode(payload),
    );
  }

  Future<void> triggerAttendanceWindowNotification({
    required String sessionId,
    required String subjectName,
  }) async {
    await showInstantLocalNotification(
      id: sessionId.hashCode,
      title: '📡 بدأ وقت التحضير الافتراضي',
      body: 'محاضرة $subjectName — اضغط لفتح أداة التحضير مباشرة',
      payload: {
        'route': 'attendance_open',
        'category': 'academic',
        'session_id': sessionId,
        'subject_name': subjectName,
      },
      customChannelId: _attendanceChannelId,
      customChannelName: 'بدء وقت التحضير (أوفلاين)',
    );
  }

  Future<void> triggerStudentCheckedInNotification({
    required String sessionId,
    required String subjectName,
    required String supervisorName,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final locked = prefs.getStringList('locked_attendance_sessions') ?? [];
    if (!locked.contains(sessionId)) {
      locked.add(sessionId);
      await prefs.setStringList('locked_attendance_sessions', locked);
    }

    await showInstantLocalNotification(
      id: ('checked_$sessionId').hashCode,
      title: '✅ تم تحضيرك بنجاح',
      body:
          'تم تسجيل حضورك في ($subjectName) بواسطة: $supervisorName. تم قفل التحضير لهذه الجلسة.',
      payload: {
        'route': 'attendance_confirmed',
        'category': 'academic',
        'session_id': sessionId,
      },
      customChannelId: _attendanceChannelId,
      customChannelName: 'بدء وقت التحضير (أوفلاين)',
    );
  }

  Future<void> handleNotificationPayload(String rawPayload) async {
    try {
      final Map<String, dynamic> data = jsonDecode(rawPayload);
      await routeFromPayloadMap(data);
    } catch (_) {}
  }

  Future<void> routeFromPayloadMap(Map<String, dynamic> data) async {
    final prefs = await SharedPreferences.getInstance();
    final isAdmin = prefs.getBool('is_admin') ?? false;
    final route = data['route']?.toString() ?? '';

    final enrichedPayload = Map<String, dynamic>.from(data);
    if (route == 'attendance_open') {
      enrichedPayload['resolved_target'] =
          isAdmin ? 'admin_radar_screen' : 'student_fast_attendance_sheet';
    }

    if (onDeepLinkTriggered != null) {
      onDeepLinkTriggered!(enrichedPayload);
    }
  }

  Future<void> _persistAlarm(Map<String, dynamic> alarm) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_savedOfflineAlarmsKey);
      final List<Map<String, dynamic>> list = raw != null && raw.isNotEmpty
          ? List<Map<String, dynamic>>.from(
              (jsonDecode(raw) as List)
                  .map((e) => Map<String, dynamic>.from(e as Map)),
            )
          : [];
      list.removeWhere((e) => e['id'] == alarm['id']);
      list.add(alarm);
      await prefs.setString(_savedOfflineAlarmsKey, jsonEncode(list));
    } catch (_) {}
  }

  Future<void> _restorePersistedOfflineAlarms() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_savedOfflineAlarmsKey);
      if (raw == null || raw.isEmpty) return;
      final list = List<Map<String, dynamic>>.from(
        (jsonDecode(raw) as List)
            .map((e) => Map<String, dynamic>.from(e as Map)),
      );
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final valid = <Map<String, dynamic>>[];

      for (final a in list) {
        final ts = (a['timestamp'] as num).toInt();
        if (ts > nowMs) {
          valid.add(a);
          await scheduleExactOfflineNotification(
            id: (a['id'] as num).toInt(),
            title: (a['title'] ?? '').toString(),
            body: (a['body'] ?? '').toString(),
            scheduledTime: DateTime.fromMillisecondsSinceEpoch(ts),
            channelId: (a['channelId'] ?? _lectureChannelId).toString(),
            channelName:
                (a['channelName'] ?? 'تنبيهات صناع الدواء').toString(),
            payload: Map<String, dynamic>.from((a['payload'] ?? {}) as Map),
            persist: false,
          );
        }
      }
      await prefs.setString(_savedOfflineAlarmsKey, jsonEncode(valid));
    } catch (_) {}
  }

  ({int hour, int minute})? _parseStartHourMinute(String timeRange) {
    final match = RegExp(r'(\d{1,2}):(\d{2})').firstMatch(timeRange);
    if (match == null) return null;
    int hour = int.tryParse(match.group(1)!) ?? 8;
    final int minute = int.tryParse(match.group(2)!) ?? 0;
    if (hour >= 1 && hour <= 5 && !timeRange.contains('ص')) {
      hour += 12;
    }
    return (hour: hour, minute: minute);
  }

  DateTime _nextInstanceOfWeekdayTime({
    required int weekday,
    required int hour,
    required int minute,
  }) {
    final now = DateTime.now();
    DateTime scheduled = DateTime(now.year, now.month, now.day, hour, minute);
    while (scheduled.weekday != weekday || !scheduled.isAfter(now)) {
      scheduled = scheduled.add(const Duration(days: 1));
    }
    return scheduled;
  }
}
