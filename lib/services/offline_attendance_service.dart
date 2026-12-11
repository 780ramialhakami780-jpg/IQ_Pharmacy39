import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

class OfflineAttendanceService {
  OfflineAttendanceService._();
  static final OfflineAttendanceService instance = OfflineAttendanceService._();

  static const String _storageKey = 'sonaa_offline_attendance_sessions_v1';

  Future> getAllLocalSessions() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_storageKey);
    if (raw == null || raw.isEmpty) return {};
    try {
      return Map<String, dynamic>.from(jsonDecode(raw) as Map);
    } catch (_) {
      return {};
    }
  }

  Future<void> _saveAllLocalSessions(Map<String, dynamic> sessions) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_storageKey, jsonEncode(sessions));
  }

  Future<void> startSupervisorSession({
    required String sessionId,
    required String subjectName,
    required String lectureType,
    required String supervisorId,
    required String supervisorName,
    required String gender,
  }) async {
    final sessions = await getAllLocalSessions();
    final existing = sessions[sessionId] != null
        ? Map<String, dynamic>.from(sessions[sessionId] as Map)
        : <String, dynamic>{};

    final attendees = existing['attendees'] != null
        ? Map<String, dynamic>.from(existing['attendees'] as Map)
        : <String, dynamic>{};

    if (supervisorId.isNotEmpty && !attendees.containsKey(supervisorId)) {
      attendees[supervisorId] = {
        'student_id': supervisorId,
        'student_name': supervisorName,
        'recorded_by': '$supervisorName (تحضير تلقائي للمشرف)',
        'timestamp': DateTime.now().toIso8601String(),
      };
    }

    sessions[sessionId] = {
      'session_id': sessionId,
      'subject_name': subjectName,
      'lecture_type': lectureType,
      'supervisor_id': supervisorId,
      'supervisor_name': supervisorName,
      'gender': gender,
      'created_at': existing['created_at'] ?? DateTime.now().toIso8601String(),
      'attendees': attendees,
    };

    await _saveAllLocalSessions(sessions);
  }

  Future<void> registerStudentLocally({
    required String sessionId,
    required String studentId,
    required String studentName,
    required String recordedBy,
  }) async {
    final sessions = await getAllLocalSessions();
    final session = sessions[sessionId] != null
        ? Map<String, dynamic>.from(sessions[sessionId] as Map)
        : <String, dynamic>{
            'session_id': sessionId,
            'subject_name': 'جلسة تحضير القاعة',
            'lecture_type': 'نظري',
            'supervisor_name': recordedBy,
            'created_at': DateTime.now().toIso8601String(),
            'attendees': <String, dynamic>{},
          };

    final attendees = Map<String, dynamic>.from(
        (session['attendees'] as Map?) ?? <String, dynamic>{});

    if (!attendees.containsKey(studentId)) {
      attendees[studentId] = {
        'student_id': studentId,
        'student_name': studentName,
        'recorded_by': recordedBy,
        'timestamp': DateTime.now().toIso8601String(),
      };
    }

    session['attendees'] = attendees;
    sessions[sessionId] = session;
    await _saveAllLocalSessions(sessions);
  }

  Future<String> exportSessionPackageForMerge(String sessionId) async {
    final sessions = await getAllLocalSessions();
    final session = sessions[sessionId];
    if (session == null) return '{}';
    return jsonEncode({
      'type': 'SONAA_ATTENDANCE_MERGE_V1',
      'session': session,
    });
  }

  Future<int> mergeSupervisorSessionPayload(String rawPayload) async {
    final decoded = jsonDecode(rawPayload) as Map<String, dynamic>;
    final incomingSession = decoded['session'] is Map
        ? Map<String, dynamic>.from(decoded['session'] as Map)
        : Map<String, dynamic>.from(decoded);

    final sessionId = (incomingSession['session_id'] ?? '').toString();
    if (sessionId.isEmpty) {
      throw const FormatException('Missing session_id');
    }

    final sessions = await getAllLocalSessions();
    final localSession = sessions[sessionId] != null
        ? Map<String, dynamic>.from(sessions[sessionId] as Map)
        : Map<String, dynamic>.from(incomingSession);

    final localAttendees = Map<String, dynamic>.from(
        (localSession['attendees'] as Map?) ?? <String, dynamic>{});
    final incomingAttendees = Map<String, dynamic>.from(
        (incomingSession['attendees'] as Map?) ?? <String, dynamic>{});

    int addedCount = 0;
    incomingAttendees.forEach((studentId, data) {
      if (!localAttendees.containsKey(studentId)) {
        localAttendees[studentId] = Map<String, dynamic>.from(data as Map);
        addedCount++;
      }
    });

    localSession['attendees'] = localAttendees;
    sessions[sessionId] = localSession;
    await _saveAllLocalSessions(sessions);
    return addedCount;
  }

  Future<String> formatUnifiedSheetForDoctor(String sessionId) async {
    final sessions = await getAllLocalSessions();
    final session = sessions[sessionId] as Map<String, dynamic>?;
    if (session == null) return '';

    final subject = (session['subject_name'] ?? 'محاضرة').toString();
    final lecType = (session['lecture_type'] ?? 'نظري').toString();
    final date = (session['created_at'] ?? '').toString().split('T').first;
    final attendees = Map<String, dynamic>.from(
        (session['attendees'] as Map?) ?? <String, dynamic>{});

    final buf = StringBuffer();
    buf.writeln('كشف الحضور الموحد - دفعة 39 صيدلة (صناع الدواء)');
    buf.writeln('المادة: $subject\tالنوع: $lecType\tالتاريخ: $date');
    buf.writeln('م\tرقم القيد\tاسم الطالب\tالمشرف المُحضِّر\tوقت التحضير');

    int index = 1;
    for (final entry in attendees.values) {
      final att = Map<String, dynamic>.from(entry as Map);
      final sid = (att['student_id'] ?? '').toString();
      final name = (att['student_name'] ?? '').toString();
      final by = (att['recorded_by'] ?? '').toString();
      final ts = (att['timestamp'] ?? '').toString();
      buf.writeln('$index\t$sid\t$name\t$by\t$ts');
      index++;
    }
    return buf.toString();
  }
}
