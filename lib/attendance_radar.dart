import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'app_prefs.dart';
import 'screens/home_screen.dart';
import 'services/notification_service.dart';
import 'services/offline_attendance_service.dart';

class StudentFastAttendanceSheet extends StatelessWidget {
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
  Widget build(BuildContext context) {
    return UnifiedStudentAttendanceScreen(
      studentId: studentId,
      studentName: studentName,
      studentGender: studentGender,
    );
  }
}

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
  late String _sessionId;
  String _dynamicPin = '0000';
  int _secondsLeft = 10;
  Timer? _pinTimer;
  List<Map<String, dynamic>> _attendeesList = [];
  String _subjectName = 'جلسة تحضير القاعة';

  @override
  void initState() {
    super.initState();
    _sessionId =
        'SONAA_${DateTime.now().year}${DateTime.now().month.toString().padLeft(2, '0')}${DateTime.now().day.toString().padLeft(2, '0')}';
    _rotatePin();
    _pinTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      if (_secondsLeft <= 1) {
        _rotatePin();
      } else {
        setState(() => _secondsLeft--);
      }
    });
    _loadSessionAttendees();
  }

  @override
  void dispose() {
    _pinTimer?.cancel();
    super.dispose();
  }

  void _rotatePin() {
    final rnd = Random();
    final code = (1000 + rnd.nextInt(9000)).toString();
    setState(() {
      _dynamicPin = code;
      _secondsLeft = 10;
    });
  }

  Future<void> _loadSessionAttendees() async {
    final prefs = await SharedPreferences.getInstance();
    final adminId = prefs.getString('student_id') ?? 'SUPERVISOR';
    await OfflineAttendanceService.instance.startSupervisorSession(
      sessionId: _sessionId,
      subjectName: _subjectName,
      lectureType: 'نظري',
      supervisorId: adminId,
      supervisorName: widget.adminName,
      gender: widget.targetSection,
    );
    final sessions =
        await OfflineAttendanceService.instance.getAllLocalSessions();
    final current = sessions[_sessionId] as Map<String, dynamic>?;
    if (current != null && mounted) {
      final attMap =
          Map<String, dynamic>.from(current['attendees'] as Map? ?? {});
      setState(() {
        _attendeesList = attMap.values
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
      });
    }
  }

  Future<void> _scanStudentQr() async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (ctx) => Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            appBar: AppBar(title: const Text('مسح بطاقة الطالب (QR)')),
            body: MobileScanner(
              onDetect: (capture) async {
                final barcodes = capture.barcodes;
                if (barcodes.isEmpty) return;
                final raw = barcodes.first.rawValue ?? '';
                if (raw.isEmpty) return;
                Navigator.pop(ctx);
                try {
                  final map = jsonDecode(raw) as Map<String, dynamic>;
                  final sid = (map['id'] ?? '').toString();
                  final sname = (map['name'] ?? '').toString();
                  if (sid.isNotEmpty) {
                    await OfflineAttendanceService.instance
                        .registerStudentLocally(
                      sessionId: _sessionId,
                      studentId: sid,
                      studentName: sname,
                      recordedBy: widget.adminName,
                    );
                    await AppSoundEffects.playAttendanceConfirmed();
                    _loadSessionAttendees();
                  }
                } catch (_) {}
              },
            ),
          ),
        ),
      ),
    );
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
          title: const Text('رادار التحضير المباشر (أوفلاين 100%)',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
          actions: [
            IconButton(
              tooltip: 'نسخ الكشف لـ Excel',
              icon: const Icon(Icons.copy_all_rounded),
              onPressed: () async {
                final txt = await OfflineAttendanceService.instance
                    .formatUnifiedSheetForDoctor(_sessionId);
                await Clipboard.setData(ClipboardData(text: txt));
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('✅ تم نسخ كشف الحضور بصيغة Excel'),
                      backgroundColor: Colors.green,
                    ),
                  );
                }
              },
            ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                    colors: [Color(0xFF0A2E2A), Color(0xFF0F4C45)]),
                borderRadius: BorderRadius.circular(22),
              ),
              child: Column(
                children: [
                  const Text(
                    'الكود المتغيّر للجلسة (يتجدد كل 10 ثوانٍ)',
                    style: TextStyle(color: Colors.white70, fontSize: 13),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _dynamicPin,
                    style: const TextStyle(
                      color: Colors.tealAccent,
                      fontSize: 38,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 8,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'يتغير خلال $_secondsLeft ثانية',
                    style: const TextStyle(color: Colors.white70, fontSize: 12),
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    height: 46,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.tealAccent,
                        foregroundColor: Colors.black,
                      ),
                      icon: const Icon(Icons.qr_code_scanner_rounded),
                      label: const Text('مسح كود QR من هاتف الطالب',
                          style: TextStyle(fontWeight: FontWeight.bold)),
                      onPressed: _scanStudentQr,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            Text(
              'الطلاب الحاضرون في الجلسة (${_attendeesList.length})',
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
            ),
            const SizedBox(height: 10),
            ..._attendeesList.map((att) => Card(
                  color: cardBg,
                  margin: const EdgeInsets.only(bottom: 8),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14)),
                  child: ListTile(
                    leading: const Icon(Icons.check_circle_rounded,
                        color: Colors.green),
                    title: Text((att['student_name'] ?? '').toString(),
                        style: const TextStyle(fontWeight: FontWeight.bold)),
                    subtitle: Text('رقم القيد: ${att['student_id'] ?? ''}'),
                  ),
                )),
          ],
        ),
      ),
    );
  }
}
