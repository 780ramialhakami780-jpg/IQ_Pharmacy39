import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../app_prefs.dart';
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
  // المراحل:
  // 0: الشرائح التعريفية الـ 3 + الشروط والأحكام وكلمة الشكر
  // 1: التحقق من الهوية الجامعية (الاسم الكامل + رقم القيد)
  // 2: البطاقة التعريفية للطالب + البريد الجامعي الاختياري
  // 3: نوع قفل التطبيق والأمان (PIN / كلمة مرور / نمط / بدون + البصمة والوجه)
  // 4: التهيئة السريعة قبل الدخول (الوضع الداكن + اللغة + مجموعة العملي)
  int _step = 0;
  int _slideIndex = 0;
  final PageController _pageCtrl = PageController();
  bool _acceptedTerms = false;
  bool _verifying = false;

  final _nameCtrl = TextEditingController();
  final _idCtrl = TextEditingController();
  final _emailPrefixCtrl = TextEditingController();

  // بيانات الطالب المسترجعة من قاعدة البيانات
  Map<String, dynamic> _studentProfile = {};
  String _retrievedName = '';
  String _retrievedId = '';
  String _retrievedGender = 'male';
  String _retrievedGroup = 'A';
  String _retrievedCollegeCode = 'PHAR';
  String _retrievedCollegeName = 'كلية الصيدلة';
  String _retrievedDepId = '22222222-2222-2222-2222-222222222206';
  String _retrievedDepName = 'صيدلة سريرية (PharmD)';
  int _retrievedLevel = 1;
  String _retrievedBatchLabel = 'الدفعة 39 — صيدلة (صناع الدواء)';
  bool _retrievedIsAdmin = false;
  bool _retrievedIsVipAdmin = false;
  String _retrievedRole = 'student';

  // إعدادات القفل والأمان
  String _lockType = 'none'; // 'pin' | 'password' | 'pattern' | 'none'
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

  String _getStableDeviceId() {
    return '${Platform.operatingSystem}_${Platform.localHostname}';
  }

  Future<void> _requestAppPermissionsAndProceed() async {
    final proceed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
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
                    decoration: const BoxDecoration(
                      color: AppPrefs.pharmaPrimary,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.check, color: Colors.white, size: 16),
                  ),
                  const SizedBox(width: 10),
                  const Text(
                    'الأذونات المطلوبة للتطبيق',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              const Text(
                'لضمان عمل جميع ميزات التطبيق بكفاءة (بما في ذلك الإشعارات في الخلفية)، سيطلب التطبيق الأذونات التالية:',
                style: TextStyle(fontSize: 13.5, height: 1.5),
              ),
              const SizedBox(height: 16),
              _permRow(
                icon: Icons.folder_rounded,
                title: 'التخزين والملفات',
                desc: 'لحفظ المحاضرات، عارض PDF/Word/PPTX، وأرشيف المستويات.',
              ),
              _permRow(
                icon: Icons.bluetooth_rounded,
                title: 'البلوتوث والأجهزة القريبة والموقع',
                desc: 'لتشغيل رادار التحضير الأوفلاين داخل القاعة.',
              ),
              _permRow(
                icon: Icons.notifications_active_rounded,
                title: 'الإشعارات والتنبيهات في الخلفية',
                desc: 'لتنبيهك قبل المحاضرات وعند بدء التحضير والأذكار حتى والتطبيق مغلق.',
              ),
              _permRow(
                icon: Icons.qr_code_scanner_rounded,
                title: 'الكاميرا (عند الحاجة)',
                desc: 'لمسح باركود التحضير السريع QR.',
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppPrefs.pharmaPrimary,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(24),
                        ),
                      ),
                      onPressed: () => Navigator.pop(ctx, true),
                      child: const Text(
                        'السماح والمتابعة',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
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
                      child: const Text(
                        'إلغاء',
                        style: TextStyle(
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
          Icon(icon, color: AppPrefs.pharmaPrimary, size: 22),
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
        const SnackBar(
          content: Text('يرجى إدخال الاسم الكامل ورقم القيد الجامعي'),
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
          .timeout(const Duration(seconds: 10));

      if (row == null) {
        if (mounted) {
          setState(() => _verifying = false);
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                  '❌ رقم القيد غير مسجل في قاعدة بيانات الجامعة. تأكد من الرقم أو راجع شؤون الطلاب.'),
              backgroundColor: Colors.redAccent,
            ),
          );
        }
        return;
      }

      final dbName = (row['full_name'] ?? '').toString().trim();
      final normInput = _normalizeArabic(inputName);
      final normDb = _normalizeArabic(dbName);

      // التحقق من تطابق الاسم الكامل (أو أول 3 مقاطع على الأقل)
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
            const SnackBar(
              content: Text(
                  '❌ الاسم المدخل لا يطابق الاسم المسجل لرقم القيد في البطاقة الجامعية.'),
              backgroundColor: Colors.redAccent,
            ),
          );
        }
        return;
      }

      final deviceId = _getStableDeviceId();
      final boundDevice = (row['device_id'] ?? '').toString().trim();
      final isAdminUser =
          row['is_admin'] == true || row['is_vip_admin'] == true;

      if (!isAdminUser && boundDevice.isNotEmpty && boundDevice != deviceId) {
        if (mounted) {
          setState(() => _verifying = false);
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                  '⛔ هذا الحساب مرتبط بهاتف آخر مسبقاً. يرجى التواصل مع الإدارة لفك الارتباط.'),
              backgroundColor: Colors.red,
            ),
          );
        }
        return;
      }

      final colCode = (row['college_code'] ?? 'PHAR').toString();
      final colName = (row['college_name'] ?? 'كلية الصيدلة').toString();
      final depId =
          (row['department_id'] ?? '22222222-2222-2222-2222-222222222206')
              .toString();
      final depName =
          (row['department_name'] ?? 'صيدلة سريرية (PharmD)').toString();
      final lvl = (row['level_number'] as num?)?.toInt() ?? 1;
      final batchLbl = (row['batch_label'] ??
              '$colName — $depName (المستوى $lvl)')
          .toString();

      setState(() {
        _studentProfile = Map<String, dynamic>.from(row);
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
            content: Text('تعذر الاتصال بقاعدة بيانات الجامعة للتحقق: $e'),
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
        textDirection: TextDirection.rtl,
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
                    decoration: const BoxDecoration(
                      color: AppPrefs.pharmaPrimary,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.check, color: Colors.white, size: 16),
                  ),
                  const SizedBox(width: 10),
                  const Text(
                    'تأكيد ملكية الحساب',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                'هل أنت متأكد أن هذا الحساب ($_retrievedName) يعود لك؟ سيتم ربط الحساب بهذا الجهاز بشكل دائم.',
                style: const TextStyle(fontSize: 14, height: 1.5),
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppPrefs.pharmaPrimary,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(24),
                        ),
                      ),
                      onPressed: () => Navigator.pop(ctx, true),
                      child: const Text(
                        'متابعة',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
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
                      child: const Text(
                        'لست أنا',
                        style: TextStyle(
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

    final secretCtrl = TextEditingController();
    final title = method == 'pin'
        ? 'تعيين رمز PIN رقمي (4-6 أرقام)'
        : (method == 'password'
            ? 'تعيين كلمة مرور للتطبيق'
            : 'تعيين نقش نمط رقمي (Pattern)');

    final res = await showDialog<String>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
          title: Text(title, style: const TextStyle(fontSize: 16)),
          content: TextField(
            controller: secretCtrl,
            obscureText: true,
            keyboardType: method == 'pin' || method == 'pattern'
                ? TextInputType.number
                : TextInputType.text,
            decoration: InputDecoration(
              labelText: method == 'pattern'
                  ? 'أدخل تسلسل أرقام النمط (مثلاً 14789)'
                  : 'أدخل الرمز الجديد',
              border: const OutlineInputBorder(),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('إلغاء'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppPrefs.pharmaPrimary,
                foregroundColor: Colors.white,
              ),
              onPressed: () {
                if (secretCtrl.text.trim().length >= 4) {
                  Navigator.pop(ctx, secretCtrl.text.trim());
                } else {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('يجب أن يكون الرمز 4 خانات على الأقل'),
                      backgroundColor: Colors.redAccent,
                    ),
                  );
                }
              },
              child: const Text('حفظ الرمز'),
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
    final deviceId = _getStableDeviceId();

    try {
      await UniversityCloudRouter.masterClient.from('students').update({
        'device_id': deviceId,
        'university_email': fullEmail,
        'practical_group': _retrievedGroup,
      }).eq('student_id', _retrievedId);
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

    // حفظ إعدادات القفل والبصمة
    await prefs.setString('app_lock_type', _lockType);
    await prefs.setString('app_lock_secret', _lockSecret);
    await prefs.setBool('app_lock_biometric', _enableFace || _enableFingerprint);
    await prefs.setBool('app_lock_face', _enableFace);
    await prefs.setBool('app_lock_fingerprint', _enableFingerprint);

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
    const primary = AppPrefs.pharmaPrimary;
    const bg = Color(0xFFF3F7F6);

    return ValueListenableBuilder<int>(
      valueListenable: AppPrefs.settingsNotifier,
      builder: (context, _, __) {
        return Directionality(
          textDirection: TextDirection.rtl,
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

  /// الخطوة 0: الشرائح التعريفية الـ 3 + بطاقة الشروط والأحكام وكلمة الشكر والتقدير
  Widget _buildIntroAndTermsStep(Color primary) {
    final slides = [
      {
        'icon': Icons.medical_information_rounded,
        'title': 'مرحباً بك في تطبيق صناع الدواء',
        'subtitle':
            'منصتك الجامعية الشاملة لكليات جامعة صنعاء: المحاضرات، الجداول، التكاليف، وبنك الأسئلة في مكان واحد.',
      },
      {
        'icon': Icons.bluetooth_searching_rounded,
        'title': 'تحضير ذكي بدون إنترنت 100%',
        'subtitle':
            'تحضير فوري داخل القاعة عبر الرادار، الباركود، والكود المتغير مع حفظ كامل للبيانات دون الحاجة للإنترنت.',
      },
      {
        'icon': Icons.inventory_2_rounded,
        'title': 'أرشفة المستويات والعمل الأوفلاين',
        'subtitle':
            'حمّل ملفاتك ومراجعك وصدّر أرشيف مستواك الدراسي كاملاً لتبقى موادك متاحة دائماً في كل الأعوام.',
      },
    ];

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
      child: Column(
        children: [
          // زر تبديل اللغة في الأعلى يساراً
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                backgroundColor: Colors.white,
                side: BorderSide(color: Colors.grey.shade300),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              onPressed: () {
                AppPrefs.setLanguage(
                    AppPrefs.languageCode == 'ar' ? 'en' : 'ar');
              },
              icon: Icon(Icons.language_rounded, color: primary, size: 18),
              label: Text(
                AppPrefs.languageCode == 'ar' ? 'English' : 'العربية',
                style: const TextStyle(
                    color: Colors.black87, fontWeight: FontWeight.bold),
              ),
            ),
          ),

          // الشرائح التعريفية الثلاث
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
                          fontSize: 21, fontWeight: FontWeight.w900),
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

          // مؤشر النقاط الثلاث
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

          // بطاقة الشروط والأحكام وكلمة الشكر والتقدير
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
                    const Text(
                      'الشروط والأحكام وسياسة الاستخدام:',
                      style: TextStyle(
                          fontWeight: FontWeight.w900, fontSize: 13.5),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      '1. التطبيق مخصص لطلاب وطالبات جامعة صنعاء بمختلف كلياتها وتخصصاتها.\n'
                      '2. يُربط الحساب بهاتف واحد فقط لضمان مصداقية التحضير وحماية المحتوى.\n'
                      '3. يُمنع مشاركة الحسابات أو محاولة التلاعب بسجلات الحضور المحلية.\n'
                      '4. البيانات الدراسية والمحاضرات محفوظة لدعم مسيرتكم التعليمية.',
                      style: TextStyle(
                          fontSize: 12.5,
                          color: Colors.black87,
                          height: 1.55),
                    ),
                    const Divider(height: 20),
                    Text(
                      'كلمة شكر وتقدير:',
                      style: TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: 13.5,
                          color: primary),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'بُني هذا التطبيق بجهود متواصلة وساعات طويلة من العمل والحرص ليكون عوناً حقيقياً لكم في مسيرتكم الدراسية في دفعة 39 صيدلة (صناع الدواء)، ولتسهيل الوصول إلى المحاضرات والجداول والتكاليف والتحضير والمراجعة في كل وقت.\n'
                      'لا تنسونا من الدعاء بارك الله فيكم.',
                      style: TextStyle(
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

          // دائرة الموافقة على الشروط والأحكام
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
                  const Text(
                    'أوافق على الشروط والأحكام',
                    style:
                        TextStyle(fontWeight: FontWeight.bold, fontSize: 14.5),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),

          // زر التالي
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
              child: const Text(
                'التالي',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// الخطوة 1: التحقق من الهوية الجامعية (الاسم الكامل + رقم القيد الجامعي)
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
        const Text(
          'التحقق من الهوية الجامعية',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900),
        ),
        const SizedBox(height: 6),
        const Text(
          'استخدم حسابك الجامعي المسجل في بوابة جامعة صنعاء',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 13.5, color: Colors.grey),
        ),
        const SizedBox(height: 28),
        TextField(
          controller: _nameCtrl,
          decoration: InputDecoration(
            labelText: 'الاسم الكامل (بحسب البطاقة الجامعية)',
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
            labelText: 'رقم القيد الجامعي',
            prefixIcon: const Icon(Icons.tag_rounded),
            suffixIcon: IconButton(
              tooltip: 'لصق',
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
                : const Text(
                    'متابعة',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                  ),
          ),
        ),
      ],
    );
  }

  /// الخطوة 2: البطاقة التعريفية للطالب + البريد الجامعي الاختياري
  Widget _buildStudentCardStep(Color primary) {
    final genderLabel =
        _retrievedGender == 'female' ? 'شطر الطالبات' : 'شطر الطلاب';
    return ListView(
      padding: const EdgeInsets.fromLTRB(22, 32, 22, 24),
      children: [
        const Text(
          'البطاقة التعريفية للطالب',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900),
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
                'رقم القيد: $_retrievedId • $genderLabel',
                style: const TextStyle(fontSize: 13, color: Colors.black54),
              ),
              const SizedBox(height: 4),
              Text(
                '$_retrievedCollegeName — $_retrievedDepName (المستوى $_retrievedLevel)',
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.bold,
                    color: primary),
              ),
              if (_retrievedBatchLabel.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  _retrievedBatchLabel,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 12, color: Colors.black54),
                ),
              ],
              const Divider(height: 28),
              const Align(
                alignment: Alignment.centerRight,
                child: Text(
                  'البريد الجامعي (اختياري):',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5),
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
            child: const Text(
              'متابعة',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
            ),
          ),
        ),
      ],
    );
  }

  /// الخطوة 3: نوع قفل التطبيق والأمان
  Widget _buildAppLockSetupStep(Color primary) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(22, 32, 22, 24),
      children: [
        const Text(
          'نوع قفل التطبيق والأمان',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900),
        ),
        const SizedBox(height: 6),
        const Text(
          'اختر وسيلة قفل التطبيق وفعّل البصمة أو التعرف على الوجه',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 13, color: Colors.grey),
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
                title: 'رمز PIN رقمي',
                subtitle: 'أمان متوسط إلى عالٍ',
                selected: _lockType == 'pin',
                primary: primary,
                onTap: () => _selectLockMethod('pin'),
              ),
              const Divider(height: 1),
              _lockOptionTile(
                title: 'كلمة مرور',
                subtitle: 'أمان عالٍ',
                selected: _lockType == 'password',
                primary: primary,
                onTap: () => _selectLockMethod('password'),
              ),
              const Divider(height: 1),
              _lockOptionTile(
                title: 'نقش نمط (Pattern)',
                subtitle: 'أمان متوسط',
                selected: _lockType == 'pattern',
                primary: primary,
                onTap: () => _selectLockMethod('pattern'),
              ),
              const Divider(height: 1),
              _lockOptionTile(
                title: 'بدون قفل',
                subtitle: 'الدخول المباشر بدون قفل',
                selected: _lockType == 'none',
                primary: primary,
                onTap: () => _selectLockMethod('none'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 22),
        const Text(
          'المصادقة الحيوية (Biometrics)',
          style: TextStyle(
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
                title: const Text('بصمة الوجه (Face)',
                    style: TextStyle(fontWeight: FontWeight.bold)),
                subtitle: const Text('فتح القفل بالتعرف على الوجه',
                    style: TextStyle(fontSize: 12)),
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
                            const SnackBar(
                                content: Text('الجهاز لا يدعم البصمة الحيوية')),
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
                title: const Text('بصمة الإصبع (Fingerprints)',
                    style: TextStyle(fontWeight: FontWeight.bold)),
                subtitle: const Text('فتح القفل ببصمة الإصبع',
                    style: TextStyle(fontSize: 12)),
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
                            const SnackBar(
                                content: Text('الجهاز لا يدعم بصمة الإصبع')),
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
            child: const Text(
              'حفظ ومتابعة للتهيئة السريعة',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15.5),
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

  /// الخطوة 4: التهيئة السريعة قبل الدخول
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
        const Text(
          'التهيئة السريعة قبل الدخول',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900),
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
                title: const Text('الوضع الداكن (Dark Mode)',
                    style: TextStyle(fontWeight: FontWeight.bold)),
                value: AppPrefs.isDarkMode,
                activeColor: primary,
                onChanged: (v) => AppPrefs.setDarkMode(v),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.language_rounded),
                title: const Text('لغة التطبيق',
                    style: TextStyle(fontWeight: FontWeight.bold)),
                trailing: DropdownButton<String>(
                  value: AppPrefs.languageCode,
                  underline: const SizedBox.shrink(),
                  items: const [
                    DropdownMenuItem(value: 'ar', child: Text('العربية')),
                    DropdownMenuItem(value: 'en', child: Text('English')),
                  ],
                  onChanged: (v) {
                    if (v != null) AppPrefs.setLanguage(v);
                  },
                ),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.science_rounded),
                title: const Text('مجموعة العملي',
                    style: TextStyle(fontWeight: FontWeight.bold)),
                trailing: DropdownButton<String>(
                  value: ['A', 'B', 'C', 'D'].contains(_retrievedGroup)
                      ? _retrievedGroup
                      : 'A',
                  underline: const SizedBox.shrink(),
                  items: ['A', 'B', 'C', 'D']
                      .map((g) => DropdownMenuItem(
                          value: g, child: Text('مجموعة $g')))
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
            label: const Text(
              'دخول التطبيق الآن',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
            ),
            onPressed: _verifying ? null : _completeRegistrationAndEnter,
          ),
        ),
      ],
    );
  }
}
