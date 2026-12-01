import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';

class NotificationService {
  NotificationService._();
  static final NotificationService instance = NotificationService._();

  final FlutterLocalNotificationsPlugin _localPlugin =
      FlutterLocalNotificationsPlugin();

  Timer? _dhikrTimer;
  static final GlobalKey<NavigatorState> navigatorKey =
      GlobalKey<NavigatorState>();

  static const List<String> _periodicReminders = [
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
          : {'route': 'radar_alert', if (category != null) 'category': category},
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
        'route': 'push_alert',
        if (category != null) 'category': category,
        if (targetExternalId != null) 'target_external_id': targetExternalId,
      },
    );
  }

  Future<void> initialize() async {
    const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
    const iosInit = DarwinInitializationSettings();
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

  void startPeriodicDhikrReminder({BuildContext? context}) {
    _dhikrTimer?.cancel();
    _dhikrTimer = Timer.periodic(const Duration(minutes: 15), (_) async {
      final randomText =
          _periodicReminders[Random().nextInt(_periodicReminders.length)];

      await showInstantLocalNotification(
        id: 3915,
        title: 'تذكير • صناع الدواء',
        body: randomText,
        payload: {'route': 'dhikr_reminder'},
      );

      final currentContext = context ?? navigatorKey.currentContext;
      if (currentContext != null && currentContext.mounted) {
        ScaffoldMessenger.of(currentContext).showSnackBar(
          SnackBar(
            content: Row(
              children: [
                const Icon(Icons.favorite_rounded, color: Colors.amber),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    randomText,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 6),
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          ),
        );
      }
    });
  }

  void stopPeriodicDhikrReminder() {
    _dhikrTimer?.cancel();
    _dhikrTimer = null;
  }

  Future<void> showInstantLocalNotification({
    required int id,
    required String title,
    required String body,
    required Map<String, dynamic> payload,
  }) async {
    const androidDetails = AndroidNotificationDetails(
      'sonaa_aldawa_offline_channel',
      'إشعارات صناع الدواء',
      channelDescription: 'إشعارات المحاضرات والتحضير والتذكيرات المحلية',
      importance: Importance.max,
      priority: Priority.high,
    );
    const details = NotificationDetails(
      android: androidDetails,
      iOS: DarwinNotificationDetails(),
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
        'session_id': sessionId,
        'subject_name': subjectName,
      },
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
        'session_id': sessionId,
      },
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
}
