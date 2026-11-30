import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'notification_service.dart';

/// خدمة التحضير المحلية 100% (مفصولة كلياً عن الإنترنت وعن قاعدة بيانات Supabase)
class OfflineAttendanceService {
  OfflineAttendanceService._();
  static final OfflineAttendanceService instance = OfflineAttendanceService._();

  static const String _sessionsKey = 'offline_attendance_sessions_v2';
  static const String _lockedSessionsKey = 'locked_attendance_sessions';

  /// 1. فتح جلسة تحضير جديدة بواسطة المشرف/المندوب مع تحضير نفسه تلقائياً
  Future<Map<String, dynamic>> startSupervisorSession({
    required String sessionId,
    required String subjectName,
    required String lectureType, // نظري / عملي
    required String supervisorId,
    required String supervisorName,
    required String gender,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final allSessions = await getAllLocalSessions();

    final session = allSessions[sessionId] ??
        {
          'session_id': sessionId,
          'subject_name': subjectName,
          'lecture_type': lectureType,
          'gender': gender,
          'created_at': DateTime.now().toIso8601String(),
          'attendees': <String, dynamic>{},
        };

    final attendees =
        Map<String, dynamic>.from(session['attendees'] as Map? ?? {});

    // تحضير المشرف/المندوب نفسه تلقائياً بمجرد فتح الجلسة
    if (!attendees.containsKey(supervisorId)) {
      attendees[supervisorId] = {
        'student_id': supervisorId,
        'student_name': supervisorName,
        'method': 'مشرف الجلسة (تلقائي)',
        'recorded_by': supervisorName,
        'timestamp': DateTime.now().toIso8601String(),
      };
    }

    session['attendees'] = attendees;
    allSessions[sessionId] = session;
    await prefs.setString(_sessionsKey, jsonEncode(allSessions));

    return session;
  }

  /// 2. التحقق هل الطالب مقفل في هذه الجلسة (بعد وصول إشعار تم تحضيرك)
  Future<bool> isStudentLockedForSession(String sessionId) async {
    final prefs = await SharedPreferences.getInstance();
    final locked = prefs.getStringList(_lockedSessionsKey) ?? [];
    return locked.contains(sessionId);
  }

  /// 3. تسجيل حضور طالب في الجلسة (مع منع التكرار وقفل الجلسة عند التأكيد)
  Future<bool> recordStudentCheckIn({
    required String sessionId,
    required String subjectName,
    required String studentId,
    required String studentName,
    required String method, // رادار / QR / كود متغير
    required String supervisorName,
    bool isCurrentDeviceStudent = false,
  }) async {
    if (isCurrentDeviceStudent && await isStudentLockedForSession(sessionId)) {
      return false; // مغلق بالفعل لهذه الجلسة/المحاضرة
    }

    final prefs = await SharedPreferences.getInstance();
    final allSessions = await getAllLocalSessions();

    final session = allSessions[sessionId] ??
        {
          'session_id': sessionId,
          'subject_name': subjectName,
          'created_at': DateTime.now().toIso8601String(),
          'attendees': <String, dynamic>{},
        };

    final attendees =
        Map<String, dynamic>.from(session['attendees'] as Map? ?? {});

    // منع تحضير الطالب مرتين في نفس الجلسة
    if (attendees.containsKey(studentId)) {
      return false;
    }

    attendees[studentId] = {
      'student_id': studentId,
      'student_name': studentName,
      'method': method,
      'recorded_by': supervisorName,
      'timestamp': DateTime.now().toIso8601String(),
    };

    session['attendees'] = attendees;
    allSessions[sessionId] = session;
    await prefs.setString(_sessionsKey, jsonEncode(allSessions));

    if (isCurrentDeviceStudent) {
      await NotificationService.instance.triggerStudentCheckedInNotification(
        sessionId: sessionId,
        subjectName: subjectName,
        supervisorName: supervisorName,
      );
    }

    return true;
  }

  /// 4. توحيد الكشف للجلسة عند تحضير أكثر من مشرف (دمج محلي بدون تكرار)
  Future<int> mergeSupervisorSessionPayload(String exportedJsonPayload) async {
    final Map<String, dynamic> incoming = jsonDecode(exportedJsonPayload);
    final String sessionId = incoming['session_id']?.toString() ?? '';
    if (sessionId.isEmpty) return 0;

    final prefs = await SharedPreferences.getInstance();
    final allSessions = await getAllLocalSessions();

    final localSession = allSessions[sessionId] ??
        {
          'session_id': sessionId,
          'subject_name': incoming['subject_name'] ?? 'محاضرة',
          'created_at':
              incoming['created_at'] ?? DateTime.now().toIso8601String(),
          'attendees': <String, dynamic>{},
        };

    final localAttendees =
        Map<String, dynamic>.from(localSession['attendees'] as Map? ?? {});
    final incomingAttendees =
        Map<String, dynamic>.from(incoming['attendees'] as Map? ?? {});

    int addedCount = 0;
    incomingAttendees.forEach((studentId, record) {
      // الإبقاء على أول تحضير ومنع التكرار لنفس الطالب في نفس الجلسة
      if (!localAttendees.containsKey(studentId)) {
        localAttendees[studentId] = record;
        addedCount++;
      }
    });

    localSession['attendees'] = localAttendees;
    allSessions[sessionId] = localSession;
    await prefs.setString(_sessionsKey, jsonEncode(allSessions));
    return addedCount;
  }

  /// تصدير حزمة الجلسة للمشرفين الآخرين لتوحيد الكشف
  Future<String> exportSessionPackageForMerge(String sessionId) async {
    final all = await getAllLocalSessions();
    final session = all[sessionId];
    if (session == null) return '{}';
    return jsonEncode(session);
  }

  /// تنسيق الكشف الموحد للجلسة جاهز للصق في Excel أو المشاركة المباشرة مع الدكتور
  Future<String> formatUnifiedSheetForDoctor(String sessionId) async {
    final all = await getAllLocalSessions();
    final session = all[sessionId];
    if (session == null) return 'لا توجد بيانات لهذه الجلسة.';

    final attendees =
        Map<String, dynamic>.from(session['attendees'] as Map? ?? {});
    final buffer = StringBuffer();
    buffer.writeln('كشف الحضور الموحد — دفعة 39 صيدلة (صناع الدواء)');
    buffer.writeln('المادة: ${session['subject_name']}');
    buffer.writeln('التاريخ: ${session['created_at']}');
    buffer.writeln('إجمالي الحضور: ${attendees.length}');
    buffer.writeln('----------------------------------------');
    buffer.writeln('م	رقم القيد	الاسم الكامل	طريقة التحضير	المشرف');

    int index = 1;
    for (final entry in attendees.values) {
      final row = Map<String, dynamic>.from(entry as Map);
      buffer.writeln(
          '$index	${row['student_id']}	${row['student_name']}	${row['method']}	${row['recorded_by']}');
      index++;
    }
    return buffer.toString();
  }

  Future<Map<String, dynamic>> getAllLocalSessions() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_sessionsKey);
    if (raw == null || raw.isEmpty) return {};
    return Map<String, dynamic>.from(jsonDecode(raw));
  }
}
