import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app_prefs.dart';
import 'services/notification_service.dart';
import 'screens/onboarding_registration_screen.dart';
import 'screens/home_screen.dart';
import 'screens/admin_panel_screen.dart';
import 'screens/settings_screen.dart';

import 'attendance_radar.dart';
import 'gpa_screen.dart';
import 'directory_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Supabase.initialize(
    url: 'https://stvavavzjrcxcivxykfv.supabase.co',
    anonKey: 'sb_publishable_2D5B4SJgPAwqZqqgpiFaMA_HzTlka-k',
  );

  await AppPrefs.load();
  await NotificationService.instance.initialize();

  final prefs = await SharedPreferences.getInstance();
  final bool isLoggedIn = prefs.getBool('is_logged_in') ?? false;
  final String studentId = prefs.getString('student_id') ?? '';
  final String studentName = prefs.getString('student_name') ?? 'مستخدم';
  final String studentGender = prefs.getString('student_gender') ?? 'male';

  runApp(
    SonaaAlDawaApp(
      isLoggedIn: isLoggedIn,
      studentId: studentId,
      studentName: studentName,
      studentGender: studentGender,
    ),
  );
}

class SonaaAlDawaApp extends StatefulWidget {
  final bool isLoggedIn;
  final String studentId;
  final String studentName;
  final String studentGender;

  const SonaaAlDawaApp({
    super.key,
    required this.isLoggedIn,
    required this.studentId,
    required this.studentName,
    required this.studentGender,
  });

  @override
  State<SonaaAlDawaApp> createState() => _SonaaAlDawaAppState();
}

class _SonaaAlDawaAppState extends State<SonaaAlDawaApp> {
  static const String _currentAppVersion = '1.5.0';
  late bool _isLoggedIn;
  late String _studentId;
  late String _studentName;
  late String _studentGender;
  bool _appUnlocked = false;

  @override
  void initState() {
    super.initState();
    _isLoggedIn = widget.isLoggedIn;
    _studentId = widget.studentId;
    _studentName = widget.studentName;
    _studentGender = widget.studentGender;
    _appUnlocked = !_isLoggedIn || AppPrefs.appLockType == 'none';
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _runStartupChecks();
    });
  }

  Future<void> _runStartupChecks() async {
    final navCtx = NotificationService.navigatorKey.currentContext;
    if (navCtx == null) return;

    if (_isLoggedIn && !_appUnlocked && AppPrefs.appLockType != 'none') {
      final ok = await AppLockVerifier.verifyUserLock(navCtx);
      if (mounted && ok) {
        setState(() => _appUnlocked = true);
      }
    }

    try {
      final rows = await Supabase.instance.client
          .from('app_settings')
          .select('key, value')
          .inFilter('key', [
            'latest_version',
            'min_required_version',
            'apk_download_url',
            'release_notes',
          ]);
      final Map<String, String> map = {
        for (final r in rows)
          (r['key'] ?? '').toString(): (r['value'] ?? '').toString()
      };
      final minVer = map['min_required_version'] ?? '';
      final latestVer = map['latest_version'] ?? '';
      final apkUrl = map['apk_download_url'] ?? '';
      final notes = map['release_notes'] ??
          'يتوفر تحديث إجباري جديد لتطبيق صناع الدواء.';

      if (apkUrl.isNotEmpty && _isVersionLower(_currentAppVersion, minVer)) {
        final ctx = NotificationService.navigatorKey.currentContext;
        if (ctx != null && ctx.mounted) {
          _showMandatoryInAppUpdateDialog(ctx, latestVer, apkUrl, notes);
        }
      }
    } catch (_) {}
  }

  bool _isVersionLower(String current, String minReq) {
    if (minReq.trim().isEmpty) return false;
    final cParts =
        current.split('.').map((e) => int.tryParse(e) ?? 0).toList();
    final mParts =
        minReq.split('.').map((e) => int.tryParse(e) ?? 0).toList();
    for (int i = 0; i < 3; i++) {
      final c = i < cParts.length ? cParts[i] : 0;
      final m = i < mParts.length ? mParts[i] : 0;
      if (c < m) return true;
      if (c > m) return false;
    }
    return false;
  }

  void _showMandatoryInAppUpdateDialog(
    BuildContext context,
    String targetVer,
    String apkUrl,
    String notes,
  ) {
    bool downloading = false;
    double progress = 0.0;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(22)),
            title: Text('تحديث إجباري جديد (v$targetVer)'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(notes),
                if (downloading) ...[
                  const SizedBox(height: 16),
                  LinearProgressIndicator(
                      value: progress, color: AppPrefs.pharmaPrimary),
                  const SizedBox(height: 6),
                  Text(
                      'جاري التحميل داخل التطبيق: ${(progress * 100).round()}%'),
                ],
              ],
            ),
            actions: [
              if (!downloading)
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppPrefs.pharmaPrimary,
                    foregroundColor: Colors.white,
                  ),
                  icon: const Icon(Icons.system_update_rounded),
                  label: const Text('تحديث الآن'),
                  onPressed: () async {
                    setDlg(() => downloading = true);
                    final client = HttpClient();
                    try {
                      final req = await client.getUrl(Uri.parse(apkUrl));
                      final resp = await req.close();
                      final dir = await getTemporaryDirectory();
                      final file = File(
                          '${dir.path}/Sonaa-AlDawa-v$targetVer.apk');
                      final sink = file.openWrite();
                      final total = resp.contentLength;
                      int rec = 0;
                      await for (final chunk in resp) {
                        sink.add(chunk);
                        rec += chunk.length;
                        if (total > 0) {
                          setDlg(() =>
                              progress = (rec / total).clamp(0.02, 0.99));
                        }
                      }
                      await sink.flush();
                      await sink.close();
                      await Share.shareXFiles([XFile(file.path)],
                          text: 'تثبيت تحديث صناع الدواء v$targetVer');
                    } catch (_) {
                      setDlg(() => downloading = false);
                    } finally {
                      client.close();
                    }
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _handleRegistrationCompleted() async {
    final prefs = await SharedPreferences.getInstance();
    await AppPrefs.load();
    setState(() {
      _isLoggedIn = true;
      _appUnlocked = true;
      _studentId = prefs.getString('student_id') ?? '';
      _studentName = prefs.getString('student_name') ?? 'مستخدم';
      _studentGender = prefs.getString('student_gender') ?? 'male';
    });
  }

  void _openAdminPanel(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => const AdminPanelSelectorScreen(),
      ),
    );
  }

  void _openUnifiedAttendance(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => Directionality(
        textDirection: TextDirection.rtl,
        child: StudentFastAttendanceSheet(
          studentId: _studentId,
          studentName: _studentName,
          studentGender: _studentGender,
        ),
      ),
    );
  }

  void _openAdminRadar(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => AdminRadarScreen(
          adminName: _studentName,
          targetSection: _studentGender,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: AppPrefs.settingsNotifier,
      builder: (context, _, __) {
        final lightBase = ThemeData(
          useMaterial3: true,
          colorSchemeSeed: AppPrefs.pharmaPrimary,
          scaffoldBackgroundColor: AppPrefs.pharmaScaffoldBg,
          brightness: Brightness.light,
        );
        final darkBase = ThemeData(
          useMaterial3: true,
          colorSchemeSeed: AppPrefs.pharmaPrimary,
          scaffoldBackgroundColor: AppPrefs.darkScaffoldBg,
          brightness: Brightness.dark,
        );

        return MaterialApp(
          navigatorKey: NotificationService.navigatorKey,
          debugShowCheckedModeBanner: false,
          title: 'صناع الدواء - دفعة 39 صيدلة',
          locale: AppPrefs.localeNotifier.value,
          themeMode: AppPrefs.themeNotifier.value,
          theme: lightBase.copyWith(
            textTheme: AppPrefs.applyFontToTextTheme(lightBase.textTheme),
          ),
          darkTheme: darkBase.copyWith(
            textTheme: AppPrefs.applyFontToTextTheme(darkBase.textTheme),
          ),
          builder: (context, child) {
            return MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: TextScaler.linear(AppPrefs.fontScale),
              ),
              child: child ?? const SizedBox.shrink(),
            );
          },
          routes: {
            '/admin': (_) => const AdminPanelSelectorScreen(),
            '/attendance': (_) => Scaffold(
                  body: StudentFastAttendanceSheet(
                    studentId: _studentId,
                    studentName: _studentName,
                    studentGender: _studentGender,
                  ),
                ),
            '/admin-radar': (_) => AdminRadarScreen(
                  adminName: _studentName,
                  targetSection: _studentGender,
                ),
            '/gpa': (_) => const GpaScreen(),
            '/directory': (_) => const DirectoryScreen(),
          },
          home: !_isLoggedIn
              ? OnboardingRegistrationScreen(
                  onCompleted: _handleRegistrationCompleted,
                )
              : !_appUnlocked
                  ? Scaffold(
                      body: Center(
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppPrefs.pharmaPrimary,
                            foregroundColor: Colors.white,
                          ),
                          icon: const Icon(Icons.lock_open_rounded),
                          label: const Text('فتح قفل التطبيق'),
                          onPressed: _runStartupChecks,
                        ),
                      ),
                    )
                  : Builder(
                      builder: (innerContext) => HomeScreen(
                        onOpenAdminPanel: () =>
                            _openAdminPanel(innerContext),
                        onOpenUnifiedAttendance: () =>
                            _openUnifiedAttendance(innerContext),
                        onOpenAdminRadar: () =>
                            _openAdminRadar(innerContext),
                      ),
                    ),
        );
      },
    );
  }
}