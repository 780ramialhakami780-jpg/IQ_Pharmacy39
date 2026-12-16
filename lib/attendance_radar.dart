import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'admin_radar_screen.dart';
import 'app_prefs.dart';
import 'services/university_cloud_router.dart';

class AcademicAttendanceScope {
  final String collegeCode;
  final String departmentId;
  final String departmentName;
  final int levelNumber;
  final String gender;

  const AcademicAttendanceScope({
    required this.collegeCode,
    required this.departmentId,
    required this.departmentName,
    required this.levelNumber,
    required this.gender,
  });

  static Future<AcademicAttendanceScope> loadCurrent() async {
    final prefs = await SharedPreferences.getInstance();
    return AcademicAttendanceScope(
      collegeCode: prefs.getString('college_code') ?? 'PHAR',
      departmentId: prefs.getString('department_id') ?? 'PHAR_GEN',
      departmentName: prefs.getString('department_name') ?? 'صيدلة عامة',
      levelNumber: prefs.getInt('level_number') ?? 1,
      gender: prefs.getString('student_gender') ?? 'male',
    );
  }
}

/// شاشة تحضير الطالب المعزولة بالتخصص والمستوى والشطر
class UnifiedStudentAttendanceScreen extends StatefulWidget {
  final String studentId;
  final String studentName;

  const UnifiedStudentAttendanceScreen({
    super.key,
    required this.studentId,
    required this.studentName,
  });

  @override
  State<UnifiedStudentAttendanceScreen> createState() =>
      _UnifiedStudentAttendanceScreenState();
}

class _UnifiedStudentAttendanceScreenState
    extends State<UnifiedStudentAttendanceScreen> {
  AcademicAttendanceScope? _scope;
  List<Map<String, dynamic>> _activeSessions = [];
  bool _loading = true;
  bool _submitting = false;
  final TextEditingController _pinCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _initScopeAndSessions();
  }

  @override
  void dispose() {
    _pinCtrl.dispose();
    super.dispose();
  }

  Future<void> _initScopeAndSessions() async {
    final sc = await AcademicAttendanceScope.loadCurrent();
    if (!mounted) return;
    setState(() {
      _scope = sc;
      _loading = true;
    });
    await _fetchActiveSessions();
  }

  Future<void> _fetchActiveSessions() async {
    final sc = _scope;
    if (sc == null) return;
    try {
      final rows = await UniversityCloudRouter.activeClient
          .from('attendance_sessions')
          .select()
          .eq('is_active', true)
          .eq('college_code', sc.collegeCode)
          .eq('department_id', sc.departmentId)
          .eq('level_number', sc.levelNumber)
          .inFilter('target_gender', [sc.gender, 'all'])
          .order('created_at', ascending: false);

      if (!mounted) return;
      setState(() {
        _activeSessions = List<Map<String, dynamic>>.from(rows);
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  Future<void> _checkInToSession(Map<String, dynamic> session) async {
    final sc = _scope;
    if (sc == null || _submitting) return;
    setState(() => _submitting = true);

    try {
      final sessionId = session['id'].toString();
      final existing = await UniversityCloudRouter.activeClient
          .from('attendance_records')
          .select('id')
          .eq('session_id', sessionId)
          .eq('student_id', widget.studentId)
          .maybeSingle();

      if (existing != null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(AppPrefs.tr(
                  'تم تسجيل حضورك في هذه الجلسة مسبقاً',
                  'Attendance already recorded for this session')),
              backgroundColor: Colors.orange,
            ),
          );
        }
        return;
      }

      await UniversityCloudRouter.activeClient
          .from('attendance_records')
          .insert({
        'session_id': sessionId,
        'student_id': widget.studentId,
        'student_name': widget.studentName,
        'gender': sc.gender,
        'subject_id': session['subject_id'],
        'subject_name': session['subject_name'],
        'status': 'present',
        'college_code': sc.collegeCode,
        'department_id': sc.departmentId,
        'level_number': sc.levelNumber,
        'target_gender': sc.gender,
      });

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppPrefs.tr(
                'تم تسجيل حضورك بنجاح في ${session['subject_name']}',
                'Attendance checked in for ${session['subject_name']}')),
            backgroundColor: Colors.green,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppPrefs.tr(
                'تعذر تسجيل الحضور: $e', 'Check-in failed: $e')),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final primary = AppPrefs.primaryColor;
    final sc = _scope;
    final qrPayload = jsonEncode({
      'id': widget.studentId,
      'name': widget.studentName,
      'dep': sc?.departmentId ?? '',
      'lvl': sc?.levelNumber ?? 1,
      'gender': sc?.gender ?? 'male',
    });

    return Directionality(
      textDirection: AppPrefs.textDirection,
      child: Scaffold(
        appBar: AppBar(
          title: Text(AppPrefs.tr(
              'التحضير الذكي وبطاقة QR', 'Smart Attendance & QR Badge')),
          actions: [
            IconButton(
              icon: const Icon(Icons.refresh_rounded),
              onPressed: _fetchActiveSessions,
            ),
          ],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  if (sc != null)
                    Container(
                      padding: const EdgeInsets.all(14),
                      margin: const EdgeInsets.only(bottom: 14),
                      decoration: BoxDecoration(
                        color: primary.withOpacity(0.1),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: primary.withOpacity(0.3)),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.verified_user_rounded, color: primary),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              '${sc.departmentName} — ${AppPrefs.tr('المستوى', 'Level')} ${sc.levelNumber} (${sc.gender == 'female' ? AppPrefs.tr('طالبات', 'Female') : AppPrefs.tr('طلاب', 'Male')})',
                              style: const TextStyle(
                                  fontWeight: FontWeight.bold, fontSize: 13),
                            ),
                          ),
                        ],
                      ),
                    ),
                  Container(
                    padding: const EdgeInsets.all(16),
                    margin: const EdgeInsets.only(bottom: 16),
                    decoration: BoxDecoration(
                      color: Theme.of(context).cardColor,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: primary.withOpacity(0.25)),
                    ),
                    child: Column(
                      children: [
                        Text(
                          AppPrefs.tr('بطاقتك التعريفية للتحضير الأوفلاين (QR)',
                              'Your Offline Attendance QR Badge'),
                          style: const TextStyle(
                              fontWeight: FontWeight.w900, fontSize: 14),
                        ),
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: QrImageView(
                            data: qrPayload,
                            version: QrVersions.auto,
                            size: 165,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '${widget.studentName} (${widget.studentId})',
                          style: const TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 12.5),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    AppPrefs.tr('جلسات التحضير النشطة لقاعتك:',
                        'Active Attendance Sessions for Your Class:'),
                    style: const TextStyle(
                        fontWeight: FontWeight.w900, fontSize: 15),
                  ),
                  const SizedBox(height: 10),
                  if (_activeSessions.isEmpty)
                    Container(
                      padding: const EdgeInsets.all(24),
                      decoration: BoxDecoration(
                        color: Theme.of(context).cardColor,
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: Column(
                        children: [
                          Icon(Icons.radar_rounded,
                              size: 48, color: Colors.grey.shade400),
                          const SizedBox(height: 10),
                          Text(
                            AppPrefs.tr(
                                'لا توجد جلسة تحضير مفتوحة حالياً لتخصصك ومستواك',
                                'No active attendance session for your department & level'),
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: Colors.grey),
                          ),
                        ],
                      ),
                    )
                  else
                    ..._activeSessions.map((s) {
                      return Card(
                        margin: const EdgeInsets.only(bottom: 12),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16)),
                        child: ListTile(
                          leading: CircleAvatar(
                            backgroundColor: primary.withOpacity(0.15),
                            child: Icon(Icons.how_to_reg_rounded, color: primary),
                          ),
                          title: Text(
                            (s['subject_name'] ?? '').toString(),
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          subtitle: Text(
                            '${AppPrefs.tr('رمز الجلسة:', 'Code:')} ${s['pin_code'] ?? s['session_code'] ?? ''}',
                          ),
                          trailing: ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: primary,
                              foregroundColor: Colors.white,
                            ),
                            onPressed: _submitting
                                ? null
                                : () => _checkInToSession(s),
                            child: Text(AppPrefs.tr('تحضير', 'Check In')),
                          ),
                        ),
                      );
                    }),
                ],
              ),
      ),
    );
  }
}