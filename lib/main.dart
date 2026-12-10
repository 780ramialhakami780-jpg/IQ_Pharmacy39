import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';
import 'package:share_plus/share_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app_prefs.dart';
import 'services/notification_service.dart';
import 'screens/onboarding_registration_screen.dart';
import 'screens/home_screen.dart';
import 'screens/admin_panel_screen.dart';

import 'attendance_radar.dart';
import 'gpa_screen.dart';
import 'directory_screen.dart';

class AppInstallerHelper {
  static const MethodChannel _channel =
      MethodChannel('sonaa_aldawa/app_installer');

  static Future<void> installApk(String filePath, {String? fallbackTitle}) async {
    try {
      await _channel.invokeMethod('installApk', {'filePath': filePath});
    } catch (_) {
      await Share.shareXFiles(
        [XFile(filePath)],
        text: fallbackTitle ?? 'تثبيت تحديث صناع الدواء',
      );
    }
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Supabase.initialize(
    url: 'https://stvavavzjrcxcivxykfv.supabase.co',
    anonKey: 'sb_publishable_2D5B4SJgPAwqZqqgpiFaMA_HzTlka-k',
  );

  await AppPrefs.load();
  await AppSoundEffects.init();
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

class _SonaaAlDawaAppState extends State<SonaaAlDawaApp>
    with WidgetsBindingObserver {
  static const String _currentAppVersion = '2.6.0';
  late bool _isLoggedIn;
  late String _studentId;
  late String _studentName;
  late String _studentGender;
  bool _appUnlocked = false;
  bool _isAuthenticating = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _isLoggedIn = widget.isLoggedIn;
    _studentId = widget.studentId;
    _studentName = widget.studentName;
    _studentGender = widget.studentGender;
    _appUnlocked = !_isLoggedIn || !AppPrefs.hasAnySecurityLock;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _runStartupChecks();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        _isLoggedIn &&
        !_appUnlocked &&
        AppPrefs.hasAnySecurityLock &&
        !_isAuthenticating) {
      _triggerAppUnlock();
    }
  }

  Future<void> _triggerAppUnlock() async {
    if (_isAuthenticating) return;
    _isAuthenticating = true;
    try {
      final navCtx = NotificationService.navigatorKey.currentContext;
      if (navCtx == null) return;

      final ok = await AppLockSecurityGate.verify(navCtx);
      if (mounted && ok) {
        setState(() => _appUnlocked = true);
      }
    } finally {
      _isAuthenticating = false;
    }
  }

  Future<void> _runStartupChecks() async {
    if (_isLoggedIn && !_appUnlocked && AppPrefs.hasAnySecurityLock) {
      await _triggerAppUnlock();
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
          AppPrefs.tr(
            'يتوفر تحديث إجباري جديد لتطبيق صناع الدواء.',
            'A new mandatory update is available for Sonaa Al-Dawa.',
          );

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

    showModalBottomSheet(
      context: context,
      isDismissible: false,
      enableDrag: false,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => Directionality(
          textDirection: AppPrefs.textDirection,
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  AppPrefs.tr(
                    'تحديث إجباري جديد (v$targetVer)',
                    'New Mandatory Update (v$targetVer)',
                  ),
                  style: const TextStyle(
                      fontSize: 18, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 10),
                Text(notes),
                if (downloading) ...[
                  const SizedBox(height: 16),
                  LinearProgressIndicator(
                      value: progress, color: AppPrefs.pharmaPrimary),
                  const SizedBox(height: 6),
                  Text(
                    AppPrefs.tr(
                      'جاري التحميل داخل التطبيق: ${(progress * 100).round()}%',
                      'Downloading inside app: ${(progress * 100).round()}%',
                    ),
                  ),
                ],
                const SizedBox(height: 18),
                if (!downloading)
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppPrefs.pharmaPrimary,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14)),
                    ),
                    icon: const Icon(Icons.system_update_rounded),
                    label: Text(AppPrefs.tr('تحديث وتثبيت الآن', 'Update & Install Now')),
                    onPressed: () async {
                      setDlg(() => downloading = true);
                      final client = HttpClient();
                      try {
                        final req = await client.getUrl(Uri.parse(apkUrl));
                        final resp = await req.close();
                        final dir = await getTemporaryDirectory();
                        final file =
                            File('${dir.path}/Sonaa-AlDawa-v$targetVer.apk');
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
                        setDlg(() => downloading = false);
                        await AppInstallerHelper.installApk(
                          file.path,
                          fallbackTitle: 'تثبيت تحديث صناع الدواء v$targetVer',
                        );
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
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => UnifiedStudentAttendanceScreen(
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
        final isDark = AppPrefs.isDark;
        final fam = AppPrefs.resolvedFontFamily;

        SystemChrome.setSystemUIOverlayStyle(
          SystemUiOverlayStyle(
            statusBarColor: Colors.transparent,
            statusBarIconBrightness:
                isDark ? Brightness.light : Brightness.dark,
            statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
            systemNavigationBarColor:
                isDark ? AppPrefs.darkCardBg : Colors.white,
            systemNavigationBarIconBrightness:
                isDark ? Brightness.light : Brightness.dark,
          ),
        );

        final lightBase = ThemeData(
          useMaterial3: true,
          fontFamily: fam,
          colorSchemeSeed: AppPrefs.pharmaPrimary,
          scaffoldBackgroundColor: AppPrefs.pharmaScaffoldBg,
          brightness: Brightness.light,
          appBarTheme: const AppBarTheme(
            systemOverlayStyle: SystemUiOverlayStyle.dark,
          ),
          dialogTheme: DialogThemeData(
            backgroundColor: Colors.white,
            surfaceTintColor: Colors.transparent,
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(26)),
          ),
          bottomSheetTheme: const BottomSheetThemeData(
            backgroundColor: Colors.white,
            surfaceTintColor: Colors.transparent,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
            ),
          ),
        );
        final darkBase = ThemeData(
          useMaterial3: true,
          fontFamily: fam,
          colorSchemeSeed: AppPrefs.pharmaPrimary,
          scaffoldBackgroundColor: AppPrefs.darkScaffoldBg,
          brightness: Brightness.dark,
          appBarTheme: const AppBarTheme(
            systemOverlayStyle: SystemUiOverlayStyle.light,
          ),
          dialogTheme: DialogThemeData(
            backgroundColor: AppPrefs.darkCardBg,
            surfaceTintColor: Colors.transparent,
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(26)),
          ),
          bottomSheetTheme: const BottomSheetThemeData(
            backgroundColor: AppPrefs.darkCardBg,
            surfaceTintColor: Colors.transparent,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
            ),
          ),
        );

        return MaterialApp(
          navigatorKey: NotificationService.navigatorKey,
          debugShowCheckedModeBanner: false,
          title: AppPrefs.tr(
            'صناع الدواء - دفعة 39 صيدلة',
            'Sonaa Al-Dawa - Pharmacy Batch 39',
          ),
          locale: AppPrefs.localeNotifier.value,
          themeMode: AppPrefs.themeNotifier.value,
          theme: lightBase.copyWith(
            textTheme: AppPrefs.applyFontToTextTheme(lightBase.textTheme),
            primaryTextTheme:
                AppPrefs.applyFontToTextTheme(lightBase.primaryTextTheme),
          ),
          darkTheme: darkBase.copyWith(
            textTheme: AppPrefs.applyFontToTextTheme(darkBase.textTheme),
            primaryTextTheme:
                AppPrefs.applyFontToTextTheme(darkBase.primaryTextTheme),
          ),
          builder: (context, child) {
            return Directionality(
              textDirection: AppPrefs.textDirection,
              child: MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  textScaler: TextScaler.linear(AppPrefs.fontScale),
                ),
                child: child ?? const SizedBox.shrink(),
              ),
            );
          },
          routes: {
            '/admin': (_) => const AdminPanelSelectorScreen(),
            '/attendance': (_) => UnifiedStudentAttendanceScreen(
                  studentId: _studentId,
                  studentName: _studentName,
                  studentGender: _studentGender,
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
                  ? _LockedSplashScreen(onUnlockPressed: _triggerAppUnlock)
                  : Builder(
                      builder: (innerContext) => HomeScreen(
                        onOpenAdminPanel: () => _openAdminPanel(innerContext),
                        onOpenUnifiedAttendance: () =>
                            _openUnifiedAttendance(innerContext),
                        onOpenAdminRadar: () => _openAdminRadar(innerContext),
                      ),
                    ),
        );
      },
    );
  }
}

class _LockedSplashScreen extends StatelessWidget {
  final VoidCallback onUnlockPressed;
  const _LockedSplashScreen({required this.onUnlockPressed});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.all(22),
                decoration: BoxDecoration(
                  color: AppPrefs.pharmaPrimary.withOpacity(0.12),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  AppPrefs.faceUnlockEnabled
                      ? Icons.face_unlock_rounded
                      : Icons.fingerprint_rounded,
                  size: 68,
                  color: AppPrefs.pharmaPrimary,
                ),
              ),
              const SizedBox(height: 18),
              Text(
                AppPrefs.tr(
                  'تطبيق صناع الدواء مقفل',
                  'Sonaa Al-Dawa is Locked',
                ),
                style:
                    const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              Text(
                AppPrefs.tr(
                  'تحقق من هويتك بالبصمة أو قفل التطبيق للمتابعة',
                  'Verify using biometrics or app lock to continue',
                ),
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.grey),
              ),
              const SizedBox(height: 24),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppPrefs.pharmaPrimary,
                  foregroundColor: Colors.white,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 28, vertical: 14),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14)),
                ),
                icon: const Icon(Icons.lock_open_rounded),
                label: Text(
                  AppPrefs.tr('فتح القفل الآن', 'Unlock Now'),
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.bold),
                ),
                onPressed: onUnlockPressed,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class SamsungPatternPad extends StatefulWidget {
  final void Function(String patternCode) onPatternCompleted;
  final double size;

  const SamsungPatternPad({
    super.key,
    required this.onPatternCompleted,
    this.size = 240,
  });

  @override
  State<SamsungPatternPad> createState() => _SamsungPatternPadState();
}

class _SamsungPatternPadState extends State<SamsungPatternPad> {
  final List<int> _selected = [];
  Offset? _currentDrag;

  Offset _dotCenter(int index) {
    final int row = index ~/ 3;
    final int col = index % 3;
    final double step = widget.size / 3;
    return Offset(col * step + step / 2, row * step + step / 2);
  }

  void _checkHit(Offset localPos) {
    final double hitRadius = widget.size / 6.5;
    for (int i = 0; i < 9; i++) {
      if (!_selected.contains(i)) {
        final center = _dotCenter(i);
        if ((localPos - center).distance <= hitRadius) {
          setState(() => _selected.add(i));
          HapticFeedback.selectionClick();
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: GestureDetector(
        onPanStart: (details) {
          setState(() {
            _selected.clear();
            _currentDrag = details.localPosition;
          });
          _checkHit(details.localPosition);
        },
        onPanUpdate: (details) {
          setState(() => _currentDrag = details.localPosition);
          _checkHit(details.localPosition);
        },
        onPanEnd: (_) {
          final code = _selected.join('-');
          setState(() => _currentDrag = null);
          if (_selected.isNotEmpty) {
            widget.onPatternCompleted(code);
          }
          Future.delayed(const Duration(milliseconds: 280), () {
            if (mounted) setState(() => _selected.clear());
          });
        },
        child: SizedBox(
          width: widget.size,
          height: widget.size,
          child: CustomPaint(
            painter: _PatternPainter(
              selected: List<int>.from(_selected),
              currentDrag: _currentDrag,
              size: widget.size,
              color: AppPrefs.pharmaPrimary,
            ),
          ),
        ),
      ),
    );
  }
}

class _PatternPainter extends CustomPainter {
  final List<int> selected;
  final Offset? currentDrag;
  final double size;
  final Color color;

  _PatternPainter({
    required this.selected,
    required this.currentDrag,
    required this.size,
    required this.color,
  });

  Offset _center(int index) {
    final int row = index ~/ 3;
    final int col = index % 3;
    final double step = size / 3;
    return Offset(col * step + step / 2, row * step + step / 2);
  }

  @override
  void paint(Canvas canvas, Size canvasSize) {
    final linePaint = Paint()
      ..color = color.withOpacity(0.75)
      ..strokeWidth = 5.0
      ..strokeCap = StrokeCap.round;

    for (int i = 0; i < selected.length - 1; i++) {
      canvas.drawLine(_center(selected[i]), _center(selected[i + 1]), linePaint);
    }
    if (selected.isNotEmpty && currentDrag != null) {
      canvas.drawLine(_center(selected.last), currentDrag!, linePaint);
    }

    for (int i = 0; i < 9; i++) {
      final c = _center(i);
      final isSel = selected.contains(i);

      if (isSel) {
        final haloPaint = Paint()..color = color.withOpacity(0.18);
        canvas.drawCircle(c, 22, haloPaint);
      }

      final dotPaint = Paint()
        ..color = isSel ? color : Colors.grey.withOpacity(0.45);
      canvas.drawCircle(c, isSel ? 9 : 7, dotPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _PatternPainter oldDelegate) => true;
}

class AppLockSecurityGate {
  static final LocalAuthentication _auth = LocalAuthentication();

  static Future<bool> authenticateWithDeviceBiometrics() async {
    try {
      final bool canCheck = await _auth.canCheckBiometrics;
      final bool isSupported = await _auth.isDeviceSupported();
      if (!canCheck && !isSupported) return false;

      final enrolled = await _auth.getAvailableBiometrics();
      if (enrolled.isEmpty && !isSupported) return false;

      return await _auth.authenticate(
        localizedReason: AppPrefs.tr(
          'يرجى تأكيد هويتك لفتح تطبيق صناع الدواء',
          'Please authenticate to unlock Sonaa Al-Dawa',
        ),
        options: const AuthenticationOptions(
          stickyAuth: true,
          biometricOnly: false,
        ),
      );
    } catch (_) {
      return false;
    }
  }

  static Future<bool> verify(BuildContext context) async {
    if (!AppPrefs.hasAnySecurityLock) return true;

    if (AppPrefs.fingerprintEnabled || AppPrefs.faceUnlockEnabled) {
      final bioOk = await authenticateWithDeviceBiometrics();
      if (bioOk) return true;
      if (AppPrefs.appLockType == 'none') return false;
    }

    final type = AppPrefs.appLockType;
    if (type == 'none') return true;

    if (type == 'pattern') {
      String? err;
      final ok = await showModalBottomSheet<bool>(
        context: context,
        isDismissible: false,
        enableDrag: false,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setSheet) => Directionality(
            textDirection: AppPrefs.textDirection,
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    AppPrefs.tr('ارسم النمط لفتح التطبيق',
                        'Draw Pattern to Unlock'),
                    style: const TextStyle(
                        fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  if (err != null) ...[
                    const SizedBox(height: 6),
                    Text(err!,
                        style: const TextStyle(
                            color: Colors.red, fontWeight: FontWeight.bold)),
                  ],
                  const SizedBox(height: 14),
                  SamsungPatternPad(
                    onPatternCompleted: (code) {
                      if (code == AppPrefs.appPattern) {
                        Navigator.pop(ctx, true);
                      } else {
                        setSheet(() {
                          err = AppPrefs.tr(
                              'النمط غير صحيح، حاول مرة أخرى',
                              'Incorrect pattern, try again');
                        });
                      }
                    },
                  ),
                  if (AppPrefs.fingerprintEnabled ||
                      AppPrefs.faceUnlockEnabled)
                    TextButton.icon(
                      onPressed: () async {
                        final bioOk = await authenticateWithDeviceBiometrics();
                        if (bioOk && ctx.mounted) Navigator.pop(ctx, true);
                      },
                      icon: const Icon(Icons.fingerprint_rounded),
                      label: Text(AppPrefs.tr(
                          'استخدام البصمة', 'Use Biometrics')),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
      return ok == true;
    }

    final controller = TextEditingController();
    String? errorMsg;

    final result = await showModalBottomSheet<bool>(
      context: context,
      isDismissible: false,
      enableDrag: false,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => Directionality(
          textDirection: AppPrefs.textDirection,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
                24, 24, 24, MediaQuery.of(ctx).viewInsets.bottom + 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Icon(Icons.lock_rounded,
                        color: AppPrefs.pharmaPrimary),
                    const SizedBox(width: 8),
                    Text(
                      type == 'pin'
                          ? AppPrefs.tr('أدخل رمز PIN', 'Enter PIN Code')
                          : AppPrefs.tr('أدخل كلمة المرور', 'Enter Password'),
                      style: const TextStyle(
                          fontSize: 17, fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: controller,
                  obscureText: true,
                  autofocus: true,
                  keyboardType: type == 'pin'
                      ? TextInputType.number
                      : TextInputType.visiblePassword,
                  decoration: InputDecoration(
                    hintText: type == 'pin' ? '••••' : '••••••••',
                    errorText: errorMsg,
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14)),
                  ),
                ),
                const SizedBox(height: 12),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppPrefs.pharmaPrimary,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14)),
                  ),
                  onPressed: () {
                    final expected =
                        type == 'pin' ? AppPrefs.appPin : AppPrefs.appPassword;
                    if (controller.text.trim() == expected.trim()) {
                      Navigator.pop(ctx, true);
                    } else {
                      setDlg(() {
                        errorMsg = AppPrefs.tr(
                          'الرمز المدخل غير صحيح',
                          'Incorrect code entered',
                        );
                      });
                    }
                  },
                  child: Text(AppPrefs.tr('تأكيد', 'Confirm'),
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                ),
                if (AppPrefs.fingerprintEnabled || AppPrefs.faceUnlockEnabled)
                  TextButton.icon(
                    onPressed: () async {
                      final bioOk = await authenticateWithDeviceBiometrics();
                      if (bioOk && ctx.mounted) {
                        Navigator.pop(ctx, true);
                      }
                    },
                    icon: const Icon(Icons.fingerprint_rounded),
                    label: Text(
                      AppPrefs.tr(
                        'استخدام بصمة الإصبع / الوجه',
                        'Use Fingerprint / Face',
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    return result == true;
  }
}
