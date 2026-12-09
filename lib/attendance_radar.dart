import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_ble_peripheral/flutter_ble_peripheral.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'app_prefs.dart';
import 'services/notification_service.dart';

/// ----------------------------------------------------------------------------
/// شاشة رادار التحضير للمشرفين والمناديب (AdminRadarScreen):
/// 1. تبدأ بقائمة نظيفة تماماً للجلسة الجديدة (لا تعرض طلاب جلسات تجريبية سابقة).
/// 2. تقوم بتحضير المشرف/المندوب تلقائياً فور فتح وتشغيل الرادار وتسجيل اسمه في القائمة.
/// ----------------------------------------------------------------------------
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
  final FlutterBlePeripheral _blePeripheral = FlutterBlePeripheral();
  final TextEditingController _subjectCtrl = TextEditingController();
  final TextEditingController _manualIdCtrl = TextEditingController();

  bool _isBroadcasting = false;
  String _sessionCode = '';
  String _dynamicPin = '----';
  Timer? _pinTimer;
  Timer? _pollTimer;

  // قائمة طلاب الجلسة الحالية فقط (تبدأ نظيفة وتضيف المشرف تلقائياً)
  final List<Map<String, dynamic>> _sessionAttendees = [];

  String _supervisorId = '';
  String _supervisorName = '';

  @override
  void initState() {
    super.initState();
    _supervisorName = widget.adminName;
    _initCleanRadarSession();
  }

  @override
  void dispose() {
    _pinTimer?.cancel();
    _pollTimer?.cancel();
    _stopBleBroadcastSilently();
    _subjectCtrl.dispose();
    _manualIdCtrl.dispose();
    super.dispose();
  }

  Future<void> _initCleanRadarSession() async {
    final prefs = await SharedPreferences.getInstance();
    _supervisorId = prefs.getString('student_id') ?? 'ADMIN';
    final storedName = prefs.getString('student_name') ?? '';
    if (storedName.isNotEmpty) {
      _supervisorName = storedName;
    }

    // توليد رمز جلسة جديد ونظيف وإفراغ أي سجلات قديمة من الواجهة
    final now = DateTime.now();
    final newSessionCode =
        'SONAA_${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}_${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}${now.second.toString().padLeft(2, '0')}';

    setState(() {
      _sessionAttendees.clear();
      _sessionCode = newSessionCode;
    });

    await _startRadarAndAutoCheckInSupervisor();
  }

  String _generateRandomPin() {
    final r = Random();
    return (1000 + r.nextInt(9000)).toString();
  }

  Future<void> _startRadarAndAutoCheckInSupervisor() async {
    final pin = _generateRandomPin();
    setState(() {
      _isBroadcasting = true;
      _dynamicPin = pin;
    });

    // 1. التحضير التلقائي للمشرف فور فتح وتشغيل الرادار
    await _autoCheckInSupervisor();

    // 2. بث إشارة البلوتوث BLE
    try {
      final advertiseData = AdvertiseData(
        serviceUuid: 'bf27730d-860a-4e09-889c-2d8b6a9e0fe7',
        localName: 'SONAA-$pin',
        manufacturerId: 1234,
        manufacturerData: Uint8List.fromList(utf8.encode('SONAA:$pin')),
      );
      await _blePeripheral.start(advertiseData: advertiseData);
    } catch (_) {}

    // 3. تحديث الكود المتغير كل 10 ثوانٍ
    _pinTimer?.cancel();
    _pinTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      if (!mounted || !_isBroadcasting) return;
      setState(() => _dynamicPin = _generateRandomPin());
    });

    // 4. مزامنة الطلاب المنضمين لهذه الجلسة فقط من Supabase
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(seconds: 4), (_) {
      _fetchCurrentSessionAttendees();
    });
  }

  Future<void> _autoCheckInSupervisor() async {
    final subject = _subjectCtrl.text.trim().isEmpty
        ? AppPrefs.tr('محاضرة دراسية', 'Academic Lecture')
        : _subjectCtrl.text.trim();

    final alreadyInList = _sessionAttendees
        .any((s) => (s['student_id'] ?? '').toString() == _supervisorId);
    if (!alreadyInList && _supervisorId.isNotEmpty) {
      final supervisorEntry = {
        'student_id': _supervisorId,
        'student_name': _supervisorName,
        'session_code': _sessionCode,
        'recorded_by': '$_supervisorName (تحضير تلقائي للمشرف)',
        'status': 'present',
        'is_supervisor': true,
      };
      if (mounted) {
        setState(() {
          _sessionAttendees.insert(0, supervisorEntry);
        });
      }

      // حفظ سجل حضور المشرف محلياً في سجل الحضور
      try {
        final prefs = await SharedPreferences.getInstance();
        final raw = prefs.getString('cache_my_attendance') ?? '[]';
        final list = List<Map<String, dynamic>>.from(
          (jsonDecode(raw) as List).map((e) => Map<String, dynamic>.from(e)),
        );
        list.removeWhere((e) => e['session_code'] == _sessionCode);
        list.insert(0, supervisorEntry);
        await prefs.setString('cache_my_attendance', jsonEncode(list));
      } catch (_) {}

      // رفع سجل حضور المشرف إلى Supabase
      try {
        await Supabase.instance.client.from('attendance_records').insert({
          'student_id': _supervisorId,
          'student_name': _supervisorName,
          'session_code': _sessionCode,
          'subject_name': subject,
          'recorded_by': '$_supervisorName (تحضير تلقائي)',
          'target_gender': widget.targetSection,
        });
      } catch (_) {}
    }
  }

  Future<void> _fetchCurrentSessionAttendees() async {
    if (_sessionCode.isEmpty) return;
    try {
      final rows = await Supabase.instance.client
          .from('attendance_records')
          .select()
          .eq('session_code', _sessionCode)
          .order('id', ascending: false);

      if (!mounted) return;
      for (final r in rows) {
        final sid = (r['student_id'] ?? '').toString();
        if (sid.isNotEmpty &&
            !_sessionAttendees
                .any((e) => (e['student_id'] ?? '').toString() == sid)) {
          setState(() {
            _sessionAttendees.add(Map<String, dynamic>.from(r));
          });
        }
      }
    } catch (_) {}
  }

  Future<void> _stopBleBroadcastSilently() async {
    try {
      await _blePeripheral.stop();
    } catch (_) {}
  }

  Future<void> _toggleRadar() async {
    if (_isBroadcasting) {
      _pinTimer?.cancel();
      _pollTimer?.cancel();
      await _stopBleBroadcastSilently();
      setState(() => _isBroadcasting = false);
    } else {
      await _initCleanRadarSession();
    }
  }

  Future<void> _addStudentManuallyById() async {
    final sid = _manualIdCtrl.text.trim();
    if (sid.isEmpty) return;
    _manualIdCtrl.clear();

    if (_sessionAttendees.any((e) => e['student_id'].toString() == sid)) {
      return;
    }

    String sName = AppPrefs.tr('طالب ($sid)', 'Student ($sid)');
    try {
      final st = await Supabase.instance.client
          .from('students')
          .select('full_name, name')
          .eq('student_id', sid)
          .maybeSingle();
      if (st != null) {
        sName = (st['full_name'] ?? st['name'] ?? sName).toString();
      }
    } catch (_) {}

    final record = {
      'student_id': sid,
      'student_name': sName,
      'session_code': _sessionCode,
      'recorded_by': _supervisorName,
      'status': 'present',
    };

    setState(() => _sessionAttendees.add(record));
    AppSoundEffects.playAttendanceConfirmed();

    try {
      await Supabase.instance.client.from('attendance_records').insert({
        'student_id': sid,
        'student_name': sName,
        'session_code': _sessionCode,
        'subject_name': _subjectCtrl.text.trim(),
        'recorded_by': _supervisorName,
        'target_gender': widget.targetSection,
      });
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    const primary = AppPrefs.pharmaPrimary;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? AppPrefs.darkCardBg : Colors.white;

    return Directionality(
      textDirection: AppPrefs.textDirection,
      child: Scaffold(
        backgroundColor:
            isDark ? AppPrefs.darkScaffoldBg : AppPrefs.pharmaScaffoldBg,
        appBar: AppBar(
          title: Text(
              AppPrefs.tr('رادار التحضير الذكي', 'Smart Attendance Radar')),
          actions: [
            IconButton(
              tooltip: AppPrefs.tr('بدء جلسة جديدة نظيفة', 'New Clean Session'),
              icon: const Icon(Icons.restart_alt_rounded),
              onPressed: _initCleanRadarSession,
            ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            // بطاقة حالة البث والكود المتغير وباركود QR
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: _isBroadcasting
                      ? [const Color(0xFF00695C), const Color(0xFF00897B)]
                      : [Colors.blueGrey.shade700, Colors.blueGrey.shade800],
                ),
                borderRadius: BorderRadius.circular(22),
              ),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          Icon(
                            _isBroadcasting
                                ? Icons.radar_rounded
                                : Icons.portable_wifi_off_rounded,
                            color: Colors.white,
                            size: 28,
                          ),
                          const SizedBox(width: 10),
                          Text(
                            _isBroadcasting
                                ? AppPrefs.tr('الرادار نشط الآن', 'Radar Active')
                                : AppPrefs.tr('الرادار متوقف', 'Radar Stopped'),
                            style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: 16),
                          ),
                        ],
                      ),
                      ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.white,
                          foregroundColor: primary,
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12)),
                        ),
                        onPressed: _toggleRadar,
                        child: Text(
                          _isBroadcasting
                              ? AppPrefs.tr('إيقاف', 'Stop')
                              : AppPrefs.tr('تشغيل', 'Start'),
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      Column(
                        children: [
                          Text(
                            AppPrefs.tr('الكود المتغير (10 ثوانٍ)',
                                'Dynamic PIN (10s)'),
                            style: const TextStyle(
                                color: Colors.white70, fontSize: 12),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            _dynamicPin,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 32,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 6,
                            ),
                          ),
                        ],
                      ),
                      Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: QrImageView(
                          data: 'SONAA|$_sessionCode|$_dynamicPin',
                          size: 86,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            const SizedBox(height: 14),
            Card(
              color: cardBg,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18)),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  children: [
                    TextField(
                      controller: _subjectCtrl,
                      decoration: InputDecoration(
                        labelText: AppPrefs.tr(
                            'اسم المادة / المحاضرة (اختياري)',
                            'Subject / Lecture Name (Optional)'),
                        prefixIcon: const Icon(Icons.menu_book_rounded),
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _manualIdCtrl,
                            keyboardType: TextInputType.number,
                            decoration: InputDecoration(
                              hintText: AppPrefs.tr(
                                  'تحضير يدوي برقم القيد...',
                                  'Manual check-in by Student ID...'),
                              isDense: true,
                              border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12)),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: primary,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 12),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12)),
                          ),
                          icon: const Icon(Icons.person_add_rounded, size: 18),
                          label: Text(AppPrefs.tr('تحضير', 'Add')),
                          onPressed: _addStudentManuallyById,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 16),
            Text(
              '${AppPrefs.tr('الحاضرون في هذه الجلسة', 'Current Session Attendees')} (${_sessionAttendees.length})',
              style:
                  const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),

            ..._sessionAttendees.map((st) {
              final isSup = st['is_supervisor'] == true;
              return Card(
                color: cardBg,
                margin: const EdgeInsets.only(bottom: 8),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16)),
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: (isSup ? Colors.amber : Colors.green)
                        .withOpacity(0.16),
                    child: Icon(
                      isSup ? Icons.verified_user_rounded : Icons.check_rounded,
                      color: isSup ? Colors.amber.shade800 : Colors.green,
                    ),
                  ),
                  title: Text(
                    (st['student_name'] ?? '').toString(),
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  subtitle: Text(
                    isSup
                        ? AppPrefs.tr(
                            'مشرف الجلسة • تم تحضيرك تلقائياً ✓',
                            'Session Supervisor • Auto checked-in ✓')
                        : '${AppPrefs.tr('رقم القيد:', 'ID:')} ${st['student_id']}',
                    style: TextStyle(
                      fontSize: 12,
                      color: isSup ? primary : Colors.grey,
                      fontWeight: isSup ? FontWeight.bold : FontWeight.normal,
                    ),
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

/// ----------------------------------------------------------------------------
/// نافذة التحضير السريع للطلاب (StudentFastAttendanceSheet)
/// ----------------------------------------------------------------------------
class StudentFastAttendanceSheet extends StatefulWidget {
  final String studentId;
  final String studentName;
  final String studentGender;

  const StudentFastAttendanceSheet({
    super.key,
    required this.studentId,
    required this.studentName,
    required this.studentGender,
  });

  @override
  State<StudentFastAttendanceSheet> createState() =>
      _StudentFastAttendanceSheetState();
}

class _StudentFastAttendanceSheetState
    extends State<StudentFastAttendanceSheet> {
  final TextEditingController _pinCtrl = TextEditingController();
  bool _submitting = false;
  bool _scanningQr = false;

  @override
  void dispose() {
    _pinCtrl.dispose();
    super.dispose();
  }

  Future<void> _submitCheckIn({
    required String codeOrPin,
    String sessionCode = '',
  }) async {
    if (codeOrPin.trim().isEmpty) return;
    setState(() => _submitting = true);

    final effectiveSession = sessionCode.isNotEmpty
        ? sessionCode
        : 'SONAA_PIN_${codeOrPin.trim()}';

    final record = {
      'student_id': widget.studentId,
      'student_name': widget.studentName,
      'session_code': effectiveSession,
      'recorded_by': AppPrefs.tr('رادار التحضير', 'Attendance Radar'),
      'status': 'present',
    };

    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('cache_my_attendance') ?? '[]';
      final list = List<Map<String, dynamic>>.from(
        (jsonDecode(raw) as List).map((e) => Map<String, dynamic>.from(e)),
      );
      list.insert(0, record);
      await prefs.setString('cache_my_attendance', jsonEncode(list));
    } catch (_) {}

    try {
      await Supabase.instance.client.from('attendance_records').insert({
        'student_id': widget.studentId,
        'student_name': widget.studentName,
        'session_code': effectiveSession,
        'recorded_by': 'تحضير ذاتي عبر الرادار',
        'target_gender': widget.studentGender,
      });
    } catch (_) {}

    await AppSoundEffects.playAttendanceConfirmed();
    await NotificationService.instance.triggerStudentCheckedInNotification(
      sessionId: effectiveSession,
      subjectName: AppPrefs.tr('المحاضرة الحالية', 'Current Lecture'),
      supervisorName: AppPrefs.tr('مشرف القاعة', 'Hall Supervisor'),
    );

    if (mounted) {
      setState(() => _submitting = false);
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            AppPrefs.tr(
              '✅ تم تسجيل حضورك بنجاح!',
              '✅ Your attendance has been recorded!',
            ),
          ),
          backgroundColor: Colors.green,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    const primary = AppPrefs.pharmaPrimary;
    return Padding(
      padding: EdgeInsets.fromLTRB(
          24, 24, 24, MediaQuery.of(context).viewInsets.bottom + 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.radar_rounded, color: primary, size: 28),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  AppPrefs.tr('تسجيل الحضور السريع', 'Quick Attendance Check-in'),
                  style: const TextStyle(
                      fontSize: 18, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (_scanningQr)
            SizedBox(
              height: 210,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: MobileScanner(
                  onDetect: (capture) {
                    final barcodes = capture.barcodes;
                    if (barcodes.isNotEmpty) {
                      final raw = barcodes.first.rawValue ?? '';
                      if (raw.startsWith('SONAA|')) {
                        final parts = raw.split('|');
                        setState(() => _scanningQr = false);
                        _submitCheckIn(
                          codeOrPin: parts.length > 2 ? parts[2] : raw,
                          sessionCode: parts.length > 1 ? parts[1] : '',
                        );
                      }
                    }
                  },
                ),
              ),
            )
          else ...[
            TextField(
              controller: _pinCtrl,
              keyboardType: TextInputType.number,
              maxLength: 4,
              textAlign: TextAlign.center,
              style: const TextStyle(
                  fontSize: 22, letterSpacing: 8, fontWeight: FontWeight.bold),
              decoration: InputDecoration(
                hintText: '0000',
                labelText: AppPrefs.tr(
                    'أدخل كود التحضير الظاهر لدى المندوب',
                    'Enter 4-digit Attendance PIN'),
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14)),
              ),
            ),
            const SizedBox(height: 10),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: primary,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14)),
              ),
              icon: const Icon(Icons.check_circle_rounded),
              label: Text(
                AppPrefs.tr('تأكيد الحضور الآن', 'Confirm Attendance Now'),
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              onPressed: _submitting
                  ? null
                  : () => _submitCheckIn(codeOrPin: _pinCtrl.text),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14)),
              ),
              icon: const Icon(Icons.qr_code_scanner_rounded),
              label: Text(AppPrefs.tr('مسح باركود QR', 'Scan QR Code')),
              onPressed: () => setState(() => _scanningQr = true),
            ),
          ],
        ],
      ),
    );
  }
}
