import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:onesignal_flutter/onesignal_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

const String _oneSignalAppId = 'ba4385de-98c4-41e9-b94e-04fb783a241e';

class NotificationService {
  static bool _initialized = false;
  static Timer? _tagSyncTimer;
  static Timer? _offlineScheduleTimer;
  static final FlutterLocalNotificationsPlugin _localNotifs = FlutterLocalNotificationsPlugin();

  static Future<void> init() async {
    if (kIsWeb) return;
    if (!_initialized) {
      _initialized = true;
      try {
        const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
        const initSettings = InitializationSettings(android: androidInit);
        await _localNotifs.initialize(initSettings);
      } catch (_) {}

      try {
        OneSignal.initialize(_oneSignalAppId);
      } catch (_) {}
    }

    unawaited(_setupUserAndPermissions());
    _startOfflineLectureWatcher();
  }

  static Future<void> _setupUserAndPermissions() async {
    try {
      await OneSignal.Notifications.requestPermission(true);
      await syncUserTags();

      _tagSyncTimer?.cancel();
      _tagSyncTimer = Timer.periodic(const Duration(seconds: 20), (_) {
        syncUserTags();
      });
    } catch (_) {}
  }

  static Future<void> syncUserTags() async {
    if (kIsWeb) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final isRegistered = prefs.getBool('is_registered') ?? false;
      final myId = (prefs.getString('student_id') ?? '').trim();
      final gender = (prefs.getString('student_gender') ?? 'male').trim();

      if (isRegistered && myId.isNotEmpty) {
        try {
          await OneSignal.login(myId);
        } catch (_) {}
      }

      final masterEnabled = prefs.getBool('notif_master_enabled') ?? true;
      final academicEnabled = prefs.getBool('notif_academic_enabled') ?? true;
      final supportEnabled = prefs.getBool('notif_support_enabled') ?? true;
      final batchChatMuted = prefs.getBool('notif_batch_chat_muted') ?? false;

      final Map<String, String> tags = <String, String>{
        'student_id': myId,
        'gender': gender,
        'master_notif': masterEnabled.toString(),
        'academic_notif': academicEnabled.toString(),
        'support_notif': supportEnabled.toString(),
        'mute_chat': batchChatMuted.toString(),
      };

      await OneSignal.User.addTags(tags);
    } catch (_) {}
  }

  static Future<void> showLocalAlert({
    required String title,
    required String body,
    String category = 'academic',
  }) async {
    if (kIsWeb) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final masterOn = prefs.getBool('notif_master_enabled') ?? true;
      if (!masterOn) return;

      if (category == 'chat' && (prefs.getBool('notif_batch_chat_muted') ?? false)) {
        return;
      }
      if (category == 'support' && !(prefs.getBool('notif_support_enabled') ?? true)) {
        return;
      }
      if (category == 'academic' && !(prefs.getBool('notif_academic_enabled') ?? true)) {
        return;
      }

      const androidDetails = AndroidNotificationDetails(
        'iq_pharmacy39_channel',
        'إشعارات دفعة 39 صيدلة',
        channelDescription: 'تنبيهات المحاضرات، بدء التحضير، والملفات',
        importance: Importance.max,
        priority: Priority.high,
        playSound: true,
      );
      const details = NotificationDetails(android: androidDetails);
      final notifId = DateTime.now().millisecondsSinceEpoch.remainder(100000);
      await _localNotifs.show(notifId, title, body, details);
    } catch (_) {}
  }

  static Future<void> sendPushNotification({
    required String title,
    required String body,
    String targetGender = 'all',
    String? targetExternalId,
    String category = 'academic',
  }) async {
    await showLocalAlert(title: title, body: body, category: category);

    if (kIsWeb) return;
    try {
      final Map<String, dynamic> payload = <String, dynamic>{
        'app_id': _oneSignalAppId,
        'headings': {'en': title, 'ar': title},
        'contents': {'en': body, 'ar': body},
        'data': {'category': category, 'target_gender': targetGender},
      };

      if (targetExternalId != null && targetExternalId.trim().isNotEmpty) {
        payload['include_aliases'] = {
          'external_id': [targetExternalId.trim()]
        };
        payload['target_channel'] = 'push';
      } else if (targetGender == 'male' || targetGender == 'female') {
        payload['filters'] = [
          {'field': 'tag', 'key': 'gender', 'relation': '=', 'value': targetGender}
        ];
      } else {
        payload['included_segments'] = ['Total Subscriptions'];
      }

      final client = HttpClient();
      client.connectionTimeout = const Duration(seconds: 6);
      try {
        final req = await client.postUrl(Uri.parse('https://api.onesignal.com/notifications'));
        req.headers.set('Content-Type', 'application/json; charset=utf-8');
        final bodyBytes = utf8.encode(jsonEncode(payload));
        req.contentLength = bodyBytes.length;
        req.add(bodyBytes);
        final resp = await req.close();
        await resp.drain<void>();
      } finally {
        client.close();
      }
    } catch (_) {}
  }

  static void _startOfflineLectureWatcher() {
    if (kIsWeb) return;
    unawaited(evaluateOfflineLectureAlerts());
    _offlineScheduleTimer?.cancel();
    _offlineScheduleTimer = Timer.periodic(const Duration(seconds: 45), (_) {
      unawaited(evaluateOfflineLectureAlerts());
    });
  }

  static Future<void> evaluateOfflineLectureAlerts() async {
    if (kIsWeb) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final now = DateTime.now();
      final dateKey = '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';

      List<dynamic> cachedSchedule = [];
      try {
        cachedSchedule = jsonDecode(prefs.getString('cache_schedule') ?? '[]') as List<dynamic>;
      } catch (_) {}

      final List<Map<String, dynamic>> slots = [];

      for (final item in cachedSchedule) {
        if (item is! Map) continue;
        final timeRange = (item['time_range'] ?? '').toString();
        final match = RegExp(r'(\d{1,2})\s*:\s*(\d{2})').firstMatch(timeRange);
        if (match != null) {
          final h = int.tryParse(match.group(1) ?? '') ?? -1;
          final m = int.tryParse(match.group(2) ?? '') ?? 0;
          if (h >= 0 && h <= 23) {
            final startDt = DateTime(now.year, now.month, now.day, h, m);
            slots.add({
              'id': 'sched_${item['id'] ?? '${h}_$m'}',
              'label': (item['subject_name'] ?? 'محاضرة').toString(),
              'start': startDt,
              'attStart': startDt.add(const Duration(minutes: 30)),
            });
          }
        }
      }

      if (slots.isEmpty) {
        const defaultCourses = [
          {'code': 'PHAR-101', 'name': 'صيدلة فيزيائية', 'h': 10},
          {'code': 'ENGL-102', 'name': 'لغة إنجليزية 2', 'h': 8},
          {'code': 'ANAT-103', 'name': 'تشريح وأنسجة', 'h': 8},
          {'code': 'COMP-104', 'name': 'مهارات حاسوب', 'h': 10},
          {'code': 'CALC-105', 'name': 'حسابات صيدلانية', 'h': 12},
          {'code': 'ARAB-106', 'name': 'لغة عربية 2', 'h': 14},
        ];
        for (final dc in defaultCourses) {
          final h = dc['h'] as int;
          final startDt = DateTime(now.year, now.month, now.day, h, 0);
          slots.add({
            'id': 'def_${dc['code']}',
            'label': '${dc['code']} - ${dc['name']}',
            'start': startDt,
            'attStart': startDt.add(const Duration(minutes: 30)),
          });
        }
      }

      for (final sl in slots) {
        final sid = sl['id'].toString();
        final label = sl['label'].toString();
        final startDt = sl['start'] as DateTime;
        final attStartDt = sl['attStart'] as DateTime;

        final preAlertKey = 'pre15_${dateKey}_$sid';
        final minsToStart = startDt.difference(now).inMinutes;
        if (minsToStart >= 0 && minsToStart <= 15 && !(prefs.getBool(preAlertKey) ?? false)) {
          await prefs.setBool(preAlertKey, true);
          await showLocalAlert(
            title: '⏰ تذكير بقرب موعد المحاضرة (15 دقيقة)',
            body: 'تبدأ محاضرة ($label) بعد ${minsToStart == 0 ? 'لحظات' : '$minsToStart دقيقة'}.',
            category: 'academic',
          );
        }

        final attAlertKey = 'attstart_${dateKey}_$sid';
        final diffFromAttStart = now.difference(attStartDt).inMinutes;
        if (diffFromAttStart >= 0 && diffFromAttStart <= 15 && !(prefs.getBool(attAlertKey) ?? false)) {
          await prefs.setBool(attAlertKey, true);
          await showLocalAlert(
            title: '📡 بدأ وقت التحضير الافتراضي',
            body: 'بدأ الآن وقت التحضير الافتراضي لمحاضرة ($label).',
            category: 'academic',
          );
        }
      }
    } catch (_) {}
  }

  static Future<void> notifySupportMessage({
    required String title,
    required String body,
    String? targetExternalId,
    String targetGender = 'all',
  }) async {
    await sendPushNotification(
      title: title,
      body: body,
      targetGender: targetGender,
      targetExternalId: targetExternalId,
      category: 'support',
    );
  }

  static Future<void> notifyBatchChatMessage({
    required String senderName,
    required String message,
    String targetGender = 'all',
  }) async {
    await sendPushNotification(
      title: '💬 رسالة جديدة في الدردشة ($senderName)',
      body: message,
      targetGender: targetGender,
      category: 'chat',
    );
  }

  static Future<void> checkForNewUpdates({bool isBackground = false}) async {
    await syncUserTags();
    await evaluateOfflineLectureAlerts();
  }
}
