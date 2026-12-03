import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../app_prefs.dart';

class NotificationService {
  NotificationService._();
  static final NotificationService instance = NotificationService._();

  final FlutterLocalNotificationsPlugin _localPlugin =
      FlutterLocalNotificationsPlugin();

  Timer? _dhikrTimer;
  static final GlobalKey<NavigatorState> navigatorKey =
      GlobalKey<NavigatorState>();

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
        'route': data?['route'] ?? 'push_alert',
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
    final mins = AppPrefs.dhikrIntervalMinutes;
    if (mins <= 0) return;

    _dhikrTimer = Timer.periodic(Duration(minutes: mins), (_) async {
      if (!AppPrefs.notifyAll) return;
      final list = customDhikrList.isNotEmpty
          ? customDhikrList
          : ['سبحان الله وبحمده، سبحان الله العظيم 🌿'];
      final randomText = list[Random().nextInt(list.length)];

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

  Future<void> playSelectedTonePreview(String soundKey) async {
    if (soundKey == 'silent') {
      HapticFeedback.mediumImpact();
      return;
    }
    await SystemSound.play(SystemSoundType.alert);
    if (AppPrefs.vibrationEnabled) {
      HapticFeedback.lightImpact();
    }
  }

  Future<void> showInstantLocalNotification({
    required int id,
    required String title,
    required String body,
    required Map<String, dynamic> payload,
  }) async {
    if (!AppPrefs.notifyAll) return;
    final cat = payload['category']?.toString() ?? '';
    if (cat == 'academic' && !AppPrefs.notifyAcademic) return;
    if (cat == 'private' && !AppPrefs.notifyPrivate) return;
    if (cat == 'chat' && AppPrefs.muteBatchChat) return;

    final isSilent = AppPrefs.notificationSound == 'silent';
    final channelId = isSilent
        ? 'sonaa_aldawa_silent_v2'
        : 'sonaa_aldawa_${AppPrefs.notificationSound}_v2';

    final androidDetails = AndroidNotificationDetails(
      channelId,
      'إشعارات صناع الدواء',
      channelDescription: 'إشعارات المحاضرات والتحضير والتذكيرات المحلية',
      importance: Importance.max,
      priority: Priority.high,
      playSound: !isSilent,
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
