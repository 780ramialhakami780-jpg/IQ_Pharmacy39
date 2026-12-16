import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'admin_radar_screen.dart';
import 'app_prefs.dart';
import 'services/offline_attendance_service.dart';
import 'services/university_cloud_router.dart';

export 'admin_radar_screen.dart';

/// شاشة تحضير الطالب المعزولة بالتخصص والمستوى والشطر (تعمل أونلاين وأوفلاين)
class UnifiedStudentAttendanceScreen extends StatefulWidget {
  final String studentId;
  final String studentName;
  final String studentGender;
  final String practicalGroup;

  const UnifiedStudentAttendanceScreen({
    super.key,
    required this.studentId,
    required this.studentName,
    this.studentGender = 'male',
    this.practicalGroup = 'A',
  });

  @override
  State<UnifiedStudentAttendanceScreen> createState() =>
      _UnifiedStudentAttendanceScreenState();
}

class _UnifiedStudentAttendanceScreenState
    extends State<UnifiedStudentAttendanceScreen> {
  final TextEditingController _pinCtrl = TextEditingController();
  bool _submitting = false;
  bool _loadingSessions = false;
  String _collegeCode = 'PHAR';
  String _departmentId = 'PHAR_GEN';
  String _departmentName = 'صيدلة عامة';
  int _levelNumber = 1;
  List<Map<String, dynamic>> _activeSessions = [];
  Map<String, dynamic>? _selectedSession;

  @override
  void initState() {
    super.initState();
    _initScopeAndLoadSessions();
  }

  @override
  void dispose() {
    _pinCtrl.dispose();
    super.dispose();
  }

  Future<void> _initScopeAndLoadSessions() async {
    final prefs = await SharedPreferences.getInstance();
    _collegeCode = prefs.getString('college_code') ?? 'PHAR';
    _departmentId = prefs.getString('department_id') ?? 'PHAR_GEN';
    _departmentName = prefs.getString('department_name') ?? 'صيدلة عامة';
    _levelNumber = prefs.getInt('level_number') ?? 1;
    if (mounted) setState(() {});
    await _fetchActiveScopedSessions();
  }

  Future<void> _fetchActiveScopedSessions() async {
    if (mounted) setState(() => _loadingSessions = true);
    try {
      final rows = await UniversityCloudRouter.activeClient
          .from('attendance_sessions')
          .select()
          .eq('is_active', true)
          .eq('college_code', _collegeCode)
          .eq('department_id', _departmentId)
          .eq('level_number', _levelNumber)
          .inFilter('target_gender', [widget.studentGender, 'all'])
          .order('created_at', ascending: false)
          .timeout(const Duration(seconds: 6));

      final list = rows
          .map((e) => Map<String, dynamic>.from(e as Map))
          .where((s) {
            final grp = (s['practical_group'] ?? 'all').toString();
            return grp == 'all' || grp == widget.practicalGroup;
          })
          .toList();

      if (mounted) {
        setState(() {
          _activeSessions = list;
          if (list.isNotEmpty && _selectedSession == null) {
            _selectedSession = list.first;
          }
          _loadingSessions = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loadingSessions = false);
    }
  }

  Future<void> _submitPinAttendance() async {
    final pin = _pinCtrl.text.trim();
    if (pin.length < 4) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('يرجى إدخال رمز التحضير الرباعي الظاهر لدى المشرف'),
          backgroundColor: Colors.redAccent,
        ),
      );
      return;
    }

    setState(() => _submitting = true);
    final session = _selectedSession;
    final sessionCode = session != null
        ? (session['session_code'] ?? session['id']).toString()
        : 'OFFLINE_${_collegeCode}_${_departmentId}_L${_levelNumber}_${DateTime.now().year}${DateTime.now().month}${DateTime.now().day}';

    await OfflineAttendanceService.instance.registerStudentLocally(
      sessionId: sessionCode,
      studentId: widget.studentId,
      studentName: widget.studentName,
      recordedBy: 'كود الطالب ($pin)',
    );

    if (session != null && session['id'] != null) {
      try {
        await UniversityCloudRouter.activeClient
            .from('attendance_records')
            .insert({
          'session_id': session['id'],
          'student_id': widget.studentId,
          'student_name': widget.studentName,
          'gender': widget.studentGender,
          'practical_group': widget.practicalGroup,
          'subject_name': (session['subject_name'] ?? '').toString(),
          'status': 'present',
          'college_code': _collegeCode,
          'department_id': _departmentId,
          'level_number': _levelNumber,
          'target_gender': widget.studentGender,
          'recorded_by': 'كود الطالب ($pin)',
        }).timeout(const Duration(seconds: 6));
      } catch (_) {}
    }

    if (mounted) {
      setState(() {
        _submitting = false;
        _pinCtrl.clear();
      });
      HapticFeedback.mediumImpact();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('✅ تم تسجيل حضورك بنجاح في سجل الدفعة المعزول'),
          backgroundColor: Colors.green,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? AppPrefs.darkCardBg : Colors.white;
    const primary = AppPrefs.pharmaPrimary;
    final qrPayload = jsonEncode({
      'id': widget.studentId,
      'name': widget.studentName,
      'gender': widget.studentGender,
      'group': widget.practicalGroup,
      'college': _collegeCode,
      'dep': _departmentId,
      'lvl': _levelNumber,
    });

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor:
            isDark ? AppPrefs.darkScaffoldBg : AppPrefs.pharmaScaffoldBg,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          title: const Text(
            'رادار التحضير الذكي للطالب',
            style: TextStyle(fontWeight: FontWeight.w900, fontSize: 18),
          ),
          actions: [
            IconButton(
              tooltip: 'تحديث الجلسات النشطة',
              icon: const Icon(Icons.refresh_rounded),
              onPressed: _fetchActiveScopedSessions,
            ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: cardBg,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: primary.withOpacity(0.25)),
              ),
              child: Column(
                children: [
                  Text(
                    widget.studentName,
                    style: const TextStyle(
                        fontWeight: FontWeight.w900, fontSize: 16.5),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'رقم القيد: ${widget.studentId} • $_departmentName (المستوى $_levelNumber) • مجموعة ${widget.practicalGroup}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: cardBg,
                borderRadius: BorderRadius.circular(22),
              ),
              child: Column(
                children: [
                  const Text(
                    'بطاقة QR للتحضير السريع لدى المشرف',
                    style:
                        TextStyle(fontWeight: FontWeight.bold, fontSize: 14.5),
                  ),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: QrImageView(
                      data: qrPayload,
                      version: QrVersions.auto,
                      size: 185,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: cardBg,
                borderRadius: BorderRadius.circular(22),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'التحضير بالكود المتغير (4 أرقام)',
                        style: TextStyle(
                            fontWeight: FontWeight.w900, fontSize: 15),
                      ),
                      if (_loadingSessions)
                        const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                    ],
                  ),
                  if (_activeSessions.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    DropdownButtonFormField<Map<String, dynamic>>(
                      value: _selectedSession,
                      isExpanded: true,
                      decoration: InputDecoration(
                        labelText: 'الجلسة المفتوحة لقاعتك الآن',
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14)),
                      ),
                      items: _activeSessions
                          .map((s) => DropdownMenuItem(
                                value: s,
                                child: Text(
                                  (s['subject_name'] ?? 'جلسة تحضير')
                                      .toString(),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ))
                          .toList(),
                      onChanged: (v) => setState(() => _selectedSession = v),
                    ),
                  ],
                  const SizedBox(height: 12),
                  TextField(
                    controller: _pinCtrl,
                    keyboardType: TextInputType.number,
                    maxLength: 6,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 6),
                    decoration: InputDecoration(
                      hintText: '• • • •',
                      counterText: '',
                      border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14)),
                    ),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    height: 50,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: primary,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(25)),
                      ),
                      icon: _submitting
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                  color: Colors.white, strokeWidth: 2),
                            )
                          : const Icon(Icons.check_circle_rounded),
                      label: const Text(
                        'تأكيد الحضور الآن',
                        style: TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 15.5),
                      ),
                      onPressed: _submitting ? null : _submitPinAttendance,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}