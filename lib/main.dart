import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_prefs.dart';
import 'services/notification_service.dart';
import 'services/university_cloud_router.dart';
import 'screens/onboarding_registration_screen.dart';
import 'screens/home_screen.dart';
import 'screens/admin_panel_screen.dart';
import 'attendance_radar.dart';

class AppInstallerHelper {
  static const MethodChannel _channel =
      MethodChannel('sonaa_aldawa/app_installer');

  static Future<void> installApk(String filePath, {String? fallbackTitle}) async {
    try {
      await _channel.invokeMethod('installApk', {'filePath': filePath});
    } catch (_) {
      await Share.shareXFiles(
        [XFile(filePath)],
        text: fallbackTitle ?? 'تحديث التطبيق',
      );
    }
  }
}

/// بوابة التحقق الأمني المستدعاة من شاشة الإعدادات (AppLockSecurityGate.verify)
class AppLockSecurityGate {
  static String get _activeSecret {
    switch (AppPrefs.appLockType) {
      case 'pin':
        return AppPrefs.appPin;
      case 'password':
        return AppPrefs.appPassword;
      case 'pattern':
        return AppPrefs.appPattern;
      default:
        return '';
    }
  }

  static Future<bool> verify(BuildContext context) async {
    final lockType = AppPrefs.appLockType;
    final expectedSecret = _activeSecret;
    final hasBiometric =
        AppPrefs.fingerprintEnabled || AppPrefs.faceUnlockEnabled;

    if (lockType == 'none' && !hasBiometric) {
      return true;
    }

    if (hasBiometric) {
      try {
        final auth = LocalAuthentication();
        final ok = await auth.authenticate(
          localizedReason: AppPrefs.tr(
            'تأكيد الهوية للمتابعة',
            'Verify identity to continue',
          ),
          options: const AuthenticationOptions(biometricOnly: true),
        );
        if (ok) return true;
      } catch (_) {}
      if (lockType == 'none' || expectedSecret.isEmpty) return false;
    }

    if (!context.mounted) return false;
    final ctrl = TextEditingController();
    final res = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: AppPrefs.textDirection,
        child: AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Text(AppPrefs.tr('تأكيد رمز قفل التطبيق', 'Confirm App Lock')),
          content: TextField(
            controller: ctrl,
            obscureText: true,
            keyboardType: lockType == 'password'
                ? TextInputType.text
                : TextInputType.number,
            decoration: InputDecoration(
              labelText: AppPrefs.tr('أدخل رمز القفل الحالي', 'Enter current lock code'),
              border: const OutlineInputBorder(),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(AppPrefs.tr('إلغاء', 'Cancel')),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppPrefs.pharmaPrimary,
                foregroundColor: Colors.white,
              ),
              onPressed: () {
                if (ctrl.text.trim() == expectedSecret) {
                  Navigator.pop(ctx, true);
                } else {
                  ScaffoldMessenger.of(ctx).showSnackBar(
                    SnackBar(
                      content: Text(AppPrefs.tr('❌ رمز القفل غير صحيح', '❌ Incorrect lock code')),
                      backgroundColor: Colors.redAccent,
                    ),
                  );
                }
              },
              child: Text(AppPrefs.tr('تأكيد', 'Confirm')),
            ),
          ],
        ),
      ),
    );
    return res == true;
  }
}

/// لوحة نقش النمط التفاعلية 3×3 المستدعاة في شاشة الإعدادات (SamsungPatternPad)
/// تُرجع النمط بصيغة '1-2-5-8' كما تتوقعها شاشة الإعدادات (code.split('-').length >= 4)
class SamsungPatternPad extends StatefulWidget {
  final ValueChanged<String> onPatternCompleted;
  final Color? activeColor;
  final double? size;

  const SamsungPatternPad({
    super.key,
    required this.onPatternCompleted,
    this.activeColor,
    this.size,
  });

  @override
  State<SamsungPatternPad> createState() => _SamsungPatternPadState();
}

class _SamsungPatternPadState extends State<SamsungPatternPad> {
  final List<int> _selectedNodes = [];
  Offset? _currentDragPos;

  void _handleTouch(Offset localPos, Size size) {
    final cellW = size.width / 3;
    final cellH = size.height / 3;
    for (int i = 0; i < 9; i++) {
      final row = i ~/ 3;
      final col = i % 3;
      final center = Offset((col + 0.5) * cellW, (row + 0.5) * cellH);
      if ((localPos - center).distance <= cellW * 0.34) {
        final nodeNum = i + 1;
        if (!_selectedNodes.contains(nodeNum)) {
          if (AppPrefs.vibrationEnabled) {
            HapticFeedback.selectionClick();
          }
          _selectedNodes.add(nodeNum);
        }
      }
    }
    setState(() => _currentDragPos = localPos);
  }

  void _finishPattern() {
    if (_selectedNodes.isNotEmpty) {
      final code = _selectedNodes.join('-');
      widget.onPatternCompleted(code);
    }
    setState(() {
      _selectedNodes.clear();
      _currentDragPos = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.activeColor ?? AppPrefs.pharmaPrimary;
    return LayoutBuilder(
      builder: (context, constraints) {
        final side = widget.size ?? constraints.maxWidth.clamp(180.0, 260.0);
        final padSize = Size(side, side);
        return Center(
          child: GestureDetector(
            onPanStart: (d) => _handleTouch(d.localPosition, padSize),
            onPanUpdate: (d) => _handleTouch(d.localPosition, padSize),
            onPanEnd: (_) => _finishPattern(),
            child: CustomPaint(
              size: padSize,
              painter: _PatternGridPainter(
                selectedNodes: List<int>.from(_selectedNodes),
                dragPos: _currentDragPos,
                color: color,
              ),
            ),
          ),
        );
      },
    );
  }
}

class _PatternGridPainter extends CustomPainter {
  final List<int> selectedNodes;
  final Offset? dragPos;
  final Color color;

  _PatternGridPainter({
    required this.selectedNodes,
    required this.dragPos,
    required this.color,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final cellW = size.width / 3;
    final cellH = size.height / 3;

    Offset nodeCenter(int node1Based) {
      final idx = node1Based - 1;
      return Offset(((idx % 3) + 0.5) * cellW, ((idx ~/ 3) + 0.5) * cellH);
    }

    final linePaint = Paint()
      ..color = color.withOpacity(0.75)
      ..strokeWidth = 4.5
      ..strokeCap = StrokeCap.round;

    for (int i = 0; i < selectedNodes.length - 1; i++) {
      canvas.drawLine(
        nodeCenter(selectedNodes[i]),
        nodeCenter(selectedNodes[i + 1]),
        linePaint,
      );
    }
    if (selectedNodes.isNotEmpty && dragPos != null) {
      canvas.drawLine(nodeCenter(selectedNodes.last), dragPos!, linePaint);
    }

    for (int i = 1; i <= 9; i++) {
      final c = nodeCenter(i);
      final active = selectedNodes.contains(i);
      if (active) {
        canvas.drawCircle(c, 18, Paint()..color = color.withOpacity(0.2));
      }
      canvas.drawCircle(
        c,
        active ? 8 : 6,
        Paint()..color = active ? color : Colors.grey.shade400,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _PatternGridPainter oldDelegate) => true;
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // تحميل التفضيلات المحلية السريعة فقط قبل رسم الواجهة
  await AppPrefs.load();

  final prefs = await SharedPreferences.getInstance();
  final bool isLoggedIn = prefs.getBool('is_logged_in') ?? false;
  final String studentId = prefs.getString('student_id') ?? '';
  final String studentName = prefs.getString('student_name') ?? 'مستخدم';
  final String studentGender = prefs.getString('student_gender') ?? 'male';

  // تشغيل الواجهة فوراً دون انتظار الشبكة أو أذونات النظام
  runApp(
    SonaaAlDawaApp(
      isLoggedIn: isLoggedIn,
      studentId: studentId,
      studentName: studentName,
      studentGender: studentGender,
    ),
  );

  // تشغيل تهيئة السحابة والصوت والإشعارات في الخلفية بعد فتح الشاشة
  Future.microtask(() async {
    try {
      await UniversityCloudRouter.initialize()
          .timeout(const Duration(seconds: 6));
    } catch (_) {}
    try {
      await AppSoundEffects.init();
    } catch (_) {}
    try {
      await NotificationService.instance
          .initialize()
          .timeout(const Duration(seconds: 6));
    } catch (_) {}
  });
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
  late bool _loggedIn;
  bool _isLocked = false;

  @override
  void initState() {
    super.initState();
    _loggedIn = widget.isLoggedIn;
    _isLocked = _loggedIn && AppPrefs.hasAnySecurityLock;
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: AppPrefs.settingsNotifier,
      builder: (context, _, __) {
        return MaterialApp(
          debugShowCheckedModeBanner: false,
          title: 'صناع الدواء',
          themeMode: AppPrefs.isDark ? ThemeMode.dark : ThemeMode.light,
          locale: AppPrefs.localeNotifier.value,
          theme: ThemeData(
            useMaterial3: true,
            colorSchemeSeed: AppPrefs.pharmaPrimary,
            brightness: Brightness.light,
            fontFamily: AppPrefs.resolvedFontFamily,
          ),
          darkTheme: ThemeData(
            useMaterial3: true,
            colorSchemeSeed: AppPrefs.pharmaPrimary,
            brightness: Brightness.dark,
            fontFamily: AppPrefs.resolvedFontFamily,
          ),
          builder: (context, child) {
            return MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: TextScaler.linear(AppPrefs.fontScale),
              ),
              child: child ?? const SizedBox.shrink(),
            );
          },
          home: !_loggedIn
              ? OnboardingRegistrationScreen(
                  onCompleted: () {
                    setState(() {
                      _loggedIn = true;
                      _isLocked = false;
                    });
                  },
                )
              : (_isLocked
                  ? AppLockGateScreen(
                      onUnlocked: () => setState(() => _isLocked = false),
                    )
                  : _MainAppNavigatorHost()),
        );
      },
    );
  }
}

class _MainAppNavigatorHost extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return HomeScreen(
      onOpenAdminPanel: () {
        Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const AdminPanelSelectorScreen()),
        );
      },
      onOpenUnifiedAttendance: () async {
        final prefs = await SharedPreferences.getInstance();
        if (!context.mounted) return;
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => UnifiedStudentAttendanceScreen(
              studentId: prefs.getString('student_id') ?? '',
              studentName: prefs.getString('student_name') ?? '',
              studentGender: prefs.getString('student_gender') ?? 'male',
            ),
          ),
        );
      },
      onOpenAdminRadar: () async {
        final prefs = await SharedPreferences.getInstance();
        if (!context.mounted) return;
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => AdminRadarScreen(
              adminName: prefs.getString('student_name') ?? 'المشرف',
              targetSection: prefs.getString('student_gender') ?? 'male',
            ),
          ),
        );
      },
    );
  }
}

class AppLockGateScreen extends StatefulWidget {
  final VoidCallback onUnlocked;

  const AppLockGateScreen({
    super.key,
    required this.onUnlocked,
  });

  @override
  State<AppLockGateScreen> createState() => _AppLockGateScreenState();
}

class _AppLockGateScreenState extends State<AppLockGateScreen> {
  final TextEditingController _pinCtrl = TextEditingController();
  bool _error = false;

  bool get _hasBiometric =>
      AppPrefs.fingerprintEnabled || AppPrefs.faceUnlockEnabled;

  String get _expectedSecret {
    switch (AppPrefs.appLockType) {
      case 'pin':
        return AppPrefs.appPin;
      case 'password':
        return AppPrefs.appPassword;
      case 'pattern':
        return AppPrefs.appPattern;
      default:
        return '';
    }
  }

  @override
  void initState() {
    super.initState();
    if (_hasBiometric) {
      Future.delayed(const Duration(milliseconds: 350), _tryBiometricUnlock);
    }
  }

  @override
  void dispose() {
    _pinCtrl.dispose();
    super.dispose();
  }

  Future<void> _tryBiometricUnlock() async {
    try {
      final auth = LocalAuthentication();
      final didAuth = await auth.authenticate(
        localizedReason: AppPrefs.tr(
          'افتح قفل التطبيق باستخدام البصمة أو الوجه',
          'Unlock app using fingerprint or face',
        ),
        options: const AuthenticationOptions(biometricOnly: true),
      );
      if (didAuth && mounted) {
        widget.onUnlocked();
      }
    } catch (_) {}
  }

  void _verifySecret([String? overrideValue]) {
    final entered = (overrideValue ?? _pinCtrl.text).trim();
    if (entered.isNotEmpty && entered == _expectedSecret) {
      widget.onUnlocked();
    } else {
      setState(() => _error = true);
      if (AppPrefs.vibrationEnabled) {
        HapticFeedback.heavyImpact();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    const primary = AppPrefs.pharmaPrimary;
    final lockType = AppPrefs.appLockType;

    return Directionality(
      textDirection: AppPrefs.textDirection,
      child: Scaffold(
        backgroundColor: const Color(0xFFF3F7F6),
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Container(
                padding: const EdgeInsets.fromLTRB(24, 34, 24, 28),
                decoration: BoxDecoration(
                  color: const Color(0xFFEBF2F0),
                  borderRadius: BorderRadius.circular(28),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.05),
                      blurRadius: 16,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 78,
                      height: 78,
                      decoration: BoxDecoration(
                        color: primary.withOpacity(0.14),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.lock_rounded,
                          color: primary, size: 38),
                    ),
                    const SizedBox(height: 18),
                    Text(
                      AppPrefs.tr('التطبيق مقفل', 'App Locked'),
                      style: const TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w900,
                          color: Colors.black87),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      lockType == 'pattern'
                          ? AppPrefs.tr('ارسم النمط أو استخدم البصمة',
                              'Draw pattern or use biometrics')
                          : AppPrefs.tr(
                              'أدخل رمز المرور (PIN) أو استخدم البصمة',
                              'Enter PIN/Password or use biometrics'),
                      style: const TextStyle(fontSize: 13, color: Colors.grey),
                    ),
                    const SizedBox(height: 24),
                    if (lockType == 'pattern') ...[
                      SamsungPatternPad(
                        size: 230,
                        onPatternCompleted: (code) => _verifySecret(code),
                      ),
                      if (_error) ...[
                        const SizedBox(height: 8),
                        const Text(
                          'النمط غير صحيح، حاول مجدداً',
                          style: TextStyle(
                              color: Colors.redAccent,
                              fontWeight: FontWeight.bold,
                              fontSize: 12.5),
                        ),
                      ],
                    ] else if (lockType == 'pin' || lockType == 'password') ...[
                      TextField(
                        controller: _pinCtrl,
                        obscureText: true,
                        textAlign: TextAlign.center,
                        keyboardType: lockType == 'password'
                            ? TextInputType.text
                            : TextInputType.number,
                        onChanged: (_) {
                          if (_error) setState(() => _error = false);
                        },
                        onSubmitted: (_) => _verifySecret(),
                        style: const TextStyle(
                            fontSize: 22,
                            letterSpacing: 6,
                            fontWeight: FontWeight.bold),
                        decoration: InputDecoration(
                          hintText: '••••',
                          filled: true,
                          fillColor: const Color(0xFFDDE5E3),
                          errorText: _error
                              ? 'رمز المرور غير صحيح، حاول مجدداً'
                              : null,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(16),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                      const SizedBox(height: 20),
                      SizedBox(
                        width: double.infinity,
                        height: 52,
                        child: ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: primary,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(26),
                            ),
                          ),
                          onPressed: _verifySecret,
                          child: Text(
                            AppPrefs.tr('فتح القفل', 'Unlock'),
                            style: const TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 16),
                          ),
                        ),
                      ),
                    ],
                    if (_hasBiometric) ...[
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        height: 50,
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            side: const BorderSide(color: primary, width: 1.5),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(25),
                            ),
                          ),
                          icon: const Icon(Icons.fingerprint_rounded,
                              color: primary),
                          label: Text(
                            AppPrefs.tr('فتح بالبصمة', 'Unlock with Biometrics'),
                            style: const TextStyle(
                                color: primary,
                                fontWeight: FontWeight.bold,
                                fontSize: 15),
                          ),
                          onPressed: _tryBiometricUnlock,
                        ),
                      ),
                    ],
                    const SizedBox(height: 18),
                    TextButton(
                      onPressed: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => ForgotLockPasswordOnlineScreen(
                              onResetCompleted: widget.onUnlocked,
                            ),
                          ),
                        );
                      },
                      child: Text(
                        AppPrefs.tr('نسيت رمز المرور؟', 'Forgot Passcode?'),
                        style: const TextStyle(
                            color: primary,
                            fontWeight: FontWeight.bold,
                            fontSize: 13.5),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class ForgotLockPasswordOnlineScreen extends StatefulWidget {
  final VoidCallback onResetCompleted;
  const ForgotLockPasswordOnlineScreen({
    super.key,
    required this.onResetCompleted,
  });

  @override
  State<ForgotLockPasswordOnlineScreen> createState() =>
      _ForgotLockPasswordOnlineScreenState();
}

class _ForgotLockPasswordOnlineScreenState
    extends State<ForgotLockPasswordOnlineScreen> {
  int _phase = 0;
  bool _busy = false;
  String _generatedOtp = '';
  String _verifiedStudentId = '';

  final TextEditingController _studentIdCtrl = TextEditingController();
  final TextEditingController _otpCtrl = TextEditingController();
  final TextEditingController _newSecretCtrl = TextEditingController();
  String _newLockType = 'pin';

  @override
  void dispose() {
    _studentIdCtrl.dispose();
    _otpCtrl.dispose();
    _newSecretCtrl.dispose();
    super.dispose();
  }

  Future<void> _sendVerificationOtpOnline() async {
    final inputId = _studentIdCtrl.text.trim();
    if (inputId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('يرجى إدخال رقم قيدك الجامعي'),
          backgroundColor: Colors.redAccent,
        ),
      );
      return;
    }

    setState(() => _busy = true);

    try {
      final prefs = await SharedPreferences.getInstance();
      final savedId = prefs.getString('student_id') ?? '';

      final row = await UniversityCloudRouter.masterClient
          .from('students')
          .select('student_id, full_name')
          .eq('student_id', inputId)
          .maybeSingle()
          .timeout(const Duration(seconds: 8));

      if (row == null || (savedId.isNotEmpty && savedId != inputId)) {
        if (mounted) {
          setState(() => _busy = false);
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                  '❌ رقم القيد المدخل لا يطابق صاحب هذا الحساب المسجل على الهاتف.'),
              backgroundColor: Colors.redAccent,
            ),
          );
        }
        return;
      }

      final otp = (100000 + Random().nextInt(900000)).toString();
      _generatedOtp = otp;
      _verifiedStudentId = inputId;

      await NotificationService.sendPushNotification(
        title: '🔐 رمز استعادة قفل التطبيق',
        body:
            'رمز التحقق الخاص بحسابك الجامعي ($inputId) هو: $otp — لا تشاركه مع أحد.',
        targetStudentId: inputId,
        category: 'security',
        data: {'otp': otp, 'student_id': inputId},
      );

      await NotificationService.instance.showInstantNotification(
        title: '🔐 رمز استعادة قفل التطبيق',
        body: 'رمز التحقق الخاص بك هو: $otp',
      );

      if (mounted) {
        setState(() {
          _busy = false;
          _phase = 1;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _busy = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
                '⚠️ تتطلب عملية استعادة الرمز اتصالاً نشطاً بالإنترنت.'),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
    }
  }

  void _verifyOtpCode() {
    if (_otpCtrl.text.trim() == _generatedOtp && _generatedOtp.isNotEmpty) {
      setState(() => _phase = 2);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('❌ كود التأكيد غير صحيح، راجع إشعارات التطبيق'),
          backgroundColor: Colors.redAccent,
        ),
      );
    }
  }

  Future<void> _saveNewLockAndEnter() async {
    final newSec = _newSecretCtrl.text.trim();
    if (_newLockType != 'none' && newSec.length < 4) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('يرجى إدخال رمز جديد مكون من 4 خانات على الأقل'),
          backgroundColor: Colors.redAccent,
        ),
      );
      return;
    }

    await AppPrefs.setAppLockConfig(
      lockType: _newLockType,
      pin: _newLockType == 'pin' ? newSec : '',
      password: _newLockType == 'password' ? newSec : '',
      pattern: _newLockType == 'pattern' ? newSec : '',
      fingerprint: _newLockType == 'none' ? false : null,
      faceUnlock: _newLockType == 'none' ? false : null,
    );

    if (mounted) {
      Navigator.pop(context);
      widget.onResetCompleted();
    }
  }

  @override
  Widget build(BuildContext context) {
    const primary = AppPrefs.pharmaPrimary;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: const Color(0xFFF3F7F6),
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          title: const Text(
            'استعادة رمز القفل (أونلاين)',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
          ),
        ),
        body: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            if (_phase == 0) ...[
              const SizedBox(height: 16),
              Center(
                child: Container(
                  width: 82,
                  height: 82,
                  decoration: BoxDecoration(
                    color: primary.withOpacity(0.14),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.verified_user_rounded,
                      color: primary, size: 42),
                ),
              ),
              const SizedBox(height: 18),
              const Text(
                'أدخل رقم قيدك الجامعي',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 21, fontWeight: FontWeight.w900),
              ),
              const SizedBox(height: 8),
              const Text(
                'سيرسل التطبيق كود تأكيد عبر الإشعارات العامة للتحقق من ملكيتك لهذا الحساب.',
                textAlign: TextAlign.center,
                style:
                    TextStyle(fontSize: 13.5, color: Colors.grey, height: 1.5),
              ),
              const SizedBox(height: 26),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: primary, width: 1.5),
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: primary.withOpacity(0.12),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Text(
                        'SU • رقم القيد',
                        style: TextStyle(
                            color: primary,
                            fontWeight: FontWeight.bold,
                            fontSize: 12.5),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: _studentIdCtrl,
                        keyboardType: TextInputType.number,
                        textAlign: TextAlign.left,
                        style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 2),
                        decoration: const InputDecoration(
                          hintText: '27094070',
                          border: InputBorder.none,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              SizedBox(
                height: 52,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: primary,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(26)),
                  ),
                  onPressed: _busy ? null : _sendVerificationOtpOnline,
                  child: _busy
                      ? const CircularProgressIndicator(color: Colors.white)
                      : const Text(
                          'إرسال كود التأكيد',
                          style: TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 16),
                        ),
                ),
              ),
            ] else if (_phase == 1) ...[
              const SizedBox(height: 20),
              const Icon(Icons.notifications_active_rounded,
                  color: primary, size: 54),
              const SizedBox(height: 16),
              Text(
                'تم إرسال كود التأكيد لحساب $_verifiedStudentId',
                textAlign: TextAlign.center,
                style:
                    const TextStyle(fontSize: 19, fontWeight: FontWeight.w900),
              ),
              const SizedBox(height: 6),
              const Text(
                'افتح إشعارات التطبيق في أعلى الشاشة وأدخل الكود المكون من 6 أرقام',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: Colors.grey),
              ),
              const SizedBox(height: 24),
              TextField(
                controller: _otpCtrl,
                keyboardType: TextInputType.number,
                maxLength: 6,
                textAlign: TextAlign.center,
                style: const TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 8),
                decoration: InputDecoration(
                  hintText: '------',
                  filled: true,
                  fillColor: Colors.white,
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16)),
                ),
              ),
              const SizedBox(height: 18),
              SizedBox(
                height: 52,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: primary,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(26)),
                  ),
                  onPressed: _verifyOtpCode,
                  child: const Text(
                    'تأكيد الكود والمتابعة',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                  ),
                ),
              ),
            ] else ...[
              const SizedBox(height: 16),
              const Text(
                'إعدادات القفل والحماية — تعيين رمز جديد',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900),
              ),
              const SizedBox(height: 18),
              DropdownButtonFormField<String>(
                value: _newLockType,
                decoration: InputDecoration(
                  labelText: 'وسيلة القفل الجديدة',
                  filled: true,
                  fillColor: Colors.white,
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14)),
                ),
                items: const [
                  DropdownMenuItem(value: 'pin', child: Text('رمز PIN رقمي')),
                  DropdownMenuItem(value: 'password', child: Text('كلمة مرور')),
                  DropdownMenuItem(
                      value: 'pattern', child: Text('نقش نمط (Pattern)')),
                  DropdownMenuItem(
                      value: 'none', child: Text('إلغاء القفل (بدون قفل)')),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _newLockType = v);
                },
              ),
              if (_newLockType == 'pattern') ...[
                const SizedBox(height: 14),
                SamsungPatternPad(
                  size: 220,
                  onPatternCompleted: (code) {
                    setState(() => _newSecretCtrl.text = code);
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('✅ تم التقاط النمط الجديد')),
                    );
                  },
                ),
              ] else if (_newLockType != 'none') ...[
                const SizedBox(height: 14),
                TextField(
                  controller: _newSecretCtrl,
                  obscureText: true,
                  keyboardType: _newLockType == 'password'
                      ? TextInputType.text
                      : TextInputType.number,
                  decoration: InputDecoration(
                    labelText: 'أدخل كلمة المرور / الرمز الجديد',
                    filled: true,
                    fillColor: Colors.white,
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14)),
                  ),
                ),
              ],
              const SizedBox(height: 24),
              SizedBox(
                height: 52,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: primary,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(26)),
                  ),
                  onPressed: _saveNewLockAndEnter,
                  child: const Text(
                    'حفظ الرمز الجديد والدخول للتطبيق',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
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
