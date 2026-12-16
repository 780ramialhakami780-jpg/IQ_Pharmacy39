import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_prefs.dart';
import 'services/notification_service.dart';
import 'services/university_cloud_router.dart';

/// ============================================================================
/// مساعد عزل النطاق الأكاديمي للتحضير (الكلية + التخصص + المستوى + الشطر)
/// يضمن عدم تداخل جلسات القاعات المتجاورة سواء بالرادار أو QR أو الكود المتغير
/// ============================================================================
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

  static Future<AcademicAttendanceScope> loadFromPrefs({
    String? fallbackGender,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    return AcademicAttendanceScope(
      collegeCode:
          (prefs.getString('college_code') ?? 'PHAR').trim().toUpperCase(),
      departmentId:
          (prefs.getString('department_id') ?? 'PHAR_GEN').trim().toUpperCase(),
      departmentName:
          (prefs.getString('department_name') ?? 'صيدلة عامة').trim(),
      levelNumber: prefs.getInt('level_number') ?? 1,
      gender: (fallbackGender ?? prefs.getString('student_gender') ?? 'male')
          .trim()
          .toLowerCase(),
    );
  }

  /// رمز البث المعزول للقاعة: SONAA_<DEPT>_L<LEVEL>_<GENDER>_<CODE>
  String buildRadarTag(String sessionCode) {
    final cleanDept = departmentId.replaceAll(RegExp(r'[^A-Za-z0-9]'), '');
    final gChar = gender == 'female' ? 'F' : (gender == 'male' ? 'M' : 'A');
    return 'SONAA_${cleanDept}_L${levelNumber}_${gChar}_$sessionCode';
  }

  /// التحقق مما إذا كان اسم بث الرادار أو صف الجلسة يطابق نطاق الطالب
  bool matchesSessionRow(Map<String, dynamic> row) {
    final rowCollege =
        (row['college_code'] ?? collegeCode).toString().trim().toUpperCase();
    final rowDept =
        (row['department_id'] ?? departmentId).toString().trim().toUpperCase();
    final rowLevel =
        int.tryParse((row['level_number'] ?? levelNumber).toString()) ??
            levelNumber;
    final rowGender =
        (row['target_gender'] ?? 'all').toString().trim().toLowerCase();

    if (rowCollege.isNotEmpty && rowCollege != collegeCode) return false;
    if (rowDept.isNotEmpty && rowDept != 'ALL' && rowDept != departmentId) {
      return false;
    }
    if (rowLevel > 0 && rowLevel != levelNumber) return false;
    if (rowGender != 'all' && rowGender.isNotEmpty && rowGender != gender) {
      return false;
    }
    return true;
  }

  bool matchesRadarAdvertisedName(String advName) {
    final upper = advName.trim().toUpperCase();
    if (!upper.startsWith('SONAA_')) return false;
    final parts = upper.split('_');
    if (parts.length >= 5 && parts[2].startsWith('L')) {
      final cleanDept = departmentId.replaceAll(RegExp(r'[^A-Za-z0-9]'), '');
      final advDept = parts[1];
      final advLevel = int.tryParse(parts[2].substring(1)) ?? -1;
      final advG = parts[3];
      final myG = gender == 'female' ? 'F' : 'M';
      if (advDept != cleanDept) return false;
      if (advLevel != levelNumber) return false;
      if (advG != 'A' && advG != myG) return false;
      return true;
    }
    return true;
  }
}

/// ============================================================================
/// 1. شاشة الطالب الموحدة للتحضير الذكي (رادار معزول + ماسح QR + الكود الرباعي)
/// ============================================================================
class UnifiedStudentAttendanceScreen extends StatefulWidget {
  final String studentId;
  final String studentName;
  final String studentGender;

  const UnifiedStudentAttendanceScreen({
    super.key,
    required this.studentId,
    required this.studentName,
    required this.studentGender,
  });

  @override
  State<UnifiedStudentAttendanceScreen> createState() =>
      _UnifiedStudentAttendanceScreenState();
}

class _UnifiedStudentAttendanceScreenState
    extends State<UnifiedStudentAttendanceScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  AcademicAttendanceScope? _scope;

  bool _isScanningRadar = false;
  bool _submitting = false;
  String? _detectedRadarBanner;
  Map<String, dynamic>? _activeSession;
  List<Map<String, dynamic>> _recentHistory = [];

  final TextEditingController _pinCtrl = TextEditingController();
  MobileScannerController? _qrController;
  StreamSubscription<List<ScanResult>>? _scanSub;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    _initScopeAndLoad();
  }

  @override
  void dispose() {
    _stopRadarScan();
    _qrController?.dispose();
    _pinCtrl.dispose();
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _initScopeAndLoad() async {
    final sc = await AcademicAttendanceScope.loadFromPrefs(
      fallbackGender: widget.studentGender,
    );
    if (!mounted) return;
    setState(() => _scope = sc);
    await Future.wait([
      _fetchMatchingActiveSession(),
      _fetchStudentAttendanceHistory(),
    ]);
    if (!kIsWeb) {
      _startIsolatedRadarScan();
    }
  }

  Future<void> _fetchMatchingActiveSession() async {
    final sc = _scope;
    if (sc == null) return;
    try {
      final rows = await UniversityCloudRouter.activeClient
          .from('attendance_sessions')
          .select()
          .eq('is_active', true)
          .order('created_at', ascending: false)
          .limit(15);

      Map<String, dynamic>? matched;
      for (final raw in rows) {
        final map = Map<String, dynamic>.from(raw as Map);
        if (sc.matchesSessionRow(map)) {
          matched = map;
          break;
        }
      }
      if (mounted) {
        setState(() => _activeSession = matched);
      }
    } catch (_) {}
  }

  Future<void> _fetchStudentAttendanceHistory() async {
    try {
      final rows = await UniversityCloudRouter.activeClient
          .from('attendance_records')
          .select()
          .eq('student_id', widget.studentId)
          .order('created_at', ascending: false)
          .limit(20);
      if (mounted) {
        setState(() {
          _recentHistory = rows
              .map((e) => Map<String, dynamic>.from(e as Map))
              .toList();
        });
      }
    } catch (_) {}
  }

  Future<void> _startIsolatedRadarScan() async {
    if (kIsWeb || _isScanningRadar) return;
    final sc = _scope;
    if (sc == null) return;

    try {
      await [
        Permission.bluetoothScan,
        Permission.bluetoothConnect,
        Permission.locationWhenInUse,
      ].request();

      if (mounted) setState(() => _isScanningRadar = true);

      _scanSub?.cancel();
      _scanSub = FlutterBluePlus.scanResults.listen((results) {
        for (final r in results) {
          final advName = r.advertisementData.advName.isNotEmpty
              ? r.advertisementData.advName
              : r.device.platformName;
          if (advName.isEmpty) continue;

          if (!sc.matchesRadarAdvertisedName(advName)) continue;

          final codePart = advName.split('_').last.trim();
          if (codePart.length >= 4 && mounted) {
            setState(() {
              _detectedRadarBanner = advName;
              if (_pinCtrl.text.isEmpty) {
                _pinCtrl.text = codePart;
              }
            });
          }
        }
      });

      await FlutterBluePlus.startScan(timeout: const Duration(seconds: 25));
    } catch (_) {
    } finally {
      if (mounted) setState(() => _isScanningRadar = false);
    }
  }

  Future<void> _stopRadarScan() async {
    try {
      await _scanSub?.cancel();
      _scanSub = null;
      if (!kIsWeb) {
        await FlutterBluePlus.stopScan();
      }
    } catch (_) {}
    if (mounted) setState(() => _isScanningRadar = false);
  }

  Future<void> _submitCheckIn({
    required String enteredCode,
    required String method,
  }) async {
    final code = enteredCode.trim().toUpperCase();
    if (code.isEmpty) {
      _showSnack(
        AppPrefs.tr('يرجى إدخال رمز التحضير أولاً', 'Please enter session code'),
        isError: true,
      );
      return;
    }

    final sc = _scope ??
        await AcademicAttendanceScope.loadFromPrefs(
          fallbackGender: widget.studentGender,
        );

    setState(() => _submitting = true);
    try {
      final rows = await UniversityCloudRouter.activeClient
          .from('attendance_sessions')
          .select()
          .eq('session_code', code)
          .eq('is_active', true)
          .limit(10);

      Map<String, dynamic>? matchedSession;
      for (final raw in rows) {
        final m = Map<String, dynamic>.from(raw as Map);
        if (sc.matchesSessionRow(m)) {
          matchedSession = m;
          break;
        }
      }

      if (matchedSession == null) {
        _showSnack(
          AppPrefs.tr(
            '❌ الرمز غير صحيح أو لا يخص تخصصك ومستواك الدراسي الحالي.',
            '❌ Invalid code or session belongs to another department/level.',
          ),
          isError: true,
        );
        return;
      }

      final sessionId = matchedSession['id'].toString();
      final subjectName =
          (matchedSession['subject_name'] ?? 'مقرر دراسي').toString();
      final supervisorName =
          (matchedSession['supervisor_name'] ?? 'المشرف الأكاديمي').toString();

      final existing = await UniversityCloudRouter.activeClient
          .from('attendance_records')
          .select('id')
          .eq('session_id', sessionId)
          .eq('student_id', widget.studentId)
          .maybeSingle();

      if (existing != null) {
        _showSnack(
          AppPrefs.tr(
            '✅ تم تسجيل حضورك مسبقاً في هذه الجلسة ($subjectName)',
            '✅ Already checked in for ($subjectName)',
          ),
        );
        return;
      }

      await UniversityCloudRouter.activeClient.from('attendance_records').insert({
        'session_id': sessionId,
        'student_id': widget.studentId,
        'student_name': widget.studentName,
        'gender': sc.gender,
        'college_code': sc.collegeCode,
        'department_id': sc.departmentId,
        'level_number': sc.levelNumber,
        'subject_name': subjectName,
        'check_in_method': method,
      });

      if (AppPrefs.vibrationEnabled) {
        await HapticFeedback.mediumImpact();
      }

      await NotificationService.instance.triggerStudentCheckedInNotification(
        sessionId: sessionId,
        subjectName: subjectName,
        supervisorName: supervisorName,
      );

      _pinCtrl.clear();
      await _fetchStudentAttendanceHistory();
      _showSnack(
        AppPrefs.tr(
          '✅ تم تأكيد حضورك بنجاح في ($subjectName)',
          '✅ Attendance confirmed for ($subjectName)',
        ),
      );
    } catch (e) {
      _showSnack(
        AppPrefs.tr('⚠️ تعذر تسجيل الحضور: $e', '⚠️ Check-in failed: $e'),
        isError: true,
      );
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  void _handleQrRawValue(String raw) {
    if (_submitting) return;
    try {
      final decoded = jsonDecode(raw.trim());
      if (decoded is Map<String, dynamic>) {
        final code = (decoded['code'] ?? '').toString();
        if (code.isNotEmpty) {
          _submitCheckIn(enteredCode: code, method: 'qr_isolated');
          return;
        }
      }
    } catch (_) {}
    _submitCheckIn(enteredCode: raw, method: 'qr_isolated');
  }

  void _showSnack(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: isError ? Colors.redAccent : AppPrefs.primaryColor,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final primary = AppPrefs.primaryColor;
    final sc = _scope;

    return Directionality(
      textDirection: AppPrefs.textDirection,
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            AppPrefs.tr('التحضير الذكي المعزول', 'Isolated Smart Attendance'),
          ),
          actions: [
            IconButton(
              tooltip: AppPrefs.tr('تحديث الجلسات', 'Refresh Sessions'),
              icon: const Icon(Icons.refresh_rounded),
              onPressed: _fetchMatchingActiveSession,
            ),
          ],
          bottom: TabBar(
            controller: _tabController,
            indicatorColor: primary,
            labelColor: primary,
            tabs: [
              Tab(
                icon: const Icon(Icons.radar_rounded, size: 20),
                text: AppPrefs.tr('الرادار', 'Radar'),
              ),
              Tab(
                icon: const Icon(Icons.qr_code_scanner_rounded, size: 20),
                text: AppPrefs.tr('ماسح QR', 'QR Scan'),
              ),
              Tab(
                icon: const Icon(Icons.pin_rounded, size: 20),
                text: AppPrefs.tr('الكود الرقمي', 'PIN Code'),
              ),
            ],
          ),
        ),
        body: Column(
          children: [
            if (sc != null)
              Container(
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                color: primary.withOpacity(0.1),
                child: Row(
                  children: [
                    Icon(Icons.verified_user_rounded, color: primary, size: 18),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '${sc.departmentName} • ${AppPrefs.tr('المستوى', 'Level')} ${sc.levelNumber} • ${sc.gender == 'female' ? AppPrefs.tr('طالبات', 'Female') : AppPrefs.tr('طلاب', 'Male')}',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.bold,
                          color: primary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            if (_activeSession != null)
              Container(
                margin: const EdgeInsets.fromLTRB(14, 12, 14, 0),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.green.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: Colors.green.shade400),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.podcasts_rounded, color: Colors.green),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            AppPrefs.tr(
                              'جلسة نشطة لتخصصك ومستواك الآن:',
                              'Active session for your scope:',
                            ),
                            style: const TextStyle(
                                fontSize: 11.5, color: Colors.green),
                          ),
                          Text(
                            (_activeSession!['subject_name'] ?? '').toString(),
                            style: const TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 14),
                          ),
                        ],
                      ),
                    ),
                    ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.green,
                        foregroundColor: Colors.white,
                      ),
                      onPressed: _submitting
                          ? null
                          : () => _submitCheckIn(
                                enteredCode:
                                    (_activeSession!['session_code'] ?? '')
                                        .toString(),
                                method: 'direct_scope_session',
                              ),
                      child: Text(AppPrefs.tr('تحضير', 'Check In')),
                    ),
                  ],
                ),
              ),
            Expanded(
              child: TabBarView(
                controller: _tabController,
                children: [
                  ListView(
                    padding: const EdgeInsets.all(18),
                    children: [
                      const SizedBox(height: 12),
                      Center(
                        child: Container(
                          width: 120,
                          height: 120,
                          decoration: BoxDecoration(
                            color: primary.withOpacity(0.12),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            Icons.bluetooth_searching_rounded,
                            size: 56,
                            color: primary,
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        kIsWeb
                            ? AppPrefs.tr(
                                'يعمل المسح التلقائي للرادار على تطبيق الأندرويد المثبّت، ويمكنك التحضير فوراً من تبويب «الكود الرقمي» أو الجلسة النشطة أعلاه.',
                                'Bluetooth radar runs on the installed Android APK; use PIN tab or active session banner above on Web/iOS.',
                              )
                            : AppPrefs.tr(
                                'الرادار مفلتر تلقائياً ليلتقط قاعة تخصصك ومستواك فقط ويتجاهل القاعات المجاورة.',
                                'Radar is filtered to detect only your department & level classroom.',
                              ),
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 13.5, height: 1.5),
                      ),
                      if (_detectedRadarBanner != null) ...[
                        const SizedBox(height: 16),
                        Card(
                          color: primary.withOpacity(0.08),
                          child: ListTile(
                            leading:
                                Icon(Icons.check_circle_rounded, color: primary),
                            title: Text(AppPrefs.tr(
                                'تم التقاط إشارة قاعتك!',
                                'Classroom signal found!')),
                            subtitle: Text(_detectedRadarBanner!),
                            trailing: ElevatedButton(
                              onPressed: _submitting
                                  ? null
                                  : () => _submitCheckIn(
                                        enteredCode: _pinCtrl.text,
                                        method: 'bluetooth_radar',
                                      ),
                              child: Text(AppPrefs.tr('تأكيد', 'Confirm')),
                            ),
                          ),
                        ),
                      ],
                      if (!kIsWeb) ...[
                        const SizedBox(height: 18),
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: primary,
                            foregroundColor: Colors.white,
                            minimumSize: const Size(double.infinity, 48),
                          ),
                          onPressed: _isScanningRadar
                              ? _stopRadarScan
                              : _startIsolatedRadarScan,
                          icon: Icon(_isScanningRadar
                              ? Icons.stop_rounded
                              : Icons.radar_rounded),
                          label: Text(_isScanningRadar
                              ? AppPrefs.tr('إيقاف المسح', 'Stop Scan')
                              : AppPrefs.tr('بدء مسح رادار القاعة',
                                  'Start Classroom Scan')),
                        ),
                      ],
                      const SizedBox(height: 24),
                      Text(
                        AppPrefs.tr('سجل حضورك الأخير', 'Recent Check-ins'),
                        style: const TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 15),
                      ),
                      const SizedBox(height: 8),
                      if (_recentHistory.isEmpty)
                        Text(
                          AppPrefs.tr('لا توجد سجلات حضور مسجلة بعد.',
                              'No records yet.'),
                          style: const TextStyle(color: Colors.grey),
                        )
                      else
                        ..._recentHistory.map(
                          (item) => Card(
                            child: ListTile(
                              leading: Icon(Icons.verified_rounded,
                                  color: Colors.green.shade600),
                              title: Text(
                                  (item['subject_name'] ?? 'مقرر').toString()),
                              subtitle: Text((item['created_at'] ?? '')
                                  .toString()
                                  .split('T')
                                  .first),
                            ),
                          ),
                        ),
                    ],
                  ),
                  kIsWeb
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text(
                              AppPrefs.tr(
                                'استخدم الكود الرقمي المتغير في التبويب المجاور للتحضير السريع من متصفح الويب أو الآيفون.',
                                'Use the PIN Code tab next door for fast check-in on Web/iOS.',
                              ),
                              textAlign: TextAlign.center,
                            ),
                          ),
                        )
                      : Column(
                          children: [
                            Expanded(
                              child: MobileScanner(
                                controller: _qrController ??=
                                    MobileScannerController(),
                                onDetect: (capture) {
                                  for (final barcode in capture.barcodes) {
                                    final val = barcode.rawValue;
                                    if (val != null && val.isNotEmpty) {
                                      _handleQrRawValue(val);
                                      break;
                                    }
                                  }
                                },
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.all(14),
                              child: Text(
                                AppPrefs.tr(
                                  'وجّه الكاميرا نحو رمز QR المعروض لدى مشرف تخصصك',
                                  'Point camera at your supervisor QR code',
                                ),
                              ),
                            ),
                          ],
                        ),
                  Padding(
                    padding: const EdgeInsets.all(22),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.password_rounded, size: 54, color: primary),
                        const SizedBox(height: 12),
                        Text(
                          AppPrefs.tr(
                            'أدخل كود التحضير الظاهر عند مشرف دفعتك',
                            'Enter the attendance code shown by your supervisor',
                          ),
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 15),
                        ),
                        const SizedBox(height: 18),
                        TextField(
                          controller: _pinCtrl,
                          textAlign: TextAlign.center,
                          textCapitalization: TextCapitalization.characters,
                          style: const TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 6,
                          ),
                          decoration: InputDecoration(
                            hintText: 'A7K9',
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                        ),
                        const SizedBox(height: 18),
                        SizedBox(
                          width: double.infinity,
                          height: 50,
                          child: ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: primary,
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            onPressed: _submitting
                                ? null
                                : () => _submitCheckIn(
                                      enteredCode: _pinCtrl.text,
                                      method: 'pin_isolated',
                                    ),
                            child: _submitting
                                ? const CircularProgressIndicator(
                                    color: Colors.white)
                                : Text(
                                    AppPrefs.tr('تأكيد الحضور الآن',
                                        'Confirm Attendance'),
                                    style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 16),
                                  ),
                          ),
                        ),
                      ],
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

/// ============================================================================
/// 2. شاشة المشرف لفتح جلسة تحضير معزولة بالتخصص والمستوى والشطر
/// ============================================================================
class AdminRadarScreen extends StatefulWidget {
  final String adminName;
  final String targetSection;

  const AdminRadarScreen({
    super.key,
    required this.adminName,
    required this.targetSection,
  });

  @override
  State<AdminRadarScreen> createState() => _AdminRadarScreenState();
}

class _AdminRadarScreenState extends State<AdminRadarScreen> {
  AcademicAttendanceScope? _scope;
  List<Map<String, dynamic>> _subjects = [];
  String? _selectedSubject;
  String? _activeSessionId;
  String _sessionCode = '';
  bool _isBroadcasting = false;
  List<Map<String, dynamic>> _attendees = [];
  Timer? _pollTimer;

  @override
  void initState() {
    super.initState();
    _initAdminScope();
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  Future<void> _initAdminScope() async {
    final sc = await AcademicAttendanceScope.loadFromPrefs(
      fallbackGender: widget.targetSection,
    );
    if (!mounted) return;
    setState(() => _scope = sc);
    await _loadScopedSubjects();
  }

  Future<void> _loadScopedSubjects() async {
    final sc = _scope;
    if (sc == null) return;
    try {
      final rows = await UniversityCloudRouter.activeClient
          .from('subjects')
          .select()
          .order('id', ascending: true);

      final filtered = <Map<String, dynamic>>[];
      for (final raw in rows) {
        final m = Map<String, dynamic>.from(raw as Map);
        if (sc.matchesSessionRow(m)) {
          filtered.add(m);
        }
      }

      if (mounted) {
        setState(() {
          _subjects = filtered;
          if (_subjects.isNotEmpty) {
            _selectedSubject =
                (_subjects.first['name'] ?? _subjects.first['title'] ?? '')
                    .toString();
          }
        });
      }
    } catch (_) {}
  }

  String _generateCode() {
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final rnd = Random();
    return List.generate(5, (_) => chars[rnd.nextInt(chars.length)]).join();
  }

  Future<void> _startIsolatedSession() async {
    final sc = _scope;
    if (sc == null) return;
    final subj = (_selectedSubject ?? '').trim();
    if (subj.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppPrefs.tr(
              'يرجى اختيار المقرر الدراسي أولاً', 'Please select a subject')),
          backgroundColor: Colors.redAccent,
        ),
      );
      return;
    }

    final code = _generateCode();
    try {
      final inserted = await UniversityCloudRouter.activeClient
          .from('attendance_sessions')
          .insert({
            'subject_name': subj,
            'supervisor_name': widget.adminName,
            'session_code': code,
            'is_active': true,
            'college_code': sc.collegeCode,
            'department_id': sc.departmentId,
            'level_number': sc.levelNumber,
            'target_gender': sc.gender,
          })
          .select()
          .single();

      final sid = inserted['id'].toString();
      setState(() {
        _activeSessionId = sid;
        _sessionCode = code;
        _isBroadcasting = true;
        _attendees = [];
      });

      await NotificationService.instance.triggerRadarStartedNotification(
        sessionId: sid,
        subjectName: subj,
        targetGender: sc.gender,
      );

      _pollTimer?.cancel();
      _pollTimer = Timer.periodic(
        const Duration(seconds: 4),
        (_) => _refreshAttendees(),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('⚠️ تعذر فتح الجلسة: $e'),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
    }
  }

  Future<void> _refreshAttendees() async {
    final sid = _activeSessionId;
    if (sid == null) return;
    try {
      final rows = await UniversityCloudRouter.activeClient
          .from('attendance_records')
          .select()
          .eq('session_id', sid)
          .order('created_at', ascending: false);
      if (mounted) {
        setState(() {
          _attendees =
              rows.map((e) => Map<String, dynamic>.from(e as Map)).toList();
        });
      }
    } catch (_) {}
  }

  Future<void> _closeSession() async {
    final sid = _activeSessionId;
    _pollTimer?.cancel();
    if (sid != null) {
      try {
        await UniversityCloudRouter.activeClient
            .from('attendance_sessions')
            .update({'is_active': false}).eq('id', sid);
      } catch (_) {}
    }
    if (mounted) {
      setState(() {
        _isBroadcasting = false;
        _activeSessionId = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final primary = AppPrefs.primaryColor;
    final sc = _scope;
    final radarTag = (sc != null && _sessionCode.isNotEmpty)
        ? sc.buildRadarTag(_sessionCode)
        : '';

    return Directionality(
      textDirection: AppPrefs.textDirection,
      child: Scaffold(
        appBar: AppBar(
          title: Text(AppPrefs.tr(
              'إدارة التحضير المعزول', 'Isolated Session Control')),
        ),
        body: ListView(
          padding: const EdgeInsets.all(18),
          children: [
            if (sc != null)
              Card(
                color: primary.withOpacity(0.08),
                child: ListTile(
                  leading: Icon(Icons.security_rounded, color: primary),
                  title: Text('${sc.departmentName} — المستوى ${sc.levelNumber}'),
                  subtitle: Text(
                    AppPrefs.tr(
                      'الشطر: ${sc.gender == 'female' ? 'طالبات' : 'طلاب'} (معزول عن بقية التخصصات والمستويات)',
                      'Section: ${sc.gender} (isolated from other departments/levels)',
                    ),
                  ),
                ),
              ),
            const SizedBox(height: 12),
            if (!_isBroadcasting) ...[
              DropdownButtonFormField<String>(
                value: _selectedSubject,
                decoration: InputDecoration(
                  labelText:
                      AppPrefs.tr('اختر المقرر الدراسي', 'Select Subject'),
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14)),
                ),
                items: _subjects.map((s) {
                  final name = (s['name'] ?? s['title'] ?? '').toString();
                  return DropdownMenuItem(value: name, child: Text(name));
                }).toList(),
                onChanged: (v) => setState(() => _selectedSubject = v),
              ),
              const SizedBox(height: 16),
              SizedBox(
                height: 52,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: primary,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14)),
                  ),
                  onPressed: _startIsolatedSession,
                  icon: const Icon(Icons.podcasts_rounded),
                  label: Text(
                    AppPrefs.tr(
                        'بدء جلسة تحضير للقاعة', 'Start Classroom Session'),
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 16),
                  ),
                ),
              ),
            ] else ...[
              Card(
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18)),
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    children: [
                      Text(
                        _selectedSubject ?? '',
                        style: const TextStyle(
                            fontSize: 18, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 12),
                      QrImageView(
                        data: jsonEncode({
                          'code': _sessionCode,
                          'tag': radarTag,
                          'dept': sc?.departmentId ?? '',
                          'level': sc?.levelNumber ?? 1,
                        }),
                        size: 180,
                        backgroundColor: Colors.white,
                      ),
                      const SizedBox(height: 12),
                      SelectableText(
                        _sessionCode,
                        style: TextStyle(
                          fontSize: 30,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 6,
                          color: primary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'معرّف القاعة: $radarTag',
                        style:
                            const TextStyle(fontSize: 11.5, color: Colors.grey),
                      ),
                      const SizedBox(height: 14),
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.redAccent,
                            foregroundColor: Colors.white,
                          ),
                          onPressed: _closeSession,
                          icon: const Icon(Icons.stop_circle_rounded),
                          label: Text(AppPrefs.tr(
                              'إنهاء الجلسة وحفظ الكشف', 'End Session')),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    '${AppPrefs.tr('الحاضرون', 'Attendees')} (${_attendees.length})',
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 16),
                  ),
                  IconButton(
                    onPressed: _refreshAttendees,
                    icon: const Icon(Icons.refresh_rounded),
                  ),
                ],
              ),
              ..._attendees.map(
                (a) => Card(
                  child: ListTile(
                    leading: CircleAvatar(
                      backgroundColor: primary.withOpacity(0.14),
                      child: Icon(Icons.person_rounded, color: primary),
                    ),
                    title: Text((a['student_name'] ?? '').toString()),
                    subtitle: Text((a['student_id'] ?? '').toString()),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
