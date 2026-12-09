import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../app_prefs.dart';
import '../main.dart';

class OnboardingRegistrationScreen extends StatefulWidget {
  final VoidCallback onCompleted;

  const OnboardingRegistrationScreen({
    super.key,
    required this.onCompleted,
  });

  @override
  State<OnboardingRegistrationScreen> createState() =>
      _OnboardingRegistrationScreenState();
}

class _OnboardingRegistrationScreenState
    extends State<OnboardingRegistrationScreen> {
  final PageController _introPageController = PageController();
  int _currentPhaseStep = 0;
  int _introSlideIndex = 0;

  bool _acceptedTerms = false;

  final TextEditingController _fullNameController = TextEditingController();
  final TextEditingController _studentIdController = TextEditingController();
  bool _isVerifying = false;
  String? _authErrorMessage;
  bool _isDeviceLockedError = false;
  Map? _matchedStudent;

  final TextEditingController _uniEmailPrefixController = TextEditingController();

  // Samsung OneUI Screen Lock & Biometrics State
  String _selectedLockType = 'none'; // 'none' | 'pin' | 'password' | 'pattern'
  String _configuredPin = '';
  String _configuredPassword = '';
  String _configuredPattern = '';
  bool _faceEnabled = false;
  bool _fingerprintEnabled = false;

  // Quick Setup State
  bool _isDarkMode = false;
  String _selectedLanguage = 'ar';
  String _selectedPracticalGroup = 'A';

  String _customAboutBio =
      'بُني هذا التطبيق بجهود متواصلة وساعات طويلة من العمل والحرص ليكون عوناً حقيقياً لكم في مسيرتكم الدراسية في دفعة 39 صيدلة (صناع الدواء)، ولتسهيل الوصول إلى المحاضرات والجداول والتكاليف والتحضير والمراجعة في كل وقت.\nلا تنسونا من الدعاء بارك الله فيكم.';

  List<Map<String, dynamic>> get _esIntroSlides => [
        {
          'icon': Icons.medication_liquid_rounded,
          'title': AppPrefs.tr(
            'مرحباً بك في تطبيق صناع الدواء',
            'Welcome to Sonaa Al-Dawa',
          ),
          'desc': AppPrefs.tr(
            'منصتك الجامعية الشاملة لدفعة 39 صيدلة (صناع الدواء): المحاضرات، الجداول، التكاليف، وبنك الأسئلة في مكان واحد.',
            'Your all-in-one academic platform for Pharmacy Batch 39: Lectures, schedules, assignments, and question banks in one place.',
          ),
        },
        {
          'icon': Icons.bluetooth_searching_rounded,
          'title': AppPrefs.tr(
            'تحضير ذكي بدون إنترنت 100%',
            '100% Offline Smart Attendance',
          ),
          'desc': AppPrefs.tr(
            'تحضير فوري داخل القاعة عبر الرادار، الباركود، والكود المتغير مع حفظ كامل للبيانات دون الحاجة للإنترنت.',
            'Instant in-hall check-in via Radar, QR code, and dynamic PIN with full offline storage.',
          ),
        },
        {
          'icon': Icons.inventory_2_rounded,
          'title': AppPrefs.tr(
            'أرشفة المستويات والعمل الأوفلاين',
            'Level Archiving & Offline Mode',
          ),
          'desc': AppPrefs.tr(
            'حمّل ملفاتك ومراجعك وصدّر أرشيف مستواك الدراسي كاملاً لتبقى موادك متاحة دائماً في كل الأعوام.',
            'Download your files and export complete academic level archives to keep materials accessible anytime.',
          ),
        },
      ];

  @override
  void initState() {
    super.initState();
    _isDarkMode = AppPrefs.isDark;
    _selectedLanguage = AppPrefs.isEnglish ? 'en' : 'ar';
    _loadDynamicBio();
  }

  Future<void> _loadDynamicBio() async {
    try {
      final row = await Supabase.instance.client
          .from('app_settings')
          .select('value')
          .eq('key', 'login_about_info')
          .maybeSingle();
      final val = (row?['value'] ?? '').toString().trim();
      if (val.isNotEmpty && mounted) {
        try {
          final parsed = jsonDecode(val);
          if (parsed is Map && (parsed['bio'] ?? '').toString().isNotEmpty) {
            setState(() => _customAboutBio = parsed['bio'].toString());
          }
        } catch (_) {
          setState(() => _customAboutBio = val);
        }
      }
    } catch (_) {}
  }

  String _normalizeArabicName(String input) {
    return input
        .trim()
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAll(RegExp(r'[أإآ]'), 'ا')
        .replaceAll('ة', 'ه')
        .replaceAll('ى', 'ي');
  }

  String _getStudentName(Map? student) {
    if (student == null) return '';
    return (student['full_name'] ?? student['name'] ?? '').toString().trim();
  }

  Future<void> _onToggleTermsAndPermissions(bool? value) async {
    if (value != true) {
      setState(() => _acceptedTerms = false);
      return;
    }

    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      isDismissible: false,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (ctx) => Directionality(
        textDirection: AppPrefs.textDirection,
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(Icons.verified_user_rounded,
                      color: AppPrefs.pharmaPrimary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      AppPrefs.tr(
                        'الأذونات المطلوبة للتطبيق',
                        'Required App Permissions',
                      ),
                      style: const TextStyle(
                          fontSize: 18, fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                AppPrefs.tr(
                  'لضمان عمل جميع ميزات تطبيق صناع الدواء بكفاءة (بما في ذلك الإشعارات في الخلفية)، سيطلب التطبيق الأذونات التالية:',
                  'To ensure all features of Sonaa Al-Dawa work properly (including background notifications), the app requests:',
                ),
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 12),
              _PermissionRow(
                icon: Icons.folder_rounded,
                title: AppPrefs.tr('التخزين والملفات', 'Storage & Files'),
                subtitle: AppPrefs.tr(
                  'لحفظ المحاضرات، عارض PDF/Word/PPTX، وأرشيف المستويات.',
                  'To save lectures, document viewer files, and level archives.',
                ),
              ),
              _PermissionRow(
                icon: Icons.bluetooth_connected_rounded,
                title: AppPrefs.tr(
                  'البلوتوث والأجهزة القريبة والموقع',
                  'Bluetooth, Nearby Devices & Location',
                ),
                subtitle: AppPrefs.tr(
                  'لتشغيل رادار التحضير الأوفلاين داخل القاعة.',
                  'To run the offline attendance radar inside classrooms.',
                ),
              ),
              _PermissionRow(
                icon: Icons.notifications_active_rounded,
                title: AppPrefs.tr(
                  'الإشعارات والتنبيهات في الخلفية',
                  'Notifications & Background Alerts',
                ),
                subtitle: AppPrefs.tr(
                  'لتنبيهك قبل المحاضرات وعند بدء التحضير والأذكار حتى والتطبيق مغلق.',
                  'To alert you for lectures, attendance, and dhikr even when the app is closed.',
                ),
              ),
              _PermissionRow(
                icon: Icons.qr_code_scanner_rounded,
                title: AppPrefs.tr('الكاميرا (عند الحاجة)', 'Camera (On Demand)'),
                subtitle: AppPrefs.tr(
                  'لمسح باركود التحضير السريع QR.',
                  'For scanning attendance QR codes.',
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14)),
                      ),
                      child: Text(AppPrefs.tr('إلغاء', 'Cancel')),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppPrefs.pharmaPrimary,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14)),
                      ),
                      child: Text(
                          AppPrefs.tr('السماح والمتابعة', 'Allow & Continue')),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );

    if (confirmed == true) {
      await [
        Permission.notification,
        Permission.bluetoothScan,
        Permission.bluetoothAdvertise,
        Permission.bluetoothConnect,
        Permission.locationWhenInUse,
        Permission.storage,
      ].request();

      setState(() => _acceptedTerms = true);
    }
  }

  Future<void> _verifyUniversityIdentity() async {
    final fullName = _fullNameController.text.trim();
    final studentId = _studentIdController.text.trim();

    if (fullName.isEmpty || studentId.isEmpty) {
      setState(() {
        _authErrorMessage = AppPrefs.tr(
          'يرجى إدخال الاسم الكامل كما في البطاقة الجامعية ورقم القيد.',
          'Please enter your full name as on your university ID and your student ID.',
        );
        _isDeviceLockedError = false;
      });
      return;
    }

    setState(() {
      _isVerifying = true;
      _authErrorMessage = null;
      _isDeviceLockedError = false;
    });

    try {
      final prefs = await SharedPreferences.getInstance();
      final currentDeviceId = prefs.getString('local_device_uuid') ??
          'DEV_${DateTime.now().millisecondsSinceEpoch}';
      await prefs.setString('local_device_uuid', currentDeviceId);

      final response = await Supabase.instance.client
          .from('students')
          .select()
          .eq('student_id', studentId)
          .maybeSingle();

      if (response == null) {
        setState(() {
          _isVerifying = false;
          _authErrorMessage = AppPrefs.tr(
            'رقم القيد غير مسجل في قاعدة بيانات دفعة 39 (صناع الدواء).',
            'Student ID is not registered in Batch 39 (Sonaa Al-Dawa) database.',
          );
        });
        return;
      }

      final dbName = _getStudentName(response);
      if (_normalizeArabicName(dbName) != _normalizeArabicName(fullName)) {
        setState(() {
          _isVerifying = false;
          _authErrorMessage = AppPrefs.tr(
            'الاسم الكامل المدخل لا يطابق الاسم المسجل في البطاقة الجامعية لهذا الرقم ($dbName).',
            'Entered full name does not match the registered name for this ID ($dbName).',
          );
        });
        return;
      }

      final lockedDeviceId = (response['device_id'] ?? '').toString().trim();
      if (lockedDeviceId.isNotEmpty && lockedDeviceId != currentDeviceId) {
        setState(() {
          _isVerifying = false;
          _isDeviceLockedError = true;
          _matchedStudent = response;
          _authErrorMessage = AppPrefs.tr(
            'هذا الحساب مرتبط بجهاز آخر مسبقاً. إذا قمت بتغيير هاتفك أو مسح بيانات التطبيق، أرسل طلب فك ارتباط لإدارة VIP.',
            'This account is already linked to another device. If you changed your phone, send an unlink request to VIP Admin.',
          );
        });
        return;
      }

      setState(() {
        _isVerifying = false;
        _matchedStudent = response;
        _uniEmailPrefixController.text = studentId;
        _currentPhaseStep = 2;
      });
    } on PostgrestException catch (e) {
      setState(() {
        _isVerifying = false;
        _authErrorMessage =
            '${AppPrefs.tr('خطأ من قاعدة البيانات:', 'Database error:')} ${e.message}';
      });
    } catch (e) {
      setState(() {
        _isVerifying = false;
        _authErrorMessage = AppPrefs.tr(
          'تعذر الاتصال بالخادم للتحقق من الهوية. تأكد من اتصالك بالإنترنت أو جرّب تبديل الشبكة.\n($e)',
          'Unable to reach server for verification. Check your internet connection.\n($e)',
        );
      });
    }
  }

  Future<void> _sendUnlockRequestToVip() async {
    if (_matchedStudent == null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final currentDeviceId = prefs.getString('local_device_uuid') ?? 'UNKNOWN';
      await Supabase.instance.client.from('device_unlock_requests').insert({
        'student_id': _matchedStudent!['student_id'],
        'student_name': _getStudentName(_matchedStudent),
        'old_device_id': _matchedStudent!['device_id'],
        'new_device_id': currentDeviceId,
        'status': 'pending',
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            AppPrefs.tr(
              '✅ تم إرسال طلب فك ارتباط الجهاز إلى إدارة VIP بنجاح. سيتم مراجعته قريباً.',
              '✅ Device unlink request sent to VIP Admin successfully.',
            ),
          ),
          backgroundColor: Colors.green,
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            AppPrefs.tr(
              'تعذر إرسال الطلب حالياً، حاول مرة أخرى.',
              'Could not send request right now, please try again.',
            ),
          ),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  Future<void> _confirmAccountOwnership() async {
    final studentName = _getStudentName(_matchedStudent);
    final isOwner = await showModalBottomSheet<bool>(
      context: context,
      isDismissible: false,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (ctx) => Directionality(
        textDirection: AppPrefs.textDirection,
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(Icons.verified_user_rounded,
                      color: AppPrefs.pharmaPrimary, size: 26),
                  const SizedBox(width: 10),
                  Text(
                    AppPrefs.tr(
                        'تأكيد ملكية الحساب', 'Confirm Account Ownership'),
                    style: const TextStyle(
                        fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                AppPrefs.tr(
                  'هل أنت متأكد أن هذا الحساب ($studentName) يعود لك؟ سيتم ربط الحساب بهذا الجهاز بشكل دائم.',
                  'Are you sure this account ($studentName) belongs to you? It will be permanently linked to this device.',
                ),
                style: const TextStyle(fontSize: 14, height: 1.5),
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.red,
                        side: const BorderSide(color: Colors.red),
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14)),
                      ),
                      child: Text(AppPrefs.tr('لست أنا', 'Not Me')),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppPrefs.pharmaPrimary,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14)),
                      ),
                      child: Text(AppPrefs.tr('متابعة', 'Continue'),
                          style: const TextStyle(fontWeight: FontWeight.bold)),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );

    if (isOwner == true) {
      setState(() => _currentPhaseStep = 3);
    } else if (isOwner == false) {
      setState(() {
        _matchedStudent = null;
        _currentPhaseStep = 1;
      });
    }
  }

  void _showRedErrorBar(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            const Icon(Icons.error_outline_rounded, color: Colors.white),
            const SizedBox(width: 8),
            Expanded(
              child: Text(msg,
                  style: const TextStyle(
                      color: Colors.white, fontWeight: FontWeight.bold)),
            ),
          ],
        ),
        backgroundColor: Colors.red.shade700,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    );
  }

  /// تفعيل بصمة الإصبع أو بصمة الوجه بنمط سامسونج OneUI مع إظهار شريط أحمر إذا لم تكن مفعّلة في الهاتف
  Future<void> _toggleSamsungBiometric({
    required bool isFace,
    required bool enable,
  }) async {
    if (!enable) {
      setState(() {
        if (isFace) {
          _faceEnabled = false;
        } else {
          _fingerprintEnabled = false;
        }
      });
      return;
    }

    final auth = LocalAuthentication();
    try {
      final bool canCheck = await auth.canCheckBiometrics;
      final bool isSupported = await auth.isDeviceSupported();
      final List<BiometricType> available = await auth.getAvailableBiometrics();

      if ((!canCheck && !isSupported) || available.isEmpty) {
        _showRedErrorBar(
          isFace
              ? AppPrefs.tr(
                  'يرجى تفعيل بصمة الوجه من إعدادات الهاتف أولاً.',
                  'Please enable Face recognition in phone settings first.',
                )
              : AppPrefs.tr(
                  'يرجى تفعيل بصمة الإصبع من إعدادات الهاتف أولاً.',
                  'Please enable Fingerprints in phone settings first.',
                ),
        );
        return;
      }

      if (isFace &&
          !available.contains(BiometricType.face) &&
          !available.contains(BiometricType.weak) &&
          !available.contains(BiometricType.strong)) {
        _showRedErrorBar(
          AppPrefs.tr(
            'يرجى تفعيل بصمة الوجه من إعدادات الهاتف أولاً.',
            'Please enable Face recognition in phone settings first.',
          ),
        );
        return;
      }

      if (!isFace &&
          !available.contains(BiometricType.fingerprint) &&
          !available.contains(BiometricType.strong) &&
          !available.contains(BiometricType.weak)) {
        _showRedErrorBar(
          AppPrefs.tr(
            'يرجى تفعيل بصمة الإصبع من إعدادات الهاتف أولاً.',
            'Please enable Fingerprints in phone settings first.',
          ),
        );
        return;
      }

      final bool verified = await auth.authenticate(
        localizedReason: isFace
            ? AppPrefs.tr(
                'تحقق ببصمة الوجه لتفعيل الدخول السريع',
                'Verify Face recognition to enable quick unlock',
              )
            : AppPrefs.tr(
                'المس مستشعر البصمة لتفعيل قفل بصمة الإصبع',
                'Touch fingerprint sensor to enable fingerprint unlock',
              ),
        options: const AuthenticationOptions(
          stickyAuth: true,
          biometricOnly: true,
        ),
      );

      if (mounted) {
        if (verified) {
          setState(() {
            if (isFace) {
              _faceEnabled = true;
            } else {
              _fingerprintEnabled = true;
            }
          });
        } else {
          _showRedErrorBar(
            isFace
                ? AppPrefs.tr(
                    'تعذر التحقق من بصمة الوجه، تأكد من تفعيلها في الهاتف أولاً.',
                    'Face verification failed; ensure Face unlock is enabled on phone.',
                  )
                : AppPrefs.tr(
                    'تعذر التحقق من بصمة الإصبع، تأكد من تفعيلها في الهاتف أولاً.',
                    'Fingerprint verification failed; ensure Fingerprints are enabled on phone.',
                  ),
          );
        }
      }
    } catch (_) {
      _showRedErrorBar(
        isFace
            ? AppPrefs.tr(
                'يرجى تفعيل بصمة الوجه من إعدادات الهاتف أولاً.',
                'Please enable Face recognition in phone settings first.',
              )
            : AppPrefs.tr(
                'يرجى تفعيل بصمة الإصبع من إعدادات الهاتف أولاً.',
                'Please enable Fingerprints in phone settings first.',
              ),
      );
    }
  }

  /// شاشة رسم نمط سامسونج التفاعلية بالسحب
  Future<void> _openSamsungPatternSetupSheet() async {
    String? errMsg;
    final result = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => Directionality(
          textDirection: AppPrefs.textDirection,
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 40,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: BoxDecoration(
                      color: Colors.grey.shade300,
                      borderRadius: BorderRadius.circular(4)),
                ),
                const Icon(Icons.pattern_rounded,
                    size: 36, color: AppPrefs.pharmaPrimary),
                const SizedBox(height: 8),
                Text(
                  AppPrefs.tr('ارسم نمطاً لفتح التطبيق', 'Draw an Unlock Pattern'),
                  style: const TextStyle(
                      fontSize: 18, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 6),
                Text(
                  errMsg ??
                      AppPrefs.tr(
                        'اسحب إصبعك لتوصيل 4 نقاط على الأقل',
                        'Drag your finger to connect at least 4 dots',
                      ),
                  style: TextStyle(
                    fontSize: 13,
                    color: errMsg != null ? Colors.red : AppPrefs.pharmaPrimary,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 16),
                SamsungPatternPad(
                  size: 245,
                  onPatternCompleted: (code) {
                    final count = code.split('-').length;
                    if (count < 4) {
                      setSheet(() {
                        errMsg = AppPrefs.tr(
                          'يجب توصيل 4 نقاط على الأقل، أعد الرسم',
                          'Connect at least 4 dots, draw again',
                        );
                      });
                    } else {
                      Navigator.pop(ctx, code);
                    }
                  },
                ),
                const SizedBox(height: 12),
              ],
            ),
          ),
        ),
      ),
    );

    if (result != null && result.isNotEmpty && mounted) {
      setState(() {
        _configuredPattern = result;
        _selectedLockType = 'pattern';
      });
    }
  }

  Future<void> _openSamsungPinSetupSheet() async {
    final pinCtrl = TextEditingController(text: _configuredPin);
    String? err;
    final result = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => Directionality(
          textDirection: AppPrefs.textDirection,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
                24, 24, 24, MediaQuery.of(ctx).viewInsets.bottom + 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Icon(Icons.pin_rounded,
                    size: 36, color: AppPrefs.pharmaPrimary),
                const SizedBox(height: 8),
                Text(
                  AppPrefs.tr('تعيين رمز PIN رقمي', 'Set Numeric PIN'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      fontSize: 18, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 6),
                Text(
                  AppPrefs.tr('أدخل رمزاً مكوناً من 4 إلى 6 أرقام',
                      'Enter a 4 to 6 digit numeric PIN'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 13, color: Colors.grey),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: pinCtrl,
                  keyboardType: TextInputType.number,
                  obscureText: true,
                  autofocus: true,
                  maxLength: 6,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      fontSize: 22,
                      letterSpacing: 8,
                      fontWeight: FontWeight.bold),
                  decoration: InputDecoration(
                    hintText: '••••',
                    errorText: err,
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
                    final v = pinCtrl.text.trim();
                    if (v.length < 4) {
                      setSheet(() => err = AppPrefs.tr(
                          'يجب إدخال 4 أرقام على الأقل',
                          'Enter at least 4 digits'));
                    } else {
                      Navigator.pop(ctx, v);
                    }
                  },
                  child: Text(AppPrefs.tr('حفظ رمز PIN', 'Save PIN'),
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    if (result != null && result.isNotEmpty && mounted) {
      setState(() {
        _configuredPin = result;
        _selectedLockType = 'pin';
      });
    }
  }

  Future<void> _openSamsungPasswordSetupSheet() async {
    final passCtrl = TextEditingController(text: _configuredPassword);
    String? err;
    final result = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => Directionality(
          textDirection: AppPrefs.textDirection,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
                24, 24, 24, MediaQuery.of(ctx).viewInsets.bottom + 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Icon(Icons.password_rounded,
                    size: 36, color: AppPrefs.pharmaPrimary),
                const SizedBox(height: 8),
                Text(
                  AppPrefs.tr('تعيين كلمة مرور مخصصة', 'Set Custom Password'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      fontSize: 18, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 6),
                Text(
                  AppPrefs.tr('اكتب كلمة مرور مكونة من 4 أحرف أو أرقام على الأقل',
                      'Enter at least 4 characters or digits'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 13, color: Colors.grey),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: passCtrl,
                  obscureText: true,
                  autofocus: true,
                  decoration: InputDecoration(
                    labelText:
                        AppPrefs.tr('كلمة المرور الجديدة', 'New Password'),
                    errorText: err,
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14)),
                  ),
                ),
                const SizedBox(height: 14),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppPrefs.pharmaPrimary,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14)),
                  ),
                  onPressed: () {
                    final v = passCtrl.text.trim();
                    if (v.length < 4) {
                      setSheet(() => err = AppPrefs.tr(
                          'يجب إدخال 4 أحرف على الأقل',
                          'Enter at least 4 characters'));
                    } else {
                      Navigator.pop(ctx, v);
                    }
                  },
                  child: Text(
                      AppPrefs.tr('حفظ كلمة المرور', 'Save Password'),
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    if (result != null && result.isNotEmpty && mounted) {
      setState(() {
        _configuredPassword = result;
        _selectedLockType = 'password';
      });
    }
  }

  Future<void> _proceedFromSecurityStep() async {
    if (_selectedLockType == 'pattern' && _configuredPattern.length < 4) {
      await _openSamsungPatternSetupSheet();
      if (_configuredPattern.length < 4) return;
    }
    if (_selectedLockType == 'pin' && _configuredPin.length < 4) {
      await _openSamsungPinSetupSheet();
      if (_configuredPin.length < 4) return;
    }
    if (_selectedLockType == 'password' && _configuredPassword.length < 4) {
      await _openSamsungPasswordSetupSheet();
      if (_configuredPassword.length < 4) return;
    }
    setState(() => _currentPhaseStep = 4);
  }

  Future<void> _finalizeRegistration() async {
    if (_matchedStudent == null) return;
    setState(() => _isVerifying = true);

    final prefs = await SharedPreferences.getInstance();
    final deviceId = prefs.getString('local_device_uuid') ??
        'DEV_${DateTime.now().millisecondsSinceEpoch}';
    final prefix = _uniEmailPrefixController.text.trim();
    final fullUniEmail = prefix.isNotEmpty ? '$prefix@su.edu.ye' : '';
    final studentName = _getStudentName(_matchedStudent);

    try {
      await Supabase.instance.client.from('students').update({
        'device_id': deviceId,
        'university_email': fullUniEmail,
        'practical_group': _selectedPracticalGroup,
        'last_login_at': DateTime.now().toIso8601String(),
      }).eq('student_id', _matchedStudent!['student_id']);
    } catch (_) {}

    await prefs.setBool('is_logged_in', true);
    await prefs.setString(
        'student_id', _matchedStudent!['student_id'].toString());
    await prefs.setString('student_name', studentName);
    await prefs.setString(
        'student_gender', (_matchedStudent!['gender'] ?? 'male').toString());
    await prefs.setBool('is_admin', _matchedStudent!['is_admin'] == true);
    await prefs.setBool(
        'is_vip_admin', _matchedStudent!['is_vip_admin'] == true);
    await prefs.setString('university_email', fullUniEmail);
    await prefs.setString('practical_group', _selectedPracticalGroup);

    await AppPrefs.setThemePreset(_isDarkMode ? 'dark' : 'light');
    await AppPrefs.setLang(_selectedLanguage);

    await AppPrefs.setAppLockConfig(
      lockType: _selectedLockType,
      pin: _selectedLockType == 'pin' ? _configuredPin : '',
      pattern: _selectedLockType == 'pattern' ? _configuredPattern : '',
      password: _selectedLockType == 'password' ? _configuredPassword : '',
      fingerprint: _fingerprintEnabled,
      faceUnlock: _faceEnabled,
    );

    setState(() => _isVerifying = false);
    widget.onCompleted();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: AppPrefs.settingsNotifier,
      builder: (context, _, __) {
        return Directionality(
          textDirection: AppPrefs.textDirection,
          child: Scaffold(
            body: SafeArea(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 300),
                child: _buildCurrentStep(),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildCurrentStep() {
    switch (_currentPhaseStep) {
      case 0:
        return _buildEsExplorerWelcomeStep();
      case 1:
        return _buildGooglePlayIdentityStep();
      case 2:
        return _buildProfileCardStep();
      case 3:
        return _buildSecurityLockSetupStep();
      case 4:
      default:
        return _buildQuickSetupStep();
    }
  }

  Widget _buildEsExplorerWelcomeStep() {
    final slides = _esIntroSlides;
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFE0F2F1), Color(0xFFF4F8F7)],
        ),
      ),
      padding: const EdgeInsets.all(20),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              ActionChip(
                avatar: const Icon(Icons.language_rounded, size: 18),
                label: Text(AppPrefs.isEnglish ? 'العربية' : 'English'),
                onPressed: () {
                  final next = AppPrefs.isEnglish ? 'ar' : 'en';
                  _selectedLanguage = next;
                  AppPrefs.setLang(next);
                },
              ),
            ],
          ),
          Expanded(
            flex: 5,
            child: PageView.builder(
              controller: _introPageController,
              itemCount: slides.length,
              onPageChanged: (idx) => setState(() => _introSlideIndex = idx),
              itemBuilder: (context, idx) {
                final slide = slides[idx];
                return Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(24),
                      decoration: BoxDecoration(
                        color: AppPrefs.pharmaPrimary.withOpacity(0.12),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        slide['icon'] as IconData,
                        size: 72,
                        color: AppPrefs.pharmaPrimary,
                      ),
                    ),
                    const SizedBox(height: 20),
                    Text(
                      slide['title'] as String,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 21,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF004D40),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      slide['desc'] as String,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 14,
                        height: 1.5,
                        color: Colors.black87,
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: List.generate(
              slides.length,
              (i) => Container(
                margin: const EdgeInsets.symmetric(horizontal: 4),
                width: _introSlideIndex == i ? 20 : 8,
                height: 8,
                decoration: BoxDecoration(
                  color: _introSlideIndex == i
                      ? AppPrefs.pharmaPrimary
                      : Colors.blueGrey.shade200,
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Expanded(
            flex: 4,
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Colors.teal.shade100),
              ),
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      AppPrefs.tr(
                        'الشروط والأحكام وسياسة الاستخدام:',
                        'Terms, Conditions & Usage Policy:',
                      ),
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                        color: Color(0xFF004D40),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      AppPrefs.tr(
                        '''1. التطبيق مخصص حصرياً لطلاب وطالبات دفعة 39 صيدلة (صناع الدواء).
2. يُربط الحساب بهاتف واحد فقط لضمان مصداقية التحضير وحماية المحتوى.
3. يُمنع مشاركة الحسابات أو محاولة التلاعب بسجلات الحضور المحلية.
4. البيانات الدراسية والمحاضرات محفوظة لدعم مسيرتكم التعليمية.''',
                        '''1. Exclusively designed for Pharmacy Batch 39 (Sonaa Al-Dawa) students.
2. Each account is bound to a single device to ensure attendance integrity.
3. Sharing accounts or tampering with local attendance logs is prohibited.
4. Academic resources and lectures are preserved to support your studies.''',
                      ),
                      style: const TextStyle(fontSize: 12.5, height: 1.5),
                    ),
                    const Divider(height: 20),
                    Text(
                      AppPrefs.tr('كلمة شكر وتقدير:', 'Acknowledgement:'),
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 13.5,
                        color: AppPrefs.pharmaPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _customAboutBio,
                      style: const TextStyle(
                        fontSize: 12.5,
                        height: 1.5,
                        fontWeight: FontWeight.w600,
                        color: Colors.black87,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          InkWell(
            onTap: () => _onToggleTermsAndPermissions(!_acceptedTerms),
            borderRadius: BorderRadius.circular(12),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Container(
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: _acceptedTerms
                          ? AppPrefs.pharmaPrimary
                          : Colors.transparent,
                      border: Border.all(
                        color: AppPrefs.pharmaPrimary,
                        width: 2,
                      ),
                    ),
                    child: _acceptedTerms
                        ? const Icon(Icons.check, size: 16, color: Colors.white)
                        : null,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      AppPrefs.tr(
                        'أوافق على الشروط والأحكام',
                        'I agree to the Terms and Conditions',
                      ),
                      style: const TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            height: 50,
            child: ElevatedButton(
              onPressed: _acceptedTerms
                  ? () => setState(() => _currentPhaseStep = 1)
                  : null,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppPrefs.pharmaPrimary,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(25),
                ),
              ),
              child: Text(
                AppPrefs.tr('التالي', 'Next'),
                style:
                    const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGooglePlayIdentityStep() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 20),
          Center(
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppPrefs.pharmaPrimary.withOpacity(0.1),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.account_circle_rounded,
                size: 56,
                color: AppPrefs.pharmaPrimary,
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            AppPrefs.tr(
              'التحقق من الهوية الجامعية',
              'University Identity Verification',
            ),
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 6),
          Text(
            AppPrefs.tr(
              'استخدم حسابك الجامعي المسجل في دفعة 39 (صناع الدواء)',
              'Use your registered student record in Batch 39 (Sonaa Al-Dawa)',
            ),
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 14, color: Colors.black54),
          ),
          const SizedBox(height: 28),
          TextField(
            controller: _fullNameController,
            decoration: InputDecoration(
              labelText: AppPrefs.tr(
                'الاسم الكامل (بحسب البطاقة الجامعية)',
                'Full Name (as on University ID)',
              ),
              prefixIcon: const Icon(Icons.badge_outlined),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _studentIdController,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: AppPrefs.tr('رقم القيد الجامعي', 'University ID Number'),
              prefixIcon: const Icon(Icons.numbers_rounded),
              suffixIcon: IconButton(
                icon: const Icon(Icons.content_paste_rounded),
                tooltip: AppPrefs.tr('لصق', 'Paste'),
                onPressed: () async {
                  final clip = await Clipboard.getData('text/plain');
                  if (clip?.text != null) {
                    _studentIdController.text = clip!.text!.trim();
                  }
                },
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
          if (_authErrorMessage != null) ...[
            const SizedBox(height: 18),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.red.shade50,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: Colors.red.shade200),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.lock_person_rounded, color: Colors.red),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _authErrorMessage!,
                          style: const TextStyle(
                            color: Colors.red,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (_isDeviceLockedError) ...[
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: _sendUnlockRequestToVip,
                        icon: const Icon(Icons.vpn_key_rounded),
                        label: Text(
                          AppPrefs.tr(
                            'إرسال طلب فك ارتباط الجهاز لإدارة VIP',
                            'Send Device Unlink Request to VIP Admin',
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
          const SizedBox(height: 28),
          SizedBox(
            height: 50,
            child: ElevatedButton(
              onPressed: _isVerifying ? null : _verifyUniversityIdentity,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppPrefs.pharmaPrimary,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: _isVerifying
                  ? const CircularProgressIndicator(color: Colors.white)
                  : Text(
                      AppPrefs.tr('متابعة', 'Continue'),
                      style: const TextStyle(
                          fontSize: 16, fontWeight: FontWeight.bold),
                    ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildProfileCardStep() {
    final student = _matchedStudent ?? {};
    final isFemale = student['gender'] == 'female';
    final studentName = _getStudentName(student);

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            AppPrefs.tr('البطاقة التعريفية للطالب', 'Student Identity Card'),
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 21, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 18),
          Card(
            elevation: 4,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                children: [
                  CircleAvatar(
                    radius: 36,
                    backgroundColor: AppPrefs.pharmaPrimary.withOpacity(0.15),
                    child: Icon(
                      isFemale ? Icons.face_3_rounded : Icons.face_rounded,
                      size: 40,
                      color: AppPrefs.pharmaPrimary,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    studentName,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '${AppPrefs.tr('رقم القيد:', 'Student ID:')} ${student['student_id']} • ${isFemale ? AppPrefs.tr('شطر الطالبات', 'Female Section') : AppPrefs.tr('شطر الطلاب', 'Male Section')}',
                    style: const TextStyle(color: Colors.black54),
                  ),
                  Text(
                    AppPrefs.tr(
                      'الدفعة 39 — صيدلة (صناع الدواء)',
                      'Batch 39 — Pharmacy (Sonaa Al-Dawa)',
                    ),
                    style: const TextStyle(
                      color: AppPrefs.pharmaPrimary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const Divider(height: 28),
                  Align(
                    alignment: AppPrefs.isEnglish
                        ? Alignment.centerLeft
                        : Alignment.centerRight,
                    child: Text(
                      AppPrefs.tr(
                        'البريد الجامعي (اختياري):',
                        'University Email (Optional):',
                      ),
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Directionality(
                    textDirection: TextDirection.ltr,
                    child: TextField(
                      controller: _uniEmailPrefixController,
                      decoration: InputDecoration(
                        hintText: '27094070',
                        suffixText: '@su.edu.ye',
                        suffixStyle: const TextStyle(
                          fontWeight: FontWeight.bold,
                          color: AppPrefs.pharmaPrimary,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 24),
          SizedBox(
            height: 50,
            child: ElevatedButton(
              onPressed: _confirmAccountOwnership,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppPrefs.pharmaPrimary,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              child: Text(
                AppPrefs.tr('متابعة', 'Continue'),
                style:
                    const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Step 3: واجهة نوع قفل الشاشة والمصادقة الحيوية بنمط سامسونج OneUI (مثل الصورة المرفقة)
  Widget _buildSecurityLockSetupStep() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? AppPrefs.darkCardBg : Colors.white;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 6),
          Text(
            AppPrefs.tr('نوع قفل التطبيق والأمان', 'App Lock Type & Security'),
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 4),
          Text(
            AppPrefs.tr(
              'اختر وسيلة قفل التطبيق وفعل البصمة أو التعرف على الوجه',
              'Choose app lock method and enable Fingerprints or Face recognition',
            ),
            style: const TextStyle(fontSize: 13, color: Colors.grey),
          ),
          const SizedBox(height: 18),

          // المجموعة الأولى: أنواع القفل (PIN, Password, Pattern, None)
          Container(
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
              children: [
                _samsungLockTypeRow(
                  title: AppPrefs.tr('رمز PIN رقمي', 'PIN'),
                  subtitle: _configuredPin.isNotEmpty
                      ? AppPrefs.tr('أمان متوسط إلى عالٍ • تم الضبط ✓',
                          'Medium-high security • Configured ✓')
                      : AppPrefs.tr(
                          'أمان متوسط إلى عالٍ', 'Medium-high security'),
                  selected: _selectedLockType == 'pin',
                  onTap: _openSamsungPinSetupSheet,
                ),
                const Divider(height: 1, indent: 20, endIndent: 20),
                _samsungLockTypeRow(
                  title: AppPrefs.tr('كلمة مرور', 'Password'),
                  subtitle: _configuredPassword.isNotEmpty
                      ? AppPrefs.tr(
                          'أمان عالٍ • تم الضبط ✓', 'High security • Configured ✓')
                      : AppPrefs.tr('أمان عالٍ', 'High security'),
                  selected: _selectedLockType == 'password',
                  onTap: _openSamsungPasswordSetupSheet,
                ),
                const Divider(height: 1, indent: 20, endIndent: 20),
                _samsungLockTypeRow(
                  title: AppPrefs.tr('نقش نمط (Pattern)', 'Pattern'),
                  subtitle: _configuredPattern.isNotEmpty
                      ? AppPrefs.tr('أمان متوسط • تم رسم النمط ✓',
                          'Medium security • Pattern set ✓')
                      : AppPrefs.tr('أمان متوسط', 'Medium security'),
                  selected: _selectedLockType == 'pattern',
                  onTap: _openSamsungPatternSetupSheet,
                ),
                const Divider(height: 1, indent: 20, endIndent: 20),
                _samsungLockTypeRow(
                  title: AppPrefs.tr('بدون قفل', 'None'),
                  subtitle: AppPrefs.tr(
                      'الدخول المباشر بدون قفل', 'No security'),
                  selected: _selectedLockType == 'none',
                  onTap: () => setState(() => _selectedLockType = 'none'),
                ),
              ],
            ),
          ),

          const SizedBox(height: 20),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            child: Text(
              AppPrefs.tr('المصادقة الحيوية (Biometrics)', 'Biometrics'),
              style: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.bold,
                color: Colors.grey,
              ),
            ),
          ),

          // المجموعة الثانية: المصادقة الحيوية (بصمة الوجه + بصمة الإصبع بمفاتيح تبديل مثل سامسونج)
          Container(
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
              children: [
                SwitchListTile(
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
                  secondary: const Icon(Icons.face_unlock_rounded,
                      color: AppPrefs.pharmaPrimary),
                  title: Text(
                    AppPrefs.tr('بصمة الوجه (Face)', 'Face'),
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 15),
                  ),
                  subtitle: Text(
                    _faceEnabled
                        ? AppPrefs.tr('مسجّل ومفعّل ✓', 'Registered')
                        : AppPrefs.tr('فتح القفل بالتعرف على الوجه',
                            'Unlock with face recognition'),
                    style: TextStyle(
                      fontSize: 12,
                      color: _faceEnabled ? AppPrefs.pharmaPrimary : Colors.grey,
                      fontWeight:
                          _faceEnabled ? FontWeight.bold : FontWeight.normal,
                    ),
                  ),
                  value: _faceEnabled,
                  activeColor: AppPrefs.pharmaPrimary,
                  onChanged: (v) =>
                      _toggleSamsungBiometric(isFace: true, enable: v),
                ),
                const Divider(height: 1, indent: 20, endIndent: 20),
                SwitchListTile(
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
                  secondary: const Icon(Icons.fingerprint_rounded,
                      color: AppPrefs.pharmaPrimary),
                  title: Text(
                    AppPrefs.tr('بصمة الإصبع (Fingerprints)', 'Fingerprints'),
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 15),
                  ),
                  subtitle: Text(
                    _fingerprintEnabled
                        ? AppPrefs.tr('مسجّل ومفعّل ✓', 'Registered')
                        : AppPrefs.tr('فتح القفل ببصمة الإصبع',
                            'Unlock with fingerprint'),
                    style: TextStyle(
                      fontSize: 12,
                      color: _fingerprintEnabled
                          ? AppPrefs.pharmaPrimary
                          : Colors.grey,
                      fontWeight: _fingerprintEnabled
                          ? FontWeight.bold
                          : FontWeight.normal,
                    ),
                  ),
                  value: _fingerprintEnabled,
                  activeColor: AppPrefs.pharmaPrimary,
                  onChanged: (v) =>
                      _toggleSamsungBiometric(isFace: false, enable: v),
                ),
              ],
            ),
          ),

          const SizedBox(height: 26),
          SizedBox(
            height: 50,
            child: ElevatedButton(
              onPressed: _proceedFromSecurityStep,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppPrefs.pharmaPrimary,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              child: Text(
                AppPrefs.tr('حفظ ومتابعة للتهيئة السريعة',
                    'Save & Continue to Quick Setup'),
                style:
                    const TextStyle(fontSize: 15.5, fontWeight: FontWeight.bold),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _samsungLockTypeRow({
    required String title,
    required String subtitle,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
      title: Text(
        title,
        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15.5),
      ),
      subtitle: Text(
        subtitle,
        style: TextStyle(
          fontSize: 12.5,
          color: selected ? AppPrefs.pharmaPrimary : Colors.grey,
          fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
        ),
      ),
      trailing: selected
          ? const Icon(Icons.check_circle_rounded,
              color: AppPrefs.pharmaPrimary, size: 22)
          : null,
      onTap: onTap,
    );
  }

  /// Step 4: Quick Setup Screen (Dark Mode, لغة التطبيق, Practical Group)
  Widget _buildQuickSetupStep() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 12),
          Center(
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppPrefs.pharmaPrimary.withOpacity(0.12),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.tune_rounded,
                size: 48,
                color: AppPrefs.pharmaPrimary,
              ),
            ),
          ),
          const SizedBox(height: 14),
          Text(
            AppPrefs.tr('التهيئة السريعة قبل الدخول', 'Quick Setup Before Entry'),
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 21, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 22),
          Card(
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
            child: Column(
              children: [
                SwitchListTile(
                  title: Text(
                    AppPrefs.tr('الوضع الداكن (Dark Mode)', 'Dark Mode'),
                  ),
                  secondary: const Icon(Icons.dark_mode_rounded),
                  value: _isDarkMode,
                  onChanged: (v) {
                    setState(() => _isDarkMode = v);
                    AppPrefs.setThemePreset(v ? 'dark' : 'light');
                  },
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.language_rounded),
                  title: Text(AppPrefs.tr('لغة التطبيق', 'App Language')),
                  trailing: DropdownButton<String>(
                    value: _selectedLanguage,
                    underline: const SizedBox.shrink(),
                    items: const [
                      DropdownMenuItem(value: 'ar', child: Text('العربية')),
                      DropdownMenuItem(value: 'en', child: Text('English')),
                    ],
                    onChanged: (v) {
                      if (v != null) {
                        setState(() => _selectedLanguage = v);
                        AppPrefs.setLang(v);
                      }
                    },
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.science_rounded),
                  title: Text(AppPrefs.tr('مجموعة العملي', 'Practical Group')),
                  trailing: DropdownButton<String>(
                    value: _selectedPracticalGroup,
                    underline: const SizedBox.shrink(),
                    items: ['A', 'B', 'C', 'D']
                        .map(
                          (g) => DropdownMenuItem(
                            value: g,
                            child: Text(
                              AppPrefs.tr('مجموعة $g', 'Group $g'),
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (v) {
                      if (v != null) {
                        setState(() => _selectedPracticalGroup = v);
                      }
                    },
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 30),
          SizedBox(
            height: 52,
            child: ElevatedButton.icon(
              onPressed: _isVerifying ? null : _finalizeRegistration,
              icon: const Icon(Icons.rocket_launch_rounded),
              label: Text(
                AppPrefs.tr('دخول التطبيق الآن', 'Enter App Now'),
                style:
                    const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppPrefs.pharmaPrimary,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PermissionRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;

  const _PermissionRow({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: AppPrefs.pharmaPrimary),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 13)),
                Text(subtitle,
                    style:
                        const TextStyle(fontSize: 12, color: Colors.black54)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
