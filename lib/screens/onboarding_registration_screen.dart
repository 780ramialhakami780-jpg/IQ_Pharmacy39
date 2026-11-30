import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// المحطة الأولى:
/// 1. واجهة ترحيب بأسلوب ES File Explorer + الشروط والأحكام + زر دائري للأذونات + كلمة التقدير (صناع الدواء)
/// 2. واجهة التحقق بطابع Google Play (الاسم الكامل + رقم القيد) + المعالجة الذكية لقفل الجهاز
/// 3. البطاقة التعريفية من Supabase + البريد الجامعي الاختياري (@su.edu.ye) + تأكيد الملكية
/// 4. التهيئة السريعة قبل الدخول (المظهر، اللغة، البصمة/PIN، ومجموعة العملي A/B/C/D)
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
  int _currentPhaseStep = 0; // 0: ES Intro, 1: Google Play Auth, 2: Profile Card, 3: Quick Setup
  int _introSlideIndex = 0;

  // الخطوة 1: الموافقة على الشروط والأذونات
  bool _acceptedTerms = false;
  bool _permissionsGranted = false;

  // الخطوة 2: التحقق من الهوية
  final TextEditingController _fullNameController = TextEditingController();
  final TextEditingController _studentIdController = TextEditingController();
  bool _isVerifying = false;
  String? _authErrorMessage;
  bool _isDeviceLockedError = false;
  Map<String, dynamic>? _matchedStudent;

  // الخطوة 3: البريد الجامعي وتأكيد الملكية
  final TextEditingController _uniEmailPrefixController = TextEditingController();

  // الخطوة 4: التهيئة السريعة
  bool _isDarkMode = false;
  String _selectedLanguage = 'ar';
  bool _enableAppLock = false;
  String _selectedPracticalGroup = 'A';

  final List<Map<String, dynamic>> _esIntroSlides = [
    {
      'icon': Icons.medication_liquid_rounded,
      'title': 'مرحباً بك في تطبيق صناع الدواء',
      'desc':
          'منصتك الجامعية الشاملة لدفعة 39 صيدلة (صناع الدواء): المحاضرات، الجداول، التكاليف، وبنك الأسئلة في مكان واحد.',
    },
    {
      'icon': Icons.bluetooth_searching_rounded,
      'title': 'تحضير ذكي بدون إنترنت 100%',
      'desc':
          'تحضير فوري داخل القاعة عبر الرادار، الباركود، والكود المتغير مع حفظ كامل للبيانات دون الحاجة للإنترنت.',
    },
    {
      'icon': Icons.inventory_2_rounded,
      'title': 'أرشفة المستويات والعمل الأوفلاين',
      'desc':
          'حمّل ملفاتك ومراجعك وصدّر أرشيف مستواك الدراسي كاملاً لتبقى موادك متاحة دائماً في كل الأعوام.',
    },
  ];

  /// توحيد الحروف العربية لمطابقة الاسم الكامل بذكاء مع البطاقة الجامعية
  String _normalizeArabicName(String input) {
    return input
        .trim()
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAll(RegExp(r'[أإآ]'), 'ا')
        .replaceAll('ة', 'ه')
        .replaceAll('ى', 'ي');
  }

  /// عند الضغط على الزر الدائري: إظهار جميع الأذونات المطلوبة وطلبها من النظام
  Future<void> _onToggleTermsAndPermissions(bool? value) async {
    if (value != true) {
      setState(() => _acceptedTerms = false);
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: const Row(
            children: [
              Icon(Icons.verified_user_rounded, color: Color(0xFF1565C0)),
              SizedBox(width: 8),
              Text('الأذونات المطلوبة للتطبيق'),
            ],
          ),
          content: const Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'لضمان عمل جميع ميزات تطبيق صناع الدواء بكفاءة، سيطلب التطبيق الأذونات التالية:',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              SizedBox(height: 12),
              _PermissionRow(
                icon: Icons.folder_rounded,
                title: 'التخزين والملفات',
                subtitle: 'لحفظ المحاضرات، عارض PDF/Word/PPTX، وأرشيف المستويات.',
              ),
              _PermissionRow(
                icon: Icons.bluetooth_connected_rounded,
                title: 'البلوتوث والأجهزة القريبة والموقع',
                subtitle: 'لتشغيل رادار التحضير الأوفلاين داخل القاعة.',
              ),
              _PermissionRow(
                icon: Icons.notifications_active_rounded,
                title: 'الإشعارات والتنبيهات',
                subtitle: 'لتنبيهك قبل المحاضرات، عند التحضير، والأذكار الدورية.',
              ),
              _PermissionRow(
                icon: Icons.qr_code_scanner_rounded,
                title: 'الكاميرا (عند الحاجة)',
                subtitle: 'لمسح باركود التحضير السريع QR.',
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF1565C0),
                foregroundColor: Colors.white,
              ),
              child: const Text('السماح والمتابعة'),
            ),
          ],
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

      setState(() {
        _acceptedTerms = true;
        _permissionsGranted = true;
      });
    }
  }

  /// الخطوة 2: التحقق من الاسم الكامل ورقم القيد في Supabase
  Future<void> _verifyUniversityIdentity() async {
    final fullName = _fullNameController.text.trim();
    final studentId = _studentIdController.text.trim();

    if (fullName.isEmpty || studentId.isEmpty) {
      setState(() {
        _authErrorMessage =
            'يرجى إدخال الاسم الكامل كما في البطاقة الجامعية ورقم القيد.';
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
          _authErrorMessage =
              'رقم القيد غير مسجل في قاعدة بيانات دفعة 39 (صناع الدواء).';
        });
        return;
      }

      final dbName = (response['name'] ?? '').toString();
      if (_normalizeArabicName(dbName) != _normalizeArabicName(fullName)) {
        setState(() {
          _isVerifying = false;
          _authErrorMessage =
              'الاسم الكامل المدخل لا يطابق الاسم المسجل في البطاقة الجامعية لهذا الرقم.';
        });
        return;
      }

      final lockedDeviceId = (response['device_id'] ?? '').toString().trim();
      if (lockedDeviceId.isNotEmpty && lockedDeviceId != currentDeviceId) {
        setState(() {
          _isVerifying = false;
          _isDeviceLockedError = true;
          _matchedStudent = response;
          _authErrorMessage =
              'هذا الحساب مرتبط بجهاز آخر مسبقاً. إذا قمت بتغيير هاتفك أو مسح بيانات التطبيق، أرسل طلب فك ارتباط لإدارة VIP.';
        });
        return;
      }

      setState(() {
        _isVerifying = false;
        _matchedStudent = response;
        _uniEmailPrefixController.text = studentId;
        _currentPhaseStep = 2; // الانتقال للواجهة الثالثة (البطاقة التعريفية)
      });
    } catch (e) {
      setState(() {
        _isVerifying = false;
        _authErrorMessage =
            'تعذر الاتصال بالخادم للتحقق من الهوية. تأكد من اتصالك بالإنترنت.';
      });
    }
  }

  /// إرسال طلب فك ارتباط الجهاز لإدارة VIP
  Future<void> _sendUnlockRequestToVip() async {
    if (_matchedStudent == null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final currentDeviceId = prefs.getString('local_device_uuid') ?? 'UNKNOWN';
      await Supabase.instance.client.from('device_unlock_requests').insert({
        'student_id': _matchedStudent!['student_id'],
        'student_name': _matchedStudent!['name'],
        'old_device_id': _matchedStudent!['device_id'],
        'new_device_id': currentDeviceId,
        'status': 'pending',
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
              '✅ تم إرسال طلب فك ارتباط الجهاز إلى إدارة VIP بنجاح. سيتم مراجعته قريباً.'),
          backgroundColor: Colors.green,
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('تعذر إرسال الطلب حالياً، حاول مرة أخرى.'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  /// تنبيه تأكيد ملكية الحساب في الواجهة الثالثة
  Future<void> _confirmAccountOwnership() async {
    final isOwner = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          title: const Text('تأكيد ملكية الحساب'),
          content: Text(
            'هل أنت متأكد أن هذا الحساب (${_matchedStudent?['name']}) يعود لك؟ سيتم ربط الحساب بهذا الجهاز بشكل دائم.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('لست أنا', style: TextStyle(color: Colors.red)),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('متابعة'),
            ),
          ],
        ),
      ),
    );

    if (isOwner == true) {
      setState(() => _currentPhaseStep = 3); // الانتقال للواجهة الرابعة
    } else if (isOwner == false) {
      setState(() {
        _matchedStudent = null;
        _currentPhaseStep = 1;
      });
    }
  }

  /// إتمام التسجيل وحفظ البيانات في Supabase والمحلي
  Future<void> _finalizeRegistration() async {
    if (_matchedStudent == null) return;
    setState(() => _isVerifying = true);

    final prefs = await SharedPreferences.getInstance();
    final deviceId = prefs.getString('local_device_uuid') ??
        'DEV_${DateTime.now().millisecondsSinceEpoch}';
    final prefix = _uniEmailPrefixController.text.trim();
    final fullUniEmail = prefix.isNotEmpty ? '$prefix@su.edu.ye' : '';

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
    await prefs.setString('student_name', _matchedStudent!['name'].toString());
    await prefs.setString(
        'student_gender', (_matchedStudent!['gender'] ?? 'male').toString());
    await prefs.setBool('is_admin', _matchedStudent!['is_admin'] == true);
    await prefs.setBool(
        'is_vip_admin', _matchedStudent!['is_vip_admin'] == true);
    await prefs.setString('university_email', fullUniEmail);
    await prefs.setString('practical_group', _selectedPracticalGroup);
    await prefs.setBool('dark_mode', _isDarkMode);
    await prefs.setString('app_language', _selectedLanguage);
    await prefs.setBool('app_lock_enabled', _enableAppLock);
    await prefs.setBool('show_first_time_tutorial', true);

    setState(() => _isVerifying = false);
    widget.onCompleted();
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        body: SafeArea(
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 300),
            child: _buildCurrentStep(),
          ),
        ),
      ),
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
      default:
        return _buildQuickSetupStep();
    }
  }

  /// الواجهة 1: أسلوب مستكشف الملفات ES + الشروط والأحكام + كلمة التقدير + الزر الدائري + التالي
  Widget _buildEsExplorerWelcomeStep() {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFE3F2FD), Color(0xFFFFFFFF)],
        ),
      ),
      padding: const EdgeInsets.all(20),
      child: Column(
        children: [
          Expanded(
            flex: 5,
            child: PageView.builder(
              controller: _introPageController,
              itemCount: _esIntroSlides.length,
              onPageChanged: (idx) => setState(() => _introSlideIndex = idx),
              itemBuilder: (context, idx) {
                final slide = _esIntroSlides[idx];
                return Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(24),
                      decoration: BoxDecoration(
                        color: const Color(0xFF1565C0).withOpacity(0.12),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        slide['icon'] as IconData,
                        size: 72,
                        color: const Color(0xFF1565C0),
                      ),
                    ),
                    const SizedBox(height: 20),
                    Text(
                      slide['title'] as String,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 21,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF0D47A1),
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
              _esIntroSlides.length,
              (i) => Container(
                margin: const EdgeInsets.symmetric(horizontal: 4),
                width: _introSlideIndex == i ? 20 : 8,
                height: 8,
                decoration: BoxDecoration(
                  color: _introSlideIndex == i
                      ? const Color(0xFF1565C0)
                      : Colors.blueGrey.shade200,
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
          ),
          const SizedBox(height: 14),
          // الشروط والأحكام + كلمة التقدير
          Expanded(
            flex: 4,
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Colors.blue.shade100),
              ),
              child: const SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'الشروط والأحكام وسياسة الاستخدام:',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                        color: Color(0xFF0D47A1),
                      ),
                    ),
                    SizedBox(height: 6),
                    Text(
                      '1. التطبيق مخصص حصرياً لطلاب وطالبات دفعة 39 صيدلة (صناع الدواء).
'
                      '2. يُربط الحساب بهاتف واحد فقط لضمان مصداقية التحضير وحماية المحتوى.
'
                      '3. يُمنع مشاركة الحسابات أو محاولة التلاعب بسجلات الحضور المحلية.
'
                      '4. البيانات الدراسية والمحاضرات محفوظة لدعم مسيرتكم التعليمية.',
                      style: TextStyle(fontSize: 12.5, height: 1.5),
                    ),
                    Divider(height: 20),
                    Text(
                      'كلمة شكر وتقدير:',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 13.5,
                        color: Color(0xFF1565C0),
                      ),
                    ),
                    SizedBox(height: 4),
                    Text(
                      'بُني هذا التطبيق بجهود متواصلة وساعات طويلة من العمل والحرص ليكون عوناً حقيقياً لكم في مسيرتكم الدراسية في دفعة 39 صيدلة (صناع الدواء)، ولتسهيل الوصول إلى المحاضرات والجداول والتكاليف والتحضير والمراجعة في كل وقت.
'
                      'لا تنسونا من الدعاء بارك الله فيكم.',
                      style: TextStyle(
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
          // الزر الدائري للموافقة وإظهار الأذونات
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
                          ? const Color(0xFF1565C0)
                          : Colors.transparent,
                      border: Border.all(
                        color: const Color(0xFF1565C0),
                        width: 2,
                      ),
                    ),
                    child: _acceptedTerms
                        ? const Icon(Icons.check, size: 16, color: Colors.white)
                        : null,
                  ),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      'أوافق على الشروط والأحكام',
                      style: TextStyle(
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
                backgroundColor: const Color(0xFF1565C0),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(25),
                ),
              ),
              child: const Text(
                'التالي',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// الواجهة 2: طابع تسجيل الدخول لحساب Google Play (الاسم الكامل + رقم القيد)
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
                color: const Color(0xFF1565C0).withOpacity(0.1),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.account_circle_rounded,
                size: 56,
                color: Color(0xFF1565C0),
              ),
            ),
          ),
          const SizedBox(height: 16),
          const Text(
            'التحقق من الهوية الجامعية',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 6),
          const Text(
            'استخدم حسابك الجامعي المسجل في دفعة 39 (صناع الدواء)',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 14, color: Colors.black54),
          ),
          const SizedBox(height: 28),
          TextField(
            controller: _fullNameController,
            decoration: InputDecoration(
              labelText: 'الاسم الكامل (بحسب البطاقة الجامعية)',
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
              labelText: 'رقم القيد الجامعي',
              prefixIcon: const Icon(Icons.numbers_rounded),
              suffixIcon: IconButton(
                icon: const Icon(Icons.content_paste_rounded),
                tooltip: 'لصق',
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
                        label: const Text('إرسال طلب فك ارتباط الجهاز لإدارة VIP'),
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
                backgroundColor: const Color(0xFF1565C0),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: _isVerifying
                  ? const CircularProgressIndicator(color: Colors.white)
                  : const Text(
                      'متابعة',
                      style:
                          TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                    ),
            ),
          ),
        ],
      ),
    );
  }

  /// الواجهة 3: البطاقة التعريفية + البريد الجامعي الاختياري (@su.edu.ye) + تأكيد الملكية
  Widget _buildProfileCardStep() {
    final student = _matchedStudent ?? {};
    final isFemale = student['gender'] == 'female';

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'البطاقة التعريفية للطالب',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 21, fontWeight: FontWeight.bold),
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
                    backgroundColor: const Color(0xFF1565C0).withOpacity(0.15),
                    child: Icon(
                      isFemale ? Icons.face_3_rounded : Icons.face_rounded,
                      size: 40,
                      color: const Color(0xFF1565C0),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    student['name']?.toString() ?? '',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'رقم القيد: ${student['student_id']} • ${isFemale ? 'شطر الطالبات' : 'شطر الطلاب'}',
                    style: const TextStyle(color: Colors.black54),
                  ),
                  const Text(
                    'الدفعة 39 — صيدلة (صناع الدواء)',
                    style: TextStyle(
                      color: Color(0xFF1565C0),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const Divider(height: 28),
                  // تبويب إدخال البريد الجامعي الاختياري مع ظهور @su.edu.ye تلقائياً
                  const Align(
                    alignment: Alignment.centerRight,
                    child: Text(
                      'البريد الجامعي (اختياري):',
                      style: TextStyle(fontWeight: FontWeight.bold),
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
                          color: Color(0xFF1565C0),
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
                backgroundColor: const Color(0xFF1565C0),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              child: const Text(
                'متابعة',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// الواجهة 4: التهيئة السريعة قبل الدخول + اختيار مجموعة العملي
  Widget _buildQuickSetupStep() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'التهيئة السريعة قبل الدخول',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 21, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 20),
          SwitchListTile(
            title: const Text('الوضع الداكن (Dark Mode)'),
            secondary: const Icon(Icons.dark_mode_rounded),
            value: _isDarkMode,
            onChanged: (v) => setState(() => _isDarkMode = v),
          ),
          ListTile(
            leading: const Icon(Icons.language_rounded),
            title: const Text('لغة الواجهة'),
            trailing: DropdownButton<String>(
              value: _selectedLanguage,
              items: const [
                DropdownMenuItem(value: 'ar', child: Text('العربية')),
                DropdownMenuItem(value: 'en', child: Text('English')),
              ],
              onChanged: (v) {
                if (v != null) setState(() => _selectedLanguage = v);
              },
            ),
          ),
          ListTile(
            leading: const Icon(Icons.science_rounded),
            title: const Text('مجموعة العملي'),
            trailing: DropdownButton<String>(
              value: _selectedPracticalGroup,
              items: ['A', 'B', 'C', 'D']
                  .map((g) => DropdownMenuItem(
                        value: g,
                        child: Text('مجموعة $g'),
                      ))
                  .toList(),
              onChanged: (v) {
                if (v != null) setState(() => _selectedPracticalGroup = v);
              },
            ),
          ),
          SwitchListTile(
            title: const Text('تفعيل قفل التطبيق (البصمة / PIN)'),
            secondary: const Icon(Icons.fingerprint_rounded),
            value: _enableAppLock,
            onChanged: (v) => setState(() => _enableAppLock = v),
          ),
          const SizedBox(height: 28),
          SizedBox(
            height: 52,
            child: ElevatedButton.icon(
              onPressed: _isVerifying ? null : _finalizeRegistration,
              icon: const Icon(Icons.rocket_launch_rounded),
              label: const Text(
                'دخول التطبيق الآن',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF1565C0),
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
          Icon(icon, size: 20, color: const Color(0xFF1565C0)),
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
