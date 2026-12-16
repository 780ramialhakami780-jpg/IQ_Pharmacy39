import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'app_prefs.dart';
import 'services/offline_attendance_service.dart';
import 'services/university_cloud_router.dart';

class AdminRadarScreen extends StatefulWidget {
  final String adminName;
  final String targetSection; // 'male' | 'female'

  const AdminRadarScreen({
    super.key,
    required this.adminName,
    required this.targetSection,
  });

  @override
  State<AdminRadarScreen> createState() => _AdminRadarScreenState();
}

class _AdminRadarScreenState extends State<AdminRadarScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;

  bool _isSessionActive = false;
  bool _isFinalReviewMode = false;
  bool _isPaused = false;
  bool _overrideTimeWindow = false;
  bool _customCourseMode = false;

  String _selectedCourse = 'PHAR-101 - صيدلة فيزيائية (Physical Pharmacy)';
  final TextEditingController _customCourseCtrl = TextEditingController();
  final TextEditingController _lecNumCtrl = TextEditingController(text: '1');
  final TextEditingController _batchSearchCtrl = TextEditingController();

  String _lectureType = 'نظري'; // 'نظري' | 'عملي'
  String _selectedGroup = 'A'; // 'A' | 'B' | 'C' | 'D'
  final int _practicalDurationMinutes = 15;

  List<String> _courseOptions = [
    'PHAR-101 - صيدلة فيزيائية (Physical Pharmacy)',
  ];

  // بيانات النطاق الأكاديمي المعزول
  String _collegeCode = 'PHAR';
  String _departmentId = 'PHAR_GEN';
  String _departmentName = 'صيدلة عامة';
  int _levelNumber = 1;

  List<Map<String, dynamic>> _batchRoster = [];
  final Map<String, String> _attendanceStatus = {};
  final Map<String, Map<String, dynamic>> _attendeeDetails = {};

  String _activeSessionId = '';
  String _dynamicPin = '6713';
  int _pinSecondsLeft = 10;
  int _sessionSecondsLeft = 3600;
  Timer? _ticker;
  StreamSubscription? _bleScanSub;
  bool _bleRadarRunning = false;
  String _batchSearchQuery = '';

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    _loadOfflineCoursesAndRoster();
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _bleScanSub?.cancel();
    try {
      if (!kIsWeb) FlutterBluePlus.stopScan();
    } catch (_) {}
    _tabController.dispose();
    _customCourseCtrl.dispose();
    _lecNumCtrl.dispose();
    _batchSearchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadOfflineCoursesAndRoster() async {
    final prefs = await SharedPreferences.getInstance();
    _collegeCode = prefs.getString('college_code') ?? 'PHAR';
    _departmentId = prefs.getString('department_id') ?? 'PHAR_GEN';
    _departmentName = prefs.getString('department_name') ?? 'صيدلة عامة';
    _levelNumber = prefs.getInt('level_number') ?? 1;

    final scopeKey =
        '${_collegeCode}_${_departmentId}_${_levelNumber}_${widget.targetSection}';
    final legacyScopeKey =
        '${_departmentId}_${_levelNumber}_${widget.targetSection}';

    try {
      final rawSubs = prefs.getString('cache_subjects_$scopeKey') ??
          prefs.getString('cache_subjects_$legacyScopeKey') ??
          prefs.getString('cache_subjects_${widget.targetSection}') ??
          '[]';
      final list = (jsonDecode(rawSubs) as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
      if (list.isNotEmpty) {
        final names = list
            .map((s) => (s['name'] ?? s['title'] ?? '').toString().trim())
            .where((n) => n.isNotEmpty)
            .toList();
        if (names.isNotEmpty) {
          _courseOptions = names;
          _selectedCourse = names.first;
        }
      }
    } catch (_) {}

    final rosterCacheKey = 'offline_batch_roster_$scopeKey';
    try {
      final rawRoster = prefs.getString(rosterCacheKey) ??
          prefs.getString('offline_batch_roster_$legacyScopeKey');
      if (rawRoster != null && rawRoster.isNotEmpty) {
        final list = (jsonDecode(rawRoster) as List)
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
        _batchRoster = list;
      }
    } catch (_) {}

    try {
      var query = UniversityCloudRouter.activeClient
          .from('students')
          .select(
              'student_id, full_name, gender, practical_group, college_code, department_id, level_number')
          .eq('gender', widget.targetSection)
          .eq('level_number', _levelNumber);

      if (_collegeCode.isNotEmpty) {
        query = query.eq('college_code', _collegeCode);
      }
      if (_departmentId != 'default_pharm' && _departmentId.isNotEmpty) {
        query = query.eq('department_id', _departmentId);
      }

      final rows =
          await query.order('full_name').timeout(const Duration(seconds: 6));
      if (rows.isNotEmpty) {
        final fresh =
            rows.map((e) => Map<String, dynamic>.from(e as Map)).toList();
        _batchRoster = fresh;
        await prefs.setString(rosterCacheKey, jsonEncode(fresh));
      }
    } catch (_) {}

    for (final st in _batchRoster) {
      final sid = (st['student_id'] ?? '').toString();
      if (sid.isNotEmpty && !_attendanceStatus.containsKey(sid)) {
        _attendanceStatus[sid] = 'absent';
      }
    }

    if (mounted) setState(() {});
  }

  String get _effectiveCourseName {
    if (_customCourseMode && _customCourseCtrl.text.trim().isNotEmpty) {
      return _customCourseCtrl.text.trim();
    }
    return _selectedCourse;
  }

  String get _effectiveLectureNum {
    final n = _lecNumCtrl.text.trim();
    return n.isEmpty ? '1' : n;
  }

  String _generate4DigitPin() {
    final rnd = Random();
    return (1000 + rnd.nextInt(9000)).toString();
  }

  Future<void> _startUnifiedRadarSession() async {
    final prefs = await SharedPreferences.getInstance();
    final adminId = prefs.getString('student_id') ?? 'ADMIN';
    final courseCode = _effectiveCourseName.split(' ').first;
    final now = DateTime.now();
    final dateTag =
        '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}';
    final grpTag = _lectureType == 'عملي' ? '_$_selectedGroup' : '';
    final sessionId =
        'SONAA_${_collegeCode}_${_departmentId}_L${_levelNumber}_${courseCode}_LEC${_effectiveLectureNum}_${widget.targetSection}_$dateTag$grpTag';
    final initialPin = _generate4DigitPin();

    await OfflineAttendanceService.instance.startSupervisorSession(
      sessionId: sessionId,
      subjectName: '$_effectiveCourseName | محاضرة $_effectiveLectureNum',
      lectureType: _lectureType == 'عملي'
          ? 'عملي (مجموعة $_selectedGroup)'
          : 'نظري',
      supervisorId: adminId,
      supervisorName: widget.adminName,
      gender: widget.targetSection,
    );

    // مزامنة اختيارية آمنة مع السحابة لدعم رادار الطلاب (تعمل بصمت دون تعطيل الأوفلاين)
    try {
      await UniversityCloudRouter.activeClient
          .from('attendance_sessions')
          .insert({
        'session_code': sessionId,
        'pin_code': initialPin,
        'qr_token': sessionId,
        'subject_name': '$_effectiveCourseName | محاضرة $_effectiveLectureNum',
        'admin_id': adminId,
        'admin_name': widget.adminName,
        'lecture_type': _lectureType == 'عملي' ? 'practical' : 'theory',
        'practical_group': _lectureType == 'عملي' ? _selectedGroup : 'all',
        'college_code': _collegeCode,
        'department_id': _departmentId,
        'department_name': _departmentName,
        'level_number': _levelNumber,
        'target_gender': widget.targetSection,
        'is_active': true,
        'status': 'active',
      }).timeout(const Duration(seconds: 5));
    } catch (_) {}

    _markStudentStatus(
      studentId: adminId,
      studentName: widget.adminName,
      status: 'present',
      recordedBy: 'المشرف (بدء الجلسة)',
    );

    for (final st in _batchRoster) {
      final sid = (st['student_id'] ?? '').toString();
      if (sid.isNotEmpty && !_attendanceStatus.containsKey(sid)) {
        _attendanceStatus[sid] = 'absent';
      }
    }

    setState(() {
      _activeSessionId = sessionId;
      _isSessionActive = true;
      _isFinalReviewMode = false;
      _isPaused = false;
      _dynamicPin = initialPin;
      _pinSecondsLeft = 10;
      _sessionSecondsLeft =
          _lectureType == 'عملي' ? _practicalDurationMinutes * 60 : 3600;
    });

    _startTimersAndBle();
  }

  void _startTimersAndBle() {
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || !_isSessionActive || _isPaused) return;
      setState(() {
        if (_sessionSecondsLeft > 0) {
          _sessionSecondsLeft--;
        }
        if (_pinSecondsLeft > 1) {
          _pinSecondsLeft--;
        } else {
          _pinSecondsLeft = 10;
          _dynamicPin = _generate4DigitPin();
        }
      });
    });

    if (!kIsWeb) {
      _startBleRadarScanner();
    }
  }

  Future<void> _startBleRadarScanner() async {
    try {
      final state = await FlutterBluePlus.adapterState.first;
      if (state == BluetoothAdapterState.on) {
        if (mounted) setState(() => _bleRadarRunning = true);
        await FlutterBluePlus.startScan(timeout: const Duration(seconds: 30));
        _bleScanSub?.cancel();
        _bleScanSub = FlutterBluePlus.scanResults.listen((results) {
          for (final r in results) {
            final adv = r.advertisementData.advName;
            if (adv.startsWith('STU_')) {
              final parts = adv.split('_');
              if (parts.length >= 2) {
                final sid = parts[1];
                final sname =
                    parts.length >= 3 ? parts[2] : _lookupStudentName(sid);
                if (_attendanceStatus[sid] != 'present') {
                  _markStudentStatus(
                    studentId: sid,
                    studentName: sname,
                    status: 'present',
                    recordedBy: 'رادار البلوتوث (${widget.adminName})',
                  );
                }
              }
            }
          }
        });
      } else {
        if (mounted) setState(() => _bleRadarRunning = false);
      }
    } catch (_) {
      if (mounted) setState(() => _bleRadarRunning = false);
    }
  }

  String _lookupStudentName(String sid) {
    for (final st in _batchRoster) {
      if ((st['student_id'] ?? '').toString() == sid) {
        return (st['full_name'] ?? 'طالب').toString();
      }
    }
    return _attendeeDetails[sid]?['student_name']?.toString() ?? 'طالب ($sid)';
  }

  void _markStudentStatus({
    required String studentId,
    required String studentName,
    required String status,
    String? recordedBy,
  }) {
    setState(() {
      _attendanceStatus[studentId] = status;
      _attendeeDetails[studentId] = {
        'student_id': studentId,
        'student_name': studentName,
        'status': status,
        'recorded_by': recordedBy ?? widget.adminName,
        'timestamp': DateTime.now().toIso8601String(),
      };
    });

    if (status == 'present' && _activeSessionId.isNotEmpty) {
      OfflineAttendanceService.instance.registerStudentLocally(
        sessionId: _activeSessionId,
        studentId: studentId,
        studentName: studentName,
        recordedBy: recordedBy ?? widget.adminName,
      );
    }
  }

  int get _presentCount =>
      _attendanceStatus.values.where((v) => v == 'present').length;
  int get _excusedCount =>
      _attendanceStatus.values.where((v) => v == 'excused').length;
  int get _absentCount =>
      _attendanceStatus.values.where((v) => v == 'absent').length;

  Future<void> _openMergeSupervisorsModal() async {
    final currentPkg = _activeSessionId.isNotEmpty
        ? await OfflineAttendanceService.instance
            .exportSessionPackageForMerge(_activeSessionId)
        : jsonEncode({
            'session_id': _activeSessionId,
            'attendees': _attendeeDetails,
          });
    final pasteCtrl = TextEditingController();

    if (!mounted) return;
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
              20, 20, 20, MediaQuery.of(ctx).viewInsets.bottom + 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                '🔄 مزامنة وتوحيد الكشف الموحد (بدون تكرار)',
                style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16),
              ),
              const SizedBox(height: 8),
              const Text(
                'إذا قام أكثر من مشرف بتحضير الطلاب في نفس المحاضرة، انسخ حزمة كشفك وأرسلها للمشرف الآخر، أو الصق حزمة المشرف الآخر هنا لدمج الأسماء تلقائياً دون تكرار.',
                style: TextStyle(fontSize: 12.5, color: Colors.grey),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                icon: const Icon(Icons.copy_rounded),
                label: const Text('نسخ حزمة كشفي لمشاركتها مع المشرف الآخر'),
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: currentPkg));
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('✅ تم نسخ حزمة الكشف للمشاركة'),
                        backgroundColor: Colors.green,
                      ),
                    );
                  }
                },
              ),
              const SizedBox(height: 12),
              TextField(
                controller: pasteCtrl,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'الصق هنا حزمة الكشف المنسوخة من المشرف الآخر',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppPrefs.pharmaPrimary,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 13),
                ),
                icon: const Icon(Icons.merge_type_rounded),
                label: const Text('دمج وتوحيد الأسماء الآن',
                    style: TextStyle(fontWeight: FontWeight.bold)),
                onPressed: () async {
                  final raw = pasteCtrl.text.trim();
                  if (raw.isEmpty) return;
                  try {
                    final decoded = jsonDecode(raw) as Map<String, dynamic>;
                    final incoming = Map<String, dynamic>.from(
                        decoded['attendees'] as Map? ?? {});
                    int addedCount = 0;
                    incoming.forEach((sid, val) {
                      final m = Map<String, dynamic>.from(val as Map);
                      final stName =
                          (m['student_name'] ?? _lookupStudentName(sid))
                              .toString();
                      if (_attendanceStatus[sid] != 'present') {
                        _markStudentStatus(
                          studentId: sid,
                          studentName: stName,
                          status: 'present',
                          recordedBy:
                              (m['recorded_by'] ?? 'مشرف مشارك').toString(),
                        );
                        addedCount++;
                      }
                    });
                    if (_activeSessionId.isNotEmpty) {
                      await OfflineAttendanceService.instance
                          .mergeSupervisorSessionPayload(raw);
                    }
                    if (ctx.mounted) Navigator.pop(ctx);
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                              '✅ تم توحيد الكشف بنجاح (أُضيف $addedCount طالب جديد دون أي تكرار)'),
                          backgroundColor: Colors.green,
                        ),
                      );
                    }
                  } catch (_) {
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('❌ صيغة حزمة الكشف غير صحيحة'),
                          backgroundColor: Colors.redAccent,
                        ),
                      );
                    }
                  }
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _finishAndOpenThreeColumnReview() async {
    _ticker?.cancel();
    _bleScanSub?.cancel();
    try {
      if (!kIsWeb) FlutterBluePlus.stopScan();
    } catch (_) {}

    if (_activeSessionId.isNotEmpty) {
      try {
        await UniversityCloudRouter.activeClient
            .from('attendance_sessions')
            .update({
          'is_active': false,
          'status': 'closed',
          'ended_at': DateTime.now().toIso8601String(),
        }).eq('session_code', _activeSessionId);
      } catch (_) {}
    }

    setState(() {
      _isSessionActive = false;
      _isFinalReviewMode = true;
    });
  }

  Future<void> _exportExcelAndSaveToManagement() async {
    final buffer = StringBuffer();
    buffer.write('\uFEFF');
    buffer.writeln(
        'م,رقم القيد الجامعي,اسم الطالب الكامل,حالة الحضور,المقرر,المحاضرة,نوع الجلسة,التخصص,المستوى,المشرف');

    final List<Map<String, dynamic>> exportRows = [];
    final seenIds = <String>{};

    for (final st in _batchRoster) {
      final sid = (st['student_id'] ?? '').toString();
      if (sid.isEmpty || seenIds.contains(sid)) continue;
      seenIds.add(sid);
      final status = _attendanceStatus[sid] ?? 'absent';
      if (status == 'present' || status == 'excused') {
        exportRows.add({
          'student_id': sid,
          'student_name': (st['full_name'] ?? '').toString(),
          'status': status == 'present' ? 'حاضر' : 'غائب بعذر (مستأذن)',
        });
      }
    }

    _attendanceStatus.forEach((sid, status) {
      if (!seenIds.contains(sid) &&
          (status == 'present' || status == 'excused')) {
        seenIds.add(sid);
        exportRows.add({
          'student_id': sid,
          'student_name': _lookupStudentName(sid),
          'status': status == 'present' ? 'حاضر' : 'غائب بعذر (مستأذن)',
        });
      }
    });

    for (int i = 0; i < exportRows.length; i++) {
      final r = exportRows[i];
      buffer.writeln(
        '${i + 1},"${r['student_id']}","${r['student_name']}","${r['status']}","$_effectiveCourseName","محاضرة $_effectiveLectureNum","$_lectureType","$_departmentName","المستوى $_levelNumber","${widget.adminName}"',
      );
    }

    final csvContent = buffer.toString();
    final safeCourse = _effectiveCourseName
        .split(' ')
        .first
        .replaceAll(RegExp(r'[^\w\-]'), '');
    final fileName =
        'كشف_حضور_${safeCourse}_محاضرة_${_effectiveLectureNum}_${DateTime.now().millisecondsSinceEpoch}.csv';

    String filePath = fileName;
    if (!kIsWeb) {
      final dir = await getApplicationDocumentsDirectory();
      final file = File('${dir.path}/$fileName');
      await file.writeAsString(csvContent, encoding: utf8);
      filePath = file.path;
    }

    final prefs = await SharedPreferences.getInstance();
    List<Map<String, dynamic>> savedReports = [];
    try {
      final raw = prefs.getString('saved_attendance_excel_reports') ?? '[]';
      savedReports = (jsonDecode(raw) as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
    } catch (_) {}

    savedReports.insert(0, {
      'id': DateTime.now().millisecondsSinceEpoch.toString(),
      'title':
          '$_effectiveCourseName — محاضرة $_effectiveLectureNum ($_lectureType) • $_departmentName م$_levelNumber',
      'file_path': filePath,
      'file_name': fileName,
      'present_count': _presentCount,
      'excused_count': _excusedCount,
      'absent_count': _absentCount,
      'supervisor': widget.adminName,
      'created_at': DateTime.now().toIso8601String(),
    });
    await prefs.setString(
        'saved_attendance_excel_reports', jsonEncode(savedReports));

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
            '✅ تم حفظ كشف Excel في إدارة التحضير (${exportRows.length} طالب حاضر ومستأذن)'),
        backgroundColor: Colors.green,
      ),
    );

    if (!kIsWeb) {
      await Share.shareXFiles(
        [XFile(filePath)],
        text:
            'كشف الحضور المعتمد — $_effectiveCourseName (محاضرة $_effectiveLectureNum)',
      );
    }
  }

  String _formatTimer(int totalSeconds) {
    final m = (totalSeconds ~/ 60).toString().padLeft(2, '0');
    final s = (totalSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? AppPrefs.darkCardBg : Colors.white;
    const primary = AppPrefs.pharmaPrimary;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor:
            isDark ? AppPrefs.darkScaffoldBg : AppPrefs.pharmaScaffoldBg,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          title: const Text(
            'رادار التحضير الموحد (نظري / عملي)',
            style: TextStyle(fontWeight: FontWeight.w900, fontSize: 18),
          ),
          bottom: _isSessionActive
              ? TabBar(
                  controller: _tabController,
                  indicatorColor: primary,
                  labelColor: primary,
                  labelStyle: const TextStyle(
                      fontWeight: FontWeight.bold, fontSize: 13),
                  tabs: [
                    Tab(
                      icon: const Icon(Icons.radar_rounded, size: 20),
                      text: 'الرادار ($_presentCount)',
                    ),
                    const Tab(
                      icon: Icon(Icons.qr_code_scanner_rounded, size: 20),
                      text: 'مسح QR',
                    ),
                    Tab(
                      icon: const Icon(Icons.fact_check_rounded, size: 20),
                      text: 'كشف الدفعة (${_batchRoster.length})',
                    ),
                  ],
                )
              : null,
        ),
        body: _isFinalReviewMode
            ? _buildThreeColumnFinalReviewScreen(cardBg, primary)
            : (_isSessionActive
                ? TabBarView(
                    controller: _tabController,
                    children: [
                      _buildActiveRadarTab(cardBg, primary),
                      _buildQrScannerTab(primary),
                      _buildBatchRosterTab(cardBg, primary),
                    ],
                  )
                : _buildSessionSetupView(cardBg, primary)),
      ),
    );
  }

  Widget _buildSessionSetupView(Color cardBg, Color primary) {
    final sectionBadge = widget.targetSection == 'female'
        ? '$_departmentName م$_levelNumber • شطر الطالبات'
        : '$_departmentName م$_levelNumber • شطر الطلاب';
    final summaryText = _lectureType == 'عملي'
        ? 'الكشف الموحد: ${_effectiveCourseName.split(' ').first} | محاضرة $_effectiveLectureNum | عملي (مجموعة $_selectedGroup)'
        : 'الكشف الموحد: ${_effectiveCourseName.split(' ').first} | محاضرة $_effectiveLectureNum | نظري';

    if (!_courseOptions.contains(_selectedCourse) &&
        _courseOptions.isNotEmpty) {
      _selectedCourse = _courseOptions.first;
    }

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(22),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.04),
                blurRadius: 10,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'إعداد جلسة التحضير الموحدة',
                    style:
                        TextStyle(fontWeight: FontWeight.w900, fontSize: 16.5),
                  ),
                  Flexible(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: primary.withOpacity(0.14),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Text(
                        sectionBadge,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            color: primary,
                            fontWeight: FontWeight.bold,
                            fontSize: 11.5),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              if (!_customCourseMode)
                DropdownButtonFormField<String>(
                  value: _selectedCourse,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: 'كود واسم المقرر أو أخرى',
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14)),
                  ),
                  items: _courseOptions
                      .map((c) => DropdownMenuItem(
                            value: c,
                            child: Text(c,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold)),
                          ))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setState(() => _selectedCourse = v);
                  },
                )
              else
                TextField(
                  controller: _customCourseCtrl,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    labelText: 'اكتب كود واسم المقرر المخصص',
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14)),
                  ),
                ),

              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  icon: Icon(
                      _customCourseMode
                          ? Icons.list_rounded
                          : Icons.edit_rounded,
                      size: 18,
                      color: primary),
                  label: Text(
                    _customCourseMode
                        ? 'العودة لقائمة المقررات'
                        : 'إدخال كود مقرر مخصص',
                    style:
                        TextStyle(color: primary, fontWeight: FontWeight.bold),
                  ),
                  onPressed: () =>
                      setState(() => _customCourseMode = !_customCourseMode),
                ),
              ),
              const SizedBox(height: 6),

              TextField(
                controller: _lecNumCtrl,
                keyboardType: TextInputType.number,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText: 'رقم المحاضرة (مثال: 1، 2، 3...)',
                  prefixIcon: const Icon(Icons.format_list_numbered_rounded),
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14)),
                ),
              ),
              const SizedBox(height: 16),

              const Text(
                'نوع المحاضرة:',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: _lectureTypeChip(
                      label: 'محاضرة نظري (الدفعة)',
                      selected: _lectureType == 'نظري',
                      primary: primary,
                      onTap: () => setState(() => _lectureType = 'نظري'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _lectureTypeChip(
                      label: 'معمل عملي ($_practicalDurationMinutes دقيقة)',
                      selected: _lectureType == 'عملي',
                      primary: primary,
                      onTap: () => setState(() => _lectureType = 'عملي'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              if (_lectureType == 'نظري')
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Colors.amber.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: Colors.amber.shade600),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Row(
                        children: [
                          Icon(Icons.timer_outlined,
                              size: 18, color: Colors.orange),
                          SizedBox(width: 6),
                          Text(
                            'نافذة التحضير التلقائية للمقرر (تعمل أوفلاين)',
                            style: TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 12.5),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'تبدأ بعد مرور نصف ساعة من بداية المحاضرة وتنتهي قبل نهايتها بنصف ساعة.',
                        style: TextStyle(fontSize: 11.5, color: Colors.grey),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            'تجاوز الوقت (فتح استثنائي للمحاضرة الآن)',
                            style: TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 12.5),
                          ),
                          Switch(
                            value: _overrideTimeWindow,
                            activeColor: primary,
                            onChanged: (v) =>
                                setState(() => _overrideTimeWindow = v),
                          ),
                        ],
                      ),
                    ],
                  ),
                )
              else
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'تحديد مجموعة العملي (بدء اختياري لمدة $_practicalDurationMinutes دقيقة):',
                      style: const TextStyle(
                          fontWeight: FontWeight.bold, fontSize: 13),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: ['A', 'B', 'C', 'D'].map((g) {
                        final sel = _selectedGroup == g;
                        return Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 3),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(12),
                              onTap: () => setState(() => _selectedGroup = g),
                              child: Container(
                                height: 42,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: sel ? primary : Colors.transparent,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: sel
                                        ? primary
                                        : Colors.grey.withOpacity(0.4),
                                  ),
                                ),
                                child: Text(
                                  sel ? '✓ مجموعة $g' : 'مجموعة $g',
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 12,
                                    color: sel ? Colors.white : null,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ],
                ),

              const SizedBox(height: 16),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: primary.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  summaryText,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      color: primary,
                      fontWeight: FontWeight.bold,
                      fontSize: 12.5),
                ),
              ),
              const SizedBox(height: 16),

              SizedBox(
                height: 52,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: primary,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(26)),
                  ),
                  icon: const Icon(Icons.radar_rounded),
                  label: Text(
                    _lectureType == 'عملي'
                        ? 'بدء تحضير المعمل الآن ($_practicalDurationMinutes دقيقة)'
                        : 'تشغيل رادار التحضير الموحد الآن',
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 15.5),
                  ),
                  onPressed: _startUnifiedRadarSession,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _lectureTypeChip({
    required String label,
    required bool selected,
    required Color primary,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Container(
        height: 46,
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(
          color: selected ? primary : Colors.transparent,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? primary : Colors.grey.withOpacity(0.35),
          ),
        ),
        child: Text(
          selected ? '✓  $label' : label,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontWeight: FontWeight.bold,
            fontSize: 12.5,
            color: selected ? Colors.white : null,
          ),
        ),
      ),
    );
  }

  Widget _buildActiveRadarTab(Color cardBg, Color primary) {
    final presentEntries = _attendeeDetails.values
        .where((e) => _attendanceStatus[e['student_id']] == 'present')
        .toList();

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topRight,
              end: Alignment.bottomLeft,
              colors: [Color(0xFF0A2E2A), Color(0xFF0F4C45)],
            ),
            borderRadius: BorderRadius.circular(24),
          ),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Icon(
                        _bleRadarRunning
                            ? Icons.bluetooth_connected_rounded
                            : Icons.radar_rounded,
                        color: Colors.tealAccent,
                        size: 20,
                      ),
                      const SizedBox(width: 6),
                      const Text(
                        'الرادار والكود نشطان (أوفلاين)',
                        style: TextStyle(
                            color: Colors.tealAccent,
                            fontWeight: FontWeight.bold,
                            fontSize: 13),
                      ),
                    ],
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 5),
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.16),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      'المتبقي: ${_formatTimer(_sessionSecondsLeft)}',
                      style: const TextStyle(
                          color: Colors.amberAccent,
                          fontWeight: FontWeight.bold,
                          fontSize: 12),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                '${_effectiveCourseName.split(' ').first} | محاضرة $_effectiveLectureNum | $_lectureType',
                style: const TextStyle(color: Colors.white70, fontSize: 13),
              ),
              const Divider(color: Colors.white24, height: 22),
              const Text(
                'الكود المتغير كل 10 ثوانٍ (للطلاب):',
                style: TextStyle(color: Colors.white70, fontSize: 12),
              ),
              const SizedBox(height: 6),
              Text(
                _dynamicPin.split('').join(' '),
                style: const TextStyle(
                  color: Colors.tealAccent,
                  fontSize: 38,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 6,
                ),
              ),
              const SizedBox(height: 8),
              LinearProgressIndicator(
                value: _pinSecondsLeft / 10.0,
                backgroundColor: Colors.white12,
                color: Colors.tealAccent,
                minHeight: 4,
              ),
              const SizedBox(height: 6),
              Text(
                'يتجدد الكود خلال $_pinSecondsLeft ثانية',
                style: const TextStyle(color: Colors.white60, fontSize: 11.5),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.amber.shade600,
                        foregroundColor: Colors.black,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(22)),
                      ),
                      icon: Icon(_isPaused
                          ? Icons.play_arrow_rounded
                          : Icons.pause_rounded),
                      label: Text(
                        _isPaused ? 'استئناف' : 'إيقاف مؤقت',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      onPressed: () => setState(() => _isPaused = !_isPaused),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.redAccent,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(22)),
                      ),
                      icon: const Icon(Icons.stop_circle_outlined),
                      label: const Text(
                        'إنهاء واعتماد',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      onPressed: _finishAndOpenThreeColumnReview,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),

        const SizedBox(height: 14),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'الحاضرون الموحدون ($_presentCount)',
              style:
                  const TextStyle(fontWeight: FontWeight.w900, fontSize: 15.5),
            ),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.green.shade600,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20)),
              ),
              icon: const Icon(Icons.sync_rounded, size: 18),
              label: const Text('مزامنة الكشف الموحد',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5)),
              onPressed: _openMergeSupervisorsModal,
            ),
          ],
        ),
        const SizedBox(height: 10),

        ...presentEntries.map((p) {
          return Card(
            color: cardBg,
            margin: const EdgeInsets.only(bottom: 8),
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            child: ListTile(
              leading: const CircleAvatar(
                backgroundColor: Colors.green,
                child: Icon(Icons.check, color: Colors.white, size: 18),
              ),
              title: Text(
                (p['student_name'] ?? '').toString(),
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              subtitle: Text(
                'رقم القيد: ${p['student_id']} • ${p['recorded_by'] ?? ''}',
                style: const TextStyle(fontSize: 11.5),
              ),
            ),
          );
        }),
      ],
    );
  }

  Widget _buildQrScannerTab(Color primary) {
    return Column(
      children: [
        const Padding(
          padding: EdgeInsets.all(14),
          child: Text(
            'وجّه الكاميرا نحو بطاقة QR في هاتف الطالب لتسجيل حضوره فوراً بدون إنترنت',
            textAlign: TextAlign.center,
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
          ),
        ),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(24),
            child: MobileScanner(
              onDetect: (capture) {
                for (final barcode in capture.barcodes) {
                  final raw = barcode.rawValue ?? '';
                  if (raw.isEmpty) continue;
                  try {
                    final map = jsonDecode(raw) as Map<String, dynamic>;
                    final sid = (map['id'] ?? '').toString();
                    final sname =
                        (map['name'] ?? _lookupStudentName(sid)).toString();
                    if (sid.isNotEmpty && _attendanceStatus[sid] != 'present') {
                      _markStudentStatus(
                        studentId: sid,
                        studentName: sname,
                        status: 'present',
                        recordedBy: 'ماسح QR (${widget.adminName})',
                      );
                      HapticFeedback.mediumImpact();
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text('✅ تم تحضير: $sname ($sid)'),
                          backgroundColor: Colors.green,
                          duration: const Duration(seconds: 2),
                        ),
                      );
                    }
                  } catch (_) {}
                }
              },
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildBatchRosterTab(Color cardBg, Color primary) {
    final filtered = _batchRoster.where((st) {
      if (_batchSearchQuery.isEmpty) return true;
      final q = _batchSearchQuery.toLowerCase();
      final name = (st['full_name'] ?? '').toString().toLowerCase();
      final id = (st['student_id'] ?? '').toString().toLowerCase();
      return name.contains(q) || id.contains(q);
    }).toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: TextField(
            controller: _batchSearchCtrl,
            onChanged: (v) => setState(() => _batchSearchQuery = v.trim()),
            decoration: InputDecoration(
              hintText: 'بحث باسم الطالب أو رقم القيد...',
              prefixIcon: const Icon(Icons.search_rounded),
              filled: true,
              fillColor: cardBg,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(18),
                borderSide: BorderSide.none,
              ),
            ),
          ),
        ),
        Expanded(
          child: filtered.isEmpty
              ? const Center(
                  child: Text(
                    'لا توجد أسماء طلاب محملة في الكاش المحلي بعد.\nقم بمزامنة البيانات مرة واحدة عند توفر الإنترنت لحفظ كشف الدفعة أوفلاين.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.grey),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  itemCount: filtered.length,
                  itemBuilder: (_, idx) {
                    final st = filtered[idx];
                    final sid = (st['student_id'] ?? '').toString();
                    final sname = (st['full_name'] ?? '').toString();
                    final status = _attendanceStatus[sid] ?? 'absent';

                    return Card(
                      color: cardBg,
                      margin: const EdgeInsets.only(bottom: 8),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16)),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 10),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    sname,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 13.5),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'رقم القيد: $sid',
                                    style: const TextStyle(
                                        fontSize: 11.5, color: Colors.grey),
                                  ),
                                ],
                              ),
                            ),
                            _statusIconBtn(
                              icon: Icons.check_box_rounded,
                              color: Colors.green,
                              active: status == 'present',
                              onTap: () => _markStudentStatus(
                                studentId: sid,
                                studentName: sname,
                                status: 'present',
                              ),
                            ),
                            const SizedBox(width: 6),
                            _statusIconBtn(
                              icon: Icons.cancel_rounded,
                              color: Colors.redAccent,
                              active: status == 'absent',
                              onTap: () => _markStudentStatus(
                                studentId: sid,
                                studentName: sname,
                                status: 'absent',
                              ),
                            ),
                            const SizedBox(width: 6),
                            _statusIconBtn(
                              icon: Icons.circle,
                              color: Colors.amber.shade600,
                              active: status == 'excused',
                              onTap: () => _markStudentStatus(
                                studentId: sid,
                                studentName: sname,
                                status: 'excused',
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _statusIconBtn({
    required IconData icon,
    required Color color,
    required bool active,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          color: active ? color.withOpacity(0.18) : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: active ? color : Colors.grey.withOpacity(0.3),
            width: active ? 1.8 : 1,
          ),
        ),
        child: Icon(icon, color: color, size: 19),
      ),
    );
  }

  Widget _buildThreeColumnFinalReviewScreen(Color cardBg, Color primary) {
    final allStudents = <Map<String, String>>[];
    final seen = <String>{};

    for (final st in _batchRoster) {
      final sid = (st['student_id'] ?? '').toString();
      if (sid.isEmpty || seen.contains(sid)) continue;
      seen.add(sid);
      allStudents.add({
        'id': sid,
        'name': (st['full_name'] ?? '').toString(),
      });
    }
    _attendanceStatus.forEach((sid, _) {
      if (!seen.contains(sid)) {
        seen.add(sid);
        allStudents.add({
          'id': sid,
          'name': _lookupStudentName(sid),
        });
      }
    });

    final presentList = allStudents
        .where((s) => (_attendanceStatus[s['id']] ?? 'absent') == 'present')
        .toList();
    final absentList = allStudents
        .where((s) => (_attendanceStatus[s['id']] ?? 'absent') == 'absent')
        .toList();
    final excusedList = allStudents
        .where((s) => (_attendanceStatus[s['id']] ?? 'absent') == 'excused')
        .toList();

    return Column(
      children: [
        Container(
          margin: const EdgeInsets.fromLTRB(12, 6, 12, 10),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: primary.withOpacity(0.25)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'اعتماد كشف: $_effectiveCourseName',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontWeight: FontWeight.w900, fontSize: 13.5),
                    ),
                    Text(
                      'محاضرة $_effectiveLectureNum ($_lectureType) • المشرف: ${widget.adminName}',
                      style: const TextStyle(fontSize: 11.5, color: Colors.grey),
                    ),
                  ],
                ),
              ),
              TextButton.icon(
                icon: const Icon(Icons.edit_calendar_rounded, size: 18),
                label: const Text('جلسة جديدة'),
                onPressed: () => setState(() => _isFinalReviewMode = false),
              ),
            ],
          ),
        ),

        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: _threeColPane(
                    title: 'الحاضرون (${presentList.length})',
                    headerColor: Colors.green.shade700,
                    bgColor: Colors.green.withOpacity(0.06),
                    items: presentList,
                    emptyText: 'لا يوجد',
                    itemBuilder: (st) => _reviewStudentTile(
                      name: st['name']!,
                      id: st['id']!,
                      accent: Colors.green,
                      actions: [
                        _miniActionTag(
                          label: 'بعذر',
                          color: Colors.amber.shade800,
                          onTap: () => _markStudentStatus(
                            studentId: st['id']!,
                            studentName: st['name']!,
                            status: 'excused',
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 6),

                Expanded(
                  child: _threeColPane(
                    title: 'المتغيبون (${absentList.length})',
                    headerColor: Colors.red.shade700,
                    bgColor: Colors.red.withOpacity(0.06),
                    items: absentList,
                    emptyText: 'لا غياب',
                    itemBuilder: (st) => _reviewStudentTile(
                      name: st['name']!,
                      id: st['id']!,
                      accent: Colors.redAccent,
                      actions: [
                        _miniActionTag(
                          label: 'تحضير',
                          color: Colors.green,
                          onTap: () => _markStudentStatus(
                            studentId: st['id']!,
                            studentName: st['name']!,
                            status: 'present',
                          ),
                        ),
                        const SizedBox(width: 4),
                        _miniActionTag(
                          label: 'بعذر',
                          color: Colors.amber.shade800,
                          onTap: () => _markStudentStatus(
                            studentId: st['id']!,
                            studentName: st['name']!,
                            status: 'excused',
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 6),

                Expanded(
                  child: _threeColPane(
                    title: 'بعذر (${excusedList.length})',
                    headerColor: Colors.amber.shade800,
                    bgColor: Colors.amber.withOpacity(0.08),
                    items: excusedList,
                    emptyText: 'لا يوجد',
                    itemBuilder: (st) => _reviewStudentTile(
                      name: st['name']!,
                      id: st['id']!,
                      accent: Colors.amber.shade800,
                      actions: [
                        _miniActionTag(
                          label: 'حاضر',
                          color: Colors.green,
                          onTap: () => _markStudentStatus(
                            studentId: st['id']!,
                            studentName: st['name']!,
                            status: 'present',
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),

        Container(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
          child: SizedBox(
            width: double.infinity,
            height: 52,
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: primary,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18)),
              ),
              icon: const Icon(Icons.table_view_rounded),
              label: const Text(
                'تصدير كشف Excel (الحاضرون والمستأذنون) وحفظه',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5),
              ),
              onPressed: _exportExcelAndSaveToManagement,
            ),
          ),
        ),
      ],
    );
  }

  Widget _threeColPane({
    required String title,
    required Color headerColor,
    required Color bgColor,
    required List<Map<String, String>> items,
    required String emptyText,
    required Widget Function(Map<String, String>) itemBuilder,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: headerColor.withOpacity(0.3)),
      ),
      child: Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
            decoration: BoxDecoration(
              color: headerColor,
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(15)),
            ),
            child: Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 11.5),
            ),
          ),
          Expanded(
            child: items.isEmpty
                ? Center(
                    child: Text(emptyText,
                        style:
                            const TextStyle(fontSize: 11, color: Colors.grey)),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.all(5),
                    itemCount: items.length,
                    itemBuilder: (_, i) => itemBuilder(items[i]),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _reviewStudentTile({
    required String name,
    required String id,
    required Color accent,
    required List<Widget> actions,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: accent.withOpacity(0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 10.5,
                color: Colors.black87),
          ),
          Text(
            id,
            style: const TextStyle(fontSize: 9.5, color: Colors.grey),
          ),
          if (actions.isNotEmpty) ...[
            const SizedBox(height: 4),
            Row(children: actions),
          ],
        ],
      ),
    );
  }

  Widget _miniActionTag({
    required String label,
    required Color color,
    required VoidCallback onTap,
  }) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 3),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: color.withOpacity(0.14),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: color.withOpacity(0.5)),
          ),
          child: Text(
            label,
            style: TextStyle(
                color: color, fontWeight: FontWeight.bold, fontSize: 9.5),
          ),
        ),
      ),
    );
  }
}

/// ربط توافقي يضمن فتح التصميم الكامل لرادار التحضير الموحد عند استدعائه من أي شاشة
class UnifiedAdminAttendanceScreen extends StatelessWidget {
  final String adminName;
  final String targetSection;

  const UnifiedAdminAttendanceScreen({
    super.key,
    this.adminName = 'المشرف',
    this.targetSection = 'male',
  });

  @override
  Widget build(BuildContext context) {
    return AdminRadarScreen(
      adminName: adminName,
      targetSection: targetSection,
    );
  }
}
