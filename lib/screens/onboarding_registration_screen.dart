import 'dart:io';
import 'dart:math';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../app_prefs.dart';
import '../main.dart';
import '../services/university_cloud_router.dart';

class OnboardingRegistrationScreen extends StatefulWidget {
  final VoidCallback onCompleted;
  const OnboardingRegistrationScreen({super.key, required this.onCompleted});

  @override
  State<OnboardingRegistrationScreen> createState() =>
      _OnboardingRegistrationScreenState();
}

class _OnboardingRegistrationScreenState
    extends State<OnboardingRegistrationScreen> {
  int _step = 0;
  int _slideIndex = 0;
  final PageController _pageCtrl = PageController();
  bool _acceptedTerms = false;
  bool _verifying = false;

  final _nameCtrl = TextEditingController();
  final _idCtrl = TextEditingController();
  final _emailPrefixCtrl = TextEditingController();

  String _retrievedName = '';
  String _retrievedId = '';
  String _retrievedGender = 'male';
  String _retrievedGroup = 'A';
  String _retrievedCollegeCode = 'PHAR';
  String _retrievedCollegeName = 'كلية الصيدلة';
  String _retrievedDepId = '22222222-2222-2222-2222-222222222205';
  String _retrievedDepName = 'صيدلة عامة';
  int _retrievedLevel = 1;
  String _retrievedBatchLabel = 'كلية الصيدلة — صيدلة عامة';
  bool _retrievedIsAdmin = false;
  bool _retrievedIsVipAdmin = false;
  String _retrievedRole = 'student';

  String _lockType = 'none';
  String _lockSecret = '';
  bool _enableFace = false;
  bool _enableFingerprint = false;

  @override
  void dispose() {
    _pageCtrl.dispose();
    _nameCtrl.dispose();
    _idCtrl.dispose();
    _emailPrefixCtrl.dispose();
    super.dispose();
  }

  /// جلب معرّف الجهاز بشكل آمن على كل من Android/iOS و Web (Netlify)
  Future<String> _getStableDeviceId() async {
    if (kIsWeb) {
      final prefs = await SharedPreferences.getInstance();
      var webId = prefs.getString('web_browser_device_id') ?? '';
      if (webId.isEmpty) {
        final rnd = Random();
        final suffix = List.generate(8, (_) => rnd.nextInt(36).toRadixString(36)).join();
        webId = 'web_${DateTime.now().millisecondsSinceEpoch}_$suffix';
        await prefs.setString('web_browser_device_id', webId);
      }
      return webId;
    }
    return '${Platform.operatingSystem}_${Platform.localHostname}';
  }

  Future<void> _requestAppPermissionsAndProceed() async {
    if (kIsWeb) {
      if (mounted) setState(() => _step = 1);
      return;
    }

    final proceed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) => Directionality(
        textDirection: AppPrefs.textDirection,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 22, 22, 26),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: AppPrefs.primaryColor,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.check, color: Colors.white, size: 16),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    AppPrefs.tr(
                        'الأذونات المطلوبة للتطبيق', 'Required App Permissions'),
                    style: const TextStyle(
                        fontSize: 17, fontWeight: FontWeight.w900),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                AppPrefs.tr(
                  'لضمان عمل جميع ميزات التطبيق بكفاءة (بما في ذلك الإشعارات في الخلفية)، سيطلب التطبيق الأذونات التالية:',
                  'To ensure all features work properly (including background alerts), the app requests these permissions:',
                ),
                style: const TextStyle(fontSize: 13.5, height: 1.5),
              ),
              const SizedBox(height: 16),
              _permRow(
                icon: Icons.folder_rounded,
                title: AppPrefs.tr('التخزين والملفات', 'Storage & Files'),
                desc: AppPrefs.tr(
                  'لحفظ المحاضرات، عارض PDF/Word/PPTX، وأرشيف المستويات.',
                  'To save lectures, office viewer files & level archives.',
                ),
              ),
              _permRow(
                icon: Icons.bluetooth_rounded,
                title: AppPrefs.tr(
                    'البلوتوث والأجهزة القريبة والموقع', 'Bluetooth & Location'),
                desc: AppPrefs.tr(
                  'لتشغيل رادار التحضير الأوفلاين داخل القاعة.',
                  'To operate the offline classroom attendance radar.',
                ),
              ),
              _permRow(
                icon: Icons.notifications_active_rounded,
                title: AppPrefs.tr(
                    'الإشعارات والتنبيهات في الخلفية', 'Background Alerts'),
                desc: AppPrefs.tr(
                  'لتنبيهك قبل المحاضرات وعند بدء التحضير والأذكار حتى والتطبيق مغلق.',
                  'To remind you before lectures, attendance & dhikr.',
                ),
              ),
              _permRow(
                icon: Icons.qr_code_scanner_rounded,
                title: AppPrefs.tr('الكاميرا (عند الحاجة)', 'Camera (On demand)'),
                desc: AppPrefs.tr(
                  'لمسح باركود التحضير السريع QR.',
                  'To scan quick attendance QR codes.',
                ),
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppPrefs.primaryColor,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(24),
                        ),
                      ),
                      onPressed: () => Navigator.pop(ctx, true),
                      child: Text(
                        AppPrefs.tr('السماح والمتابعة', 'Allow & Continue'),
                        style: const TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 15),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        side: BorderSide(color: Colors.grey.shade400),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(24),
                        ),
                      ),
                      onPressed: () => Navigator.pop(ctx, false),
                      child: Text(
                        AppPrefs.tr('إلغاء', 'Cancel'),
                        style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
                            color: Colors.redAccent),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );

    if (proceed != true) return;

    try {
      await [
        Permission.notification,
        Permission.bluetoothScan,
        Permission.bluetoothConnect,
        Permission.bluetoothAdvertise,
        Permission.locationWhenInUse,
        Permission.camera,
        Permission.storage,
      ].request();
    } catch (_) {}

    if (mounted) {
      setState(() => _step = 1);
    }
  }

  Widget _permRow({
    required IconData icon,
    required String title,
    required String desc,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: AppPrefs.primaryColor, size: 22),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 13.5)),
                const SizedBox(height: 2),
                Text(desc,
                    style: const TextStyle(fontSize: 12, color: Colors.grey)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _normalizeArabic(String s) {
    return s
        .trim()
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAll('أ', 'ا')
        .replaceAll('إ', 'ا')
        .replaceAll('آ', 'ا')
        .replaceAll('ة', 'ه')
        .replaceAll('ى', 'ي');
  }

  Future<void> _verifyStudentIdentity() async {
    final inputName = _nameCtrl.text.trim();
    final inputId = _idCtrl.text.trim();

    if (inputName.isEmpty || inputId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppPrefs.tr(
              'يرجى إدخال الاسم الكامل ورقم القيد الجامعي',
              'Please enter full name and university ID')),
          backgroundColor: Colors.redAccent,
        ),
      );
      return;
    }

    setState(() => _verifying = true);

    try {
      final row = await UniversityCloudRouter.masterClient
          .from('students')
          .select()
          .eq('student_id', inputId)
          .maybeSingle()
          .timeout(const Duration(seconds: 12));

      if (row == null) {
        if (mounted) {
          setState(() => _verifying = false);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(AppPrefs.tr(
                  '❌ رقم القيد غير مسجل في قاعدة بيانات الجامعة. تأكد من الرقم أو راجع شؤون الطلاب.',
                  '❌ Student ID not found in university database.')),
              backgroundColor: Colors.redAccent,
            ),
          );
        }
        return;
      }

      final dbName = (row['full_name'] ?? '').toString().trim();
      final normInput = _normalizeArabic(inputName);
      final normDb = _normalizeArabic(dbName);

      final inputParts = normInput.split(' ');
      final dbParts = normDb.split(' ');
      bool nameMatches = normInput == normDb;
      if (!nameMatches && inputParts.length >= 2 && dbParts.length >= 2) {
        nameMatches = inputParts.first == dbParts.first &&
            inputParts.last == dbParts.last;
      }

      if (!nameMatches) {
        if (mounted) {
          setState(() => _verifying = false);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(AppPrefs.tr(
                  '❌ الاسم المدخل لا يطابق الاسم المسجل لرقم القيد في البطاقة الجامعية.',
                  '❌ Entered name does not match university card record.')),
              backgroundColor: Colors.redAccent,
            ),
          );
        }
        return;
      }

      final deviceId = await _getStableDeviceId();
      final boundDevice = (row['device_id'] ?? '').toString().trim();
      final isAdminUser =
          row['is_admin'] == true || row['is_vip_admin'] == true;

      // السماح للطالب بالدخول المتزامن عبر الويب (Netlify) مع إبقاء قفل جهاز واحد للـ APK
      if (!kIsWeb &&
          !isAdminUser &&
          boundDevice.isNotEmpty &&
          boundDevice != deviceId) {
        if (mounted) {
          setState(() => _verifying = false);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(AppPrefs.tr(
                  '⛔ هذا الحساب مرتبط بهاتف آخر مسبقاً. يرجى التواصل مع الإدارة لفك الارتباط.',
                  '⛔ This account is already bound to another device.')),
              backgroundColor: Colors.red,
            ),
          );
        }
        return;
      }

      final colCode = (row['college_code'] ?? 'PHAR').toString();
      final colName = (row['college_name'] ?? 'كلية الصيدلة').toString();
      final depId =
          (row['department_id'] ?? '22222222-2222-2222-2222-222222222205')
              .toString();
      final depName = (row['department_name'] ?? 'صيدلة عامة').toString();
      final lvl = (row['level_number'] as num?)?.toInt() ?? 1;
      final batchLbl =
          (row['batch_label'] ?? '$colName — $depName (المستوى $lvl)')
              .toString();

      setState(() {
        _retrievedName = dbName;
        _retrievedId = inputId;
        _retrievedGender = (row['gender'] ?? 'male').toString();
        _retrievedGroup = (row['practical_group'] ?? 'A').toString();
        _retrievedCollegeCode = colCode;
        _retrievedCollegeName = colName;
        _retrievedDepId = depId;
        _retrievedDepName = depName;
        _retrievedLevel = lvl;
        _retrievedBatchLabel = batchLbl;
        _retrievedIsAdmin = row['is_admin'] == true;
        _retrievedIsVipAdmin = row['is_vip_admin'] == true;
        _retrievedRole = (row['role'] ?? 'student').toString();
        _emailPrefixCtrl.text = inputId;
        _verifying = false;
        _step = 2;
      });
    } catch (e) {
      if (mounted) {
        setState(() => _verifying = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppPrefs.tr(
                'تعذر الاتصال بقاعدة بيانات الجامعة للتحقق: $e',
                'Failed to connect to university server: $e')),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
    }
  }

  Future<void> _confirmOwnershipBottomSheet() async {
    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) => Directionality(
        textDirection: AppPrefs.textDirection,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 22, 22, 26),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: AppPrefs.primaryColor,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.check, color: Colors.white, size: 16),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    AppPrefs.tr(
                        'تأكيد ملكية الحساب', 'Confirm Account Ownership'),
                    style: const TextStyle(
                        fontSize: 17, fontWeight: FontWeight.w900),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                kIsWeb
                    ? AppPrefs.tr(
                        'هل أنت متأكد أن هذا الحساب ($_retrievedName) يعود لك؟ سيتم تسجيل دخولك عبر متصفح الويب مع الحفاظ على ارتباط هاتفك الأساسي.',
                        'Are you sure this account ($_retrievedName) belongs to you? Your primary mobile binding will remain intact.',
                      )
                    : AppPrefs.tr(
                        'هل أنت متأكد أن هذا الحساب ($_retrievedName) يعود لك؟ سيتم ربط الحساب بهذا الجهاز بشكل دائم.',
                        'Are you sure this account ($_retrievedName) belongs to you? It will be permanently bound to this device.',
                      ),
                style: const TextStyle(fontSize: 14, height: 1.5),
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppPrefs.primaryColor,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(24),
                        ),
                      ),
                      onPressed: () => Navigator.pop(ctx, true),
                      child: Text(
                        AppPrefs.tr('متابعة', 'Continue'),
                        style: const TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 15),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        side: BorderSide(color: Colors.grey.shade400),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(24),
                        ),
                      ),
                      onPressed: () => Navigator.pop(ctx, false),
                      child: Text(
                        AppPrefs.tr('لست أنا', 'Not Me'),
                        style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
                            color: Colors.redAccent),
                      ),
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
      setState(() => _step = 3);
    } else if (confirmed == false) {
      setState(() => _step = 1);
    }
  }

  Future<void> _selectLockMethod(String method) async {
    if (method == 'none') {
      setState(() {
        _lockType = 'none';
        _lockSecret = '';
      });
      return;
    }

    if (method == 'pattern') {
      final patternStr = await showModalBottomSheet<String>(
        context: context,
        isScrollControlled: true,
        builder: (ctx) => Directionality(
          textDirection: AppPrefs.textDirection,
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  AppPrefs.tr('ارسم نمطاً لفتح التطبيق (4 نقاط على الأقل)',
                      'Draw an unlock pattern (min 4 dots)'),
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 16),
                SamsungPatternPad(
                  size: 240,
                  onPatternCompleted: (code) {
                    if (code.split('-').length >= 4) {
                      Navigator.pop(ctx, code);
                    }
                  },
                ),
              ],
            ),
          ),
        ),
      );
      if (patternStr != null && patternStr.isNotEmpty) {
        setState(() {
          _lockType = 'pattern';
          _lockSecret = patternStr;
        });
      }
      return;
    }

    final secretCtrl = TextEditingController();
    final title = method == 'pin'
        ? AppPrefs.tr('تعيين رمز PIN رقمي (4-6 أرقام)', 'Set PIN (4-6 digits)')
        : AppPrefs.tr('تعيين كلمة مرور للتطبيق', 'Set App Password');

    final res = await showDialog<String>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: AppPrefs.textDirection,
        child: AlertDialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
          title: Text(title, style: const TextStyle(fontSize: 16)),
          content: TextField(
            controller: secretCtrl,
            obscureText: true,
            keyboardType:
                method == 'pin' ? TextInputType.number : TextInputType.text,
            decoration: InputDecoration(
              labelText: AppPrefs.tr('أدخل الرمز الجديد', 'Enter new code'),
              border: const OutlineInputBorder(),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(AppPrefs.tr('إلغاء', 'Cancel')),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppPrefs.primaryColor,
                foregroundColor: Colors.white,
              ),
              onPressed: () {
                if (secretCtrl.text.trim().length >= 4) {
                  Navigator.pop(ctx, secretCtrl.text.trim());
                } else {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(AppPrefs.tr(
                          'يجب أن يكون الرمز 4 خانات على الأقل',
                          'Must be at least 4 characters')),
                      backgroundColor: Colors.redAccent,
                    ),
                  );
                }
              },
              child: Text(AppPrefs.tr('حفظ الرمز', 'Save')),
            ),
          ],
        ),
      ),
    );

    if (res != null && res.isNotEmpty) {
      setState(() {
        _lockType = method;
        _lockSecret = res;
      });
    }
  }

  Future<void> _completeRegistrationAndEnter() async {
    setState(() => _verifying = true);

    final prefix = _emailPrefixCtrl.text.trim().isEmpty
        ? _retrievedId
        : _emailPrefixCtrl.text.trim();
    final fullEmail =
        prefix.contains('@') ? prefix : '$prefix@su.edu.ye';
    final deviceId = await _getStableDeviceId();

    try {
      // في الويب نحافظ على device_id الخاص بهاتف الطالب الأساسي ولا نستبدله بمعرّف المتصفح
      final updatePayload = <String, dynamic>{
        'university_email': fullEmail,
        'practical_group': _retrievedGroup,
      };
      if (!kIsWeb) {
        updatePayload['device_id'] = deviceId;
      }

      await UniversityCloudRouter.masterClient
          .from('students')
          .update(updatePayload)
          .eq('student_id', _retrievedId);
    } catch (_) {}

    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('is_logged_in', true);
    await prefs.setString('student_id', _retrievedId);
    await prefs.setString('student_name', _retrievedName);
    await prefs.setString('student_gender', _retrievedGender);
    await prefs.setString('practical_group', _retrievedGroup);
    await prefs.setString('university_email', fullEmail);
    await prefs.setString('college_code', _retrievedCollegeCode);
    await prefs.setString('college_name', _retrievedCollegeName);
    await prefs.setString('department_id', _retrievedDepId);
    await prefs.setString('department_name', _retrievedDepName);
    await prefs.setInt('level_number', _retrievedLevel);
    await prefs.setBool('is_admin', _retrievedIsAdmin);
    await prefs.setBool('is_vip_admin', _retrievedIsVipAdmin);
    await prefs.setString('user_role', _retrievedRole);

    await AppPrefs.setAppLockConfig(
      lockType: _lockType,
      pin: _lockType == 'pin' ? _lockSecret : '',
      password: _lockType == 'password' ? _lockSecret : '',
      pattern: _lockType == 'pattern' ? _lockSecret : '',
      fingerprint: _enableFingerprint,
      faceUnlock: _enableFace,
    );

    await AppPrefs.updateCloudAssets(
      activeLevel: '$_retrievedDepName — المستوى $_retrievedLevel',
    );

    if (mounted) {
      setState(() => _verifying = false);
      widget.onCompleted();
    }
  }

  @override
  Widget build(BuildContext context) {
    final primary = AppPrefs.primaryColor;
    const bg = Color(0xFFF3F7F6);

    return ValueListenableBuilder<int>(
      valueListenable: AppPrefs.settingsNotifier,
      builder: (context, _, __) {
        return Directionality(
          textDirection: AppPrefs.textDirection,
          child: Scaffold(
            backgroundColor: bg,
            body: SafeArea(
              child: _buildCurrentStep(primary),
            ),
          ),
        );
      },
    );
  }

  Widget _buildCurrentStep(Color primary) {
    switch (_step) {
      case 0:
        return _buildIntroAndTermsStep(primary);
      case 1:
        return _buildIdentityVerifyStep(primary);
      case 2:
        return _buildStudentCardStep(primary);
      case 3:
        return _buildAppLockSetupStep(primary);
      case 4:
      default:
        return _buildQuickSetupStep(primary);
    }
  }

  Widget _buildIntroAndTermsStep(Color primary) {
    final slides = [
      {
        'icon': Icons.school_rounded,
        'title': AppPrefs.tr(
            'مرحباً بك في رفيق الطالب الجامعي - جامعة صنعاء',
            'Welcome to University Student Companion - Sana\'a University'),
        'subtitle': AppPrefs.tr(
            'منصتك الجامعية الشاملة لكليات وتخصصات جامعة صنعاء: المحاضرات، الجداول، التكاليف، وبنك الأسئلة في مكان واحد.',
            'Your unified academic platform across Sana\'a University faculties: lectures, schedules, tasks & question bank.'),
      },
      {
        'icon': Icons.bluetooth_searching_rounded,
        'title': AppPrefs.tr('تحضير ذكي بدون إنترنت 100%',
            'Smart 100% Offline Attendance'),
        'subtitle': AppPrefs.tr(
            'تحضير فوري داخل القاعة عبر الرادار، الباركود، والكود المتغير مع حفظ كامل للبيانات دون الحاجة للإنترنت.',
            'Instant classroom check-in via Radar, QR badge & dynamic PIN completely offline.'),
      },
      {
        'icon': Icons.inventory_2_rounded,
        'title': AppPrefs.tr('أرشفة المستويات والعمل الأوفلاين',
            'Level Archiving & Offline Study'),
        'subtitle': AppPrefs.tr(
            'حمّل ملفاتك ومراجعك وصدّر أرشيف مستواك الدراسي كاملاً لتبقى موادك متاحة دائماً في كل الأعوام.',
            'Download files and export full academic level archives to study anytime.'),
      },
    ];

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
      child: Column(
        children: [
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                backgroundColor: Colors.white,
                side: BorderSide(color: Colors.grey.shade300),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              onPressed: () {
                AppPrefs.setLang(AppPrefs.isEnglish ? 'ar' : 'en');
              },
              icon: Icon(Icons.language_rounded, color: primary, size: 18),
              label: Text(
                AppPrefs.isEnglish ? 'العربية' : 'English',
                style: const TextStyle(
                    color: Colors.black87, fontWeight: FontWeight.bold),
              ),
            ),
          ),

          Expanded(
            flex: 5,
            child: PageView.builder(
              controller: _pageCtrl,
              itemCount: slides.length,
              onPageChanged: (idx) => setState(() => _slideIndex = idx),
              itemBuilder: (_, idx) {
                final s = slides[idx];
                return Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      width: 96,
                      height: 96,
                      decoration: BoxDecoration(
                        color: primary.withOpacity(0.14),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(s['icon'] as IconData,
                          color: primary, size: 46),
                    ),
                    const SizedBox(height: 18),
                    Text(
                      s['title'] as String,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          fontSize: 20, fontWeight: FontWeight.w900),
                    ),
                    const SizedBox(height: 8),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: Text(
                        s['subtitle'] as String,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                            fontSize: 13.5,
                            color: Colors.black54,
                            height: 1.5),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),

          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: List.generate(slides.length, (i) {
              final active = _slideIndex == i;
              return AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                margin: const EdgeInsets.symmetric(horizontal: 4),
                width: active ? 24 : 8,
                height: 8,
                decoration: BoxDecoration(
                  color: active ? primary : Colors.grey.shade400,
                  borderRadius: BorderRadius.circular(8),
                ),
              );
            }),
          ),
          const SizedBox(height: 14),

          Expanded(
            flex: 5,
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFFEBF2F0),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: Colors.grey.shade300),
              ),
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      AppPrefs.tr('الشروط والأحكام وسياسة الاستخدام:',
                          'Terms & Usage Policy:'),
                      style: const TextStyle(
                          fontWeight: FontWeight.w900, fontSize: 13.5),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      AppPrefs.tr(
                        '1. التطبيق مخصص لطلاب وطالبات جامعة صنعاء بمختلف كلياتها وتخصصاتها.\n'
                        '2. يُربط الحساب بهاتف واحد فقط لضمان مصداقية التحضير وحماية المحتوى.\n'
                        '3. يُمنع مشاركة الحسابات أو محاولة التلاعب بسجلات الحضور المحلية.\n'
                        '4. البيانات الدراسية والمحاضرات محفوظة لدعم مسيرتكم التعليمية.',
                        '1. Intended exclusively for Sana\'a University students across all faculties.\n'
                        '2. Each account is bound to a single device to ensure attendance integrity.\n'
                        '3. Account sharing or tampering with local logs is prohibited.\n'
                        '4. Academic materials are preserved to support your studies.',
                      ),
                      style: const TextStyle(
                          fontSize: 12.5,
                          color: Colors.black87,
                          height: 1.55),
                    ),
                    const Divider(height: 20),
                    Text(
                      AppPrefs.tr('كلمة شكر وتقدير:', 'Acknowledgment:'),
                      style: TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: 13.5,
                          color: primary),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      AppPrefs.tr(
                        'بُني هذا التطبيق بجهود متواصلة وساعات طويلة من العمل والحرص ليكون عوناً حقيقياً لكم في مسيرتكم الدراسية في جامعة صنعاء، ولتسهيل الوصول إلى المحاضرات والجداول والتكاليف والتحضير والمراجعة في كل وقت.\n'
                        'لا تنسونا من الدعاء بارك الله فيكم.',
                        'Built with continuous dedication to support Sana\'a University students in accessing lectures, schedules, tasks, attendance, and exam reviews anytime.',
                      ),
                      style: const TextStyle(
                          fontSize: 12.5,
                          color: Colors.black87,
                          height: 1.55),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),

          InkWell(
            onTap: () => setState(() => _acceptedTerms = !_acceptedTerms),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Container(
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: _acceptedTerms ? primary : Colors.transparent,
                      border: Border.all(color: primary, width: 2),
                    ),
                    child: _acceptedTerms
                        ? const Icon(Icons.check,
                            color: Colors.white, size: 16)
                        : null,
                  ),
                  const SizedBox(width: 10),
                  Text(
                    AppPrefs.tr('أوافق على الشروط والأحكام',
                        'I agree to the Terms & Conditions'),
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 14.5),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),

          SizedBox(
            width: double.infinity,
            height: 52,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor:
                    _acceptedTerms ? primary : Colors.grey.shade400,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(26),
                ),
              ),
              onPressed: _acceptedTerms
                  ? () {
                      if (_slideIndex < 2) {
                        _pageCtrl.nextPage(
                          duration: const Duration(milliseconds: 250),
                          curve: Curves.easeOut,
                        );
                      } else {
                        _requestAppPermissionsAndProceed();
                      }
                    }
                  : null,
              child: Text(
                AppPrefs.tr('التالي', 'Next'),
                style:
                    const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildIdentityVerifyStep(Color primary) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(22, 36, 22, 24),
      children: [
        Center(
          child: Container(
            width: 88,
            height: 88,
            decoration: BoxDecoration(
              color: primary.withOpacity(0.14),
              shape: BoxShape.circle,
            ),
            child: Icon(Icons.account_circle_rounded, color: primary, size: 46),
          ),
        ),
        const SizedBox(height: 18),
        Text(
          AppPrefs.tr(
              'التحقق من الهوية الجامعية', 'University Identity Verification'),
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900),
        ),
        const SizedBox(height: 6),
        Text(
          AppPrefs.tr('استخدم حسابك الجامعي المسجل في بوابة جامعة صنعاء',
              'Use your student account registered in Sana\'a University portal'),
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 13.5, color: Colors.grey),
        ),
        const SizedBox(height: 28),
        TextField(
          controller: _nameCtrl,
          decoration: InputDecoration(
            labelText: AppPrefs.tr('الاسم الكامل (بحسب البطاقة الجامعية)',
                'Full Name (as on University Card)'),
            prefixIcon: const Icon(Icons.badge_outlined),
            filled: true,
            fillColor: Colors.white,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
            ),
          ),
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _idCtrl,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(
            labelText: AppPrefs.tr('رقم القيد الجامعي', 'University Student ID'),
            prefixIcon: const Icon(Icons.tag_rounded),
            suffixIcon: IconButton(
              tooltip: AppPrefs.tr('لصق', 'Paste'),
              icon: const Icon(Icons.content_paste_rounded),
              onPressed: () async {
                final data = await Clipboard.getData('text/plain');
                if (data?.text != null) {
                  _idCtrl.text = data!.text!.trim();
                }
              },
            ),
            filled: true,
            fillColor: Colors.white,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
            ),
          ),
        ),
        const SizedBox(height: 26),
        SizedBox(
          height: 52,
          child: ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: primary,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(26),
              ),
            ),
            onPressed: _verifying ? null : _verifyStudentIdentity,
            child: _verifying
                ? const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                        color: Colors.white, strokeWidth: 2.5),
                  )
                : Text(
                    AppPrefs.tr('متابعة', 'Continue'),
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 16),
                  ),
          ),
        ),
      ],
    );
  }

  Widget _buildStudentCardStep(Color primary) {
    final genderLabel = _retrievedGender == 'female'
        ? AppPrefs.tr('شطر الطالبات', 'Female Section')
        : AppPrefs.tr('شطر الطلاب', 'Male Section');
    return ListView(
      padding: const EdgeInsets.fromLTRB(22, 32, 22, 24),
      children: [
        Text(
          AppPrefs.tr('البطاقة التعريفية للطالب', 'Student ID Card'),
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900),
        ),
        const SizedBox(height: 24),
        Container(
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(
            color: const Color(0xFFEBF2F0),
            borderRadius: BorderRadius.circular(24),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.05),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            children: [
              Container(
                width: 76,
                height: 76,
                decoration: BoxDecoration(
                  color: primary.withOpacity(0.14),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  _retrievedGender == 'female'
                      ? Icons.face_3_rounded
                      : Icons.face_rounded,
                  color: primary,
                  size: 42,
                ),
              ),
              const SizedBox(height: 14),
              Text(
                _retrievedName,
                textAlign: TextAlign.center,
                style:
                    const TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
              ),
              const SizedBox(height: 6),
              Text(
                '${AppPrefs.tr('رقم القيد:', 'ID:')} $_retrievedId • $genderLabel',
                style: const TextStyle(fontSize: 13, color: Colors.black54),
              ),
              const SizedBox(height: 4),
              Text(
                '$_retrievedCollegeName — $_retrievedDepName (${AppPrefs.tr('المستوى', 'Level')} $_retrievedLevel)',
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.bold,
                    color: primary),
              ),
              const Divider(height: 28),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  AppPrefs.tr('البريد الجامعي (اختياري):',
                      'University Email (Optional):'),
                  style: const TextStyle(
                      fontWeight: FontWeight.bold, fontSize: 13.5),
                ),
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: Colors.grey.shade400),
                ),
                child: Row(
                  children: [
                    Text(
                      '@su.edu.ye',
                      style: TextStyle(
                          color: primary,
                          fontWeight: FontWeight.bold,
                          fontSize: 14),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _emailPrefixCtrl,
                        textAlign: TextAlign.left,
                        decoration: const InputDecoration(
                          border: InputBorder.none,
                          hintText: '27094070',
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 26),
        SizedBox(
          height: 52,
          child: ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: primary,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(26),
              ),
            ),
            onPressed: _confirmOwnershipBottomSheet,
            child: Text(
              AppPrefs.tr('متابعة', 'Continue'),
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildAppLockSetupStep(Color primary) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(22, 32, 22, 24),
      children: [
        Text(
          AppPrefs.tr(
              'نوع قفل التطبيق والأمان', 'App Lock & Security Method'),
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900),
        ),
        const SizedBox(height: 6),
        Text(
          AppPrefs.tr(
              'اختر وسيلة قفل التطبيق وفعّل البصمة أو التعرف على الوجه',
              'Choose app lock method and enable fingerprint or face unlock'),
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 13, color: Colors.grey),
        ),
        const SizedBox(height: 22),
        Container(
          decoration: BoxDecoration(
            color: const Color(0xFFEBF2F0),
            borderRadius: BorderRadius.circular(22),
          ),
          child: Column(
            children: [
              _lockOptionTile(
                title: AppPrefs.tr('رمز PIN رقمي', 'PIN'),
                subtitle: AppPrefs.tr(
                    'أمان متوسط إلى عالٍ', 'Medium-high security'),
                selected: _lockType == 'pin',
                primary: primary,
                onTap: () => _selectLockMethod('pin'),
              ),
              const Divider(height: 1),
              _lockOptionTile(
                title: AppPrefs.tr('كلمة مرور', 'Password'),
                subtitle: AppPrefs.tr('أمان عالٍ', 'High security'),
                selected: _lockType == 'password',
                primary: primary,
                onTap: () => _selectLockMethod('password'),
              ),
              const Divider(height: 1),
              _lockOptionTile(
                title: AppPrefs.tr('نقش نمط (Pattern)', 'Pattern'),
                subtitle: AppPrefs.tr('أمان متوسط', 'Medium security'),
                selected: _lockType == 'pattern',
                primary: primary,
                onTap: () => _selectLockMethod('pattern'),
              ),
              const Divider(height: 1),
              _lockOptionTile(
                title: AppPrefs.tr('بدون قفل', 'None'),
                subtitle: AppPrefs.tr(
                    'الدخول المباشر بدون قفل', 'Direct entry without lock'),
                selected: _lockType == 'none',
                primary: primary,
                onTap: () => _selectLockMethod('none'),
              ),
            ],
          ),
        ),
        if (!kIsWeb) ...[
          const SizedBox(height: 22),
          Text(
            AppPrefs.tr('المصادقة الحيوية (Biometrics)', 'Biometrics'),
            style: const TextStyle(
                fontSize: 13.5, fontWeight: FontWeight.bold, color: Colors.grey),
          ),
          const SizedBox(height: 10),
          Container(
            decoration: BoxDecoration(
              color: const Color(0xFFEBF2F0),
              borderRadius: BorderRadius.circular(22),
            ),
            child: Column(
              children: [
                SwitchListTile(
                  secondary: Icon(Icons.face_retouching_natural_rounded,
                      color: primary),
                  title: Text(AppPrefs.tr('بصمة الوجه (Face)', 'Face'),
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                  subtitle: Text(
                      AppPrefs.tr('فتح القفل بالتعرف على الوجه',
                          'Unlock with face recognition'),
                      style: const TextStyle(fontSize: 12)),
                  value: _enableFace,
                  activeColor: primary,
                  onChanged: (v) async {
                    if (v) {
                      try {
                        final auth = LocalAuthentication();
                        final ok = await auth.canCheckBiometrics;
                        if (!ok) {
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                  content: Text(AppPrefs.tr(
                                      'الجهاز لا يدعم البصمة الحيوية',
                                      'Biometrics not supported on device'))),
                            );
                          }
                          return;
                        }
                      } catch (_) {}
                    }
                    setState(() => _enableFace = v);
                  },
                ),
                const Divider(height: 1),
                SwitchListTile(
                  secondary: Icon(Icons.fingerprint_rounded, color: primary),
                  title: Text(
                      AppPrefs.tr('بصمة الإصبع (Fingerprints)', 'Fingerprints'),
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                  subtitle: Text(
                      AppPrefs.tr('فتح القفل ببصمة الإصبع',
                          'Unlock with fingerprint'),
                      style: const TextStyle(fontSize: 12)),
                  value: _enableFingerprint,
                  activeColor: primary,
                  onChanged: (v) async {
                    if (v) {
                      try {
                        final auth = LocalAuthentication();
                        final ok = await auth.canCheckBiometrics;
                        if (!ok) {
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                  content: Text(AppPrefs.tr(
                                      'الجهاز لا يدعم بصمة الإصبع',
                                      'Fingerprint not supported'))),
                            );
                          }
                          return;
                        }
                      } catch (_) {}
                    }
                    setState(() => _enableFingerprint = v);
                  },
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 26),
        SizedBox(
          height: 52,
          child: ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: primary,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(26),
              ),
            ),
            onPressed: () => setState(() => _step = 4),
            child: Text(
              AppPrefs.tr('حفظ ومتابعة للتهيئة السريعة',
                  'Save & Continue to Quick Setup'),
              style:
                  const TextStyle(fontWeight: FontWeight.bold, fontSize: 15.5),
            ),
          ),
        ),
      ],
    );
  }

  Widget _lockOptionTile({
    required String title,
    required String subtitle,
    required bool selected,
    required Color primary,
    required VoidCallback onTap,
  }) {
    return ListTile(
      onTap: onTap,
      title: Text(title,
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
      subtitle: Text(subtitle,
          style: TextStyle(
              fontSize: 12, color: selected ? primary : Colors.grey)),
      trailing: selected
          ? Icon(Icons.check_circle_rounded, color: primary, size: 24)
          : const SizedBox(width: 24),
    );
  }

  Widget _buildQuickSetupStep(Color primary) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(22, 42, 22, 24),
      children: [
        Center(
          child: Container(
            width: 84,
            height: 84,
            decoration: BoxDecoration(
              color: primary.withOpacity(0.14),
              shape: BoxShape.circle,
            ),
            child: Icon(Icons.tune_rounded, color: primary, size: 40),
          ),
        ),
        const SizedBox(height: 18),
        Text(
          AppPrefs.tr(
              'التهيئة السريعة قبل الدخول', 'Quick Setup Before Entering'),
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900),
        ),
        const SizedBox(height: 24),
        Container(
          decoration: BoxDecoration(
            color: const Color(0xFFEBF2F0),
            borderRadius: BorderRadius.circular(22),
          ),
          child: Column(
            children: [
              SwitchListTile(
                secondary: const Icon(Icons.dark_mode_rounded),
                title: Text(
                    AppPrefs.tr('الوضع الداكن (Dark Mode)', 'Dark Mode'),
                    style: const TextStyle(fontWeight: FontWeight.bold)),
                value: AppPrefs.isDark,
                activeColor: primary,
                onChanged: (v) => AppPrefs.setThemePreset(
                    v ? 'dark_midnight_pharma' : 'light_pharmacy'),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.language_rounded),
                title: Text(AppPrefs.tr('لغة التطبيق', 'App Language'),
                    style: const TextStyle(fontWeight: FontWeight.bold)),
                trailing: DropdownButton<String>(
                  value: AppPrefs.langCode,
                  underline: const SizedBox.shrink(),
                  items: const [
                    DropdownMenuItem(value: 'ar', child: Text('العربية')),
                    DropdownMenuItem(value: 'en', child: Text('English')),
                  ],
                  onChanged: (v) {
                    if (v != null) AppPrefs.setLang(v);
                  },
                ),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.science_rounded),
                title: Text(AppPrefs.tr('مجموعة العملي', 'Practical Group'),
                    style: const TextStyle(fontWeight: FontWeight.bold)),
                trailing: DropdownButton<String>(
                  value: ['A', 'B', 'C', 'D'].contains(_retrievedGroup)
                      ? _retrievedGroup
                      : 'A',
                  underline: const SizedBox.shrink(),
                  items: ['A', 'B', 'C', 'D']
                      .map((g) => DropdownMenuItem(
                          value: g,
                          child: Text(AppPrefs.tr('مجموعة $g', 'Group $g'))))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setState(() => _retrievedGroup = v);
                  },
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 30),
        SizedBox(
          height: 54,
          child: ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: primary,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(27),
              ),
            ),
            icon: _verifying
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                        color: Colors.white, strokeWidth: 2),
                  )
                : const Icon(Icons.rocket_launch_rounded),
            label: Text(
              AppPrefs.tr('دخول التطبيق الآن', 'Enter App Now'),
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
            ),
            onPressed: _verifying ? null : _completeRegistrationAndEnter,
          ),
        ),
      ],
    );
  }
}