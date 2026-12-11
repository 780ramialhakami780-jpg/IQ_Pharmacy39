import 'package:flutter/material.dart';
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
  final _nameCtrl = TextEditingController();
  final _idCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();

  bool _loadingColleges = true;
  bool _submitting = false;

  List<dynamic> _colleges = [];
  Map<String, dynamic>? _selectedCollege;
  List<dynamic> _departments = [];
  Map<String, dynamic>? _selectedDepartment;

  int _selectedLevel = 1;
  String _selectedGender = 'male';
  String _selectedGroup = 'A';

  @override
  void initState() {
    super.initState();
    _loadColleges();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _idCtrl.dispose();
    _emailCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadColleges() async {
    setState(() => _loadingColleges = true);
    final list = await UniversityCloudRouter.fetchCollegesWithDepartments();
    if (!mounted) return;

    if (list.isNotEmpty) {
      final firstCol = Map<String, dynamic>.from(list.first as Map);
      final deps = List<dynamic>.from((firstCol['departments'] as List?) ?? []);
      setState(() {
        _colleges = list;
        _selectedCollege = firstCol;
        _departments = deps;
        _selectedDepartment = deps.isNotEmpty
            ? Map<String, dynamic>.from(deps.first as Map)
            : null;
        _selectedLevel = 1;
        _loadingColleges = false;
      });
    } else {
      // بيانات احتياطية في حال عدم توفر اتصال بالإنترنت أول مرة
      final fallbackDep = {
        'id': 'default_pharm',
        'name_ar': 'صيدلة سريرية (PharmD)',
        'levels_count': 5,
      };
      final fallbackCol = {
        'id': 'default_col',
        'name_ar': 'كلية الصيدلة',
        'code': 'PHAR',
        'supabase_url': UniversityCloudRouter.masterUrl,
        'supabase_anon_key': UniversityCloudRouter.masterAnonKey,
        'departments': [fallbackDep],
      };
      setState(() {
        _colleges = [fallbackCol];
        _selectedCollege = fallbackCol;
        _departments = [fallbackDep];
        _selectedDepartment = fallbackDep;
        _loadingColleges = false;
      });
    }
  }

  void _onCollegeChanged(Map<String, dynamic> col) {
    final deps = List<dynamic>.from((col['departments'] as List?) ?? []);
    setState(() {
      _selectedCollege = col;
      _departments = deps;
      _selectedDepartment = deps.isNotEmpty
          ? Map<String, dynamic>.from(deps.first as Map)
          : null;
      _selectedLevel = 1;
    });
  }

  Future<void> _submitRegistration() async {
    final name = _nameCtrl.text.trim();
    final sid = _idCtrl.text.trim();
    if (name.isEmpty || sid.isEmpty || _selectedCollege == null || _selectedDepartment == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('يرجى إدخال الاسم الكامل ورقم القيد واختيار الكلية والتخصص'),
          backgroundColor: Colors.redAccent,
        ),
      );
      return;
    }

    setState(() => _submitting = true);

    await UniversityCloudRouter.selectAcademicTrack(
      college: _selectedCollege!,
      department: _selectedDepartment!,
      levelNumber: _selectedLevel,
    );

    final colCode = (_selectedCollege!['code'] ?? 'PHAR').toString();
    final colName = (_selectedCollege!['name_ar'] ?? '').toString();
    final depId = (_selectedDepartment!['id'] ?? '').toString();
    final depName = (_selectedDepartment!['name_ar'] ?? '').toString();
    final uniEmail = _emailCtrl.text.trim().isEmpty
        ? '$sid@su.edu.ye'
        : _emailCtrl.text.trim();

    bool isAdmin = false;
    bool isVipAdmin = false;
    String role = 'student';

    try {
      final existing = await UniversityCloudRouter.activeClient
          .from('students')
          .select()
          .eq('student_id', sid)
          .maybeSingle();

      if (existing != null) {
        isAdmin = existing['is_admin'] == true;
        isVipAdmin = existing['is_vip_admin'] == true;
        role = (existing['role'] ?? 'student').toString();
      }

      await UniversityCloudRouter.activeClient.from('students').upsert({
        'student_id': sid,
        'full_name': name,
        'gender': _selectedGender,
        'practical_group': _selectedGroup,
        'university_email': uniEmail,
        'college_code': colCode,
        'college_name': colName,
        'department_id': depId,
        'department_name': depName,
        'level_number': _selectedLevel,
        'role': role,
      }, onConflict: 'student_id');
    } catch (_) {}

    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('is_logged_in', true);
    await prefs.setString('student_id', sid);
    await prefs.setString('student_name', name);
    await prefs.setString('student_gender', _selectedGender);
    await prefs.setString('practical_group', _selectedGroup);
    await prefs.setString('university_email', uniEmail);
    await prefs.setBool('is_admin', isAdmin);
    await prefs.setBool('is_vip_admin', isVipAdmin);
    await prefs.setString('user_role', role);

    await AppPrefs.updateCloudAssets(
      activeLevel: '$depName — المستوى $_selectedLevel',
    );

    if (mounted) {
      setState(() => _submitting = false);
      widget.onCompleted();
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? AppPrefs.darkCardBg : Colors.white;
    const primary = AppPrefs.pharmaPrimary;
    final maxLevels = (_selectedDepartment?['levels_count'] as num?)?.toInt() ?? 5;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: isDark ? AppPrefs.darkScaffoldBg : AppPrefs.pharmaScaffoldBg,
        body: SafeArea(
          child: _loadingColleges
              ? const Center(child: CircularProgressIndicator())
              : ListView(
                  padding: const EdgeInsets.all(20),
                  children: [
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: primary.withOpacity(0.12),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.account_balance_rounded,
                          size: 48, color: primary),
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'البوابة الجامعية الذكية الموحدة',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 21, fontWeight: FontWeight.w900),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'اختر كليتك وتخصصك الأكاديمي للوصول إلى موادك وجدولك',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.grey, fontSize: 13),
                    ),
                    const SizedBox(height: 20),

                    Card(
                      color: cardBg,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(22)),
                      child: Padding(
                        padding: const EdgeInsets.all(18),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // 1. اختيار الكلية
                            DropdownButtonFormField>(
                              value: _selectedCollege,
                              isExpanded: true,
                              decoration: InputDecoration(
                                labelText: 'الكلية',
                                prefixIcon: const Icon(Icons.school_rounded, color: primary),
                                border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(14)),
                              ),
                              items: _colleges.map((c) {
                                final map = Map<String, dynamic>.from(c as Map);
                                return DropdownMenuItem(
                                  value: map,
                                  child: Text((map['name_ar'] ?? '').toString()),
                                );
                              }).toList(),
                              onChanged: (val) {
                                if (val != null) _onCollegeChanged(val);
                              },
                            ),
                            const SizedBox(height: 12),

                            // 2. اختيار التخصص / القسم
                            DropdownButtonFormField>(
                              value: _selectedDepartment,
                              isExpanded: true,
                              decoration: InputDecoration(
                                labelText: 'التخصص / القسم العلمي',
                                prefixIcon: const Icon(Icons.category_rounded, color: primary),
                                border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(14)),
                              ),
                              items: _departments.map((d) {
                                final map = Map<String, dynamic>.from(d as Map);
                                return DropdownMenuItem(
                                  value: map,
                                  child: Text((map['name_ar'] ?? '').toString()),
                                );
                              }).toList(),
                              onChanged: (val) {
                                if (val != null) {
                                  setState(() {
                                    _selectedDepartment = val;
                                    _selectedLevel = 1;
                                  });
                                }
                              },
                            ),
                            const SizedBox(height: 12),

                            // 3. اختيار المستوى الدراسي
                            DropdownButtonFormField<int>(
                              value: _selectedLevel,
                              decoration: InputDecoration(
                                labelText: 'المستوى الدراسي',
                                prefixIcon: const Icon(Icons.stairs_rounded, color: primary),
                                border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(14)),
                              ),
                              items: List.generate(maxLevels, (i) => i + 1)
                                  .map((lvl) => DropdownMenuItem(
                                        value: lvl,
                                        child: Text('المستوى $lvl'),
                                      ))
                                  .toList(),
                              onChanged: (val) {
                                if (val != null) setState(() => _selectedLevel = val);
                              },
                            ),
                            const Divider(height: 26),

                            // 4. بيانات الطالب
                            TextField(
                              controller: _nameCtrl,
                              decoration: InputDecoration(
                                labelText: 'الاسم الكامل للطالب / الطالبة',
                                prefixIcon: const Icon(Icons.person_rounded),
                                border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(14)),
                              ),
                            ),
                            const SizedBox(height: 12),
                            TextField(
                              controller: _idCtrl,
                              keyboardType: TextInputType.number,
                              decoration: InputDecoration(
                                labelText: 'رقم القيد الجامعي',
                                prefixIcon: const Icon(Icons.badge_rounded),
                                border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(14)),
                              ),
                            ),
                            const SizedBox(height: 14),

                            // 5. الشطر الدراسي
                            Row(
                              children: [
                                Expanded(
                                  child: ChoiceChip(
                                    label: const Center(child: Text('شطر الطلاب')),
                                    selected: _selectedGender == 'male',
                                    selectedColor: primary,
                                    labelStyle: TextStyle(
                                      color: _selectedGender == 'male' ? Colors.white : null,
                                      fontWeight: FontWeight.bold,
                                    ),
                                    onSelected: (_) => setState(() => _selectedGender = 'male'),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: ChoiceChip(
                                    label: const Center(child: Text('شطر الطالبات')),
                                    selected: _selectedGender == 'female',
                                    selectedColor: Colors.pink.shade600,
                                    labelStyle: TextStyle(
                                      color: _selectedGender == 'female' ? Colors.white : null,
                                      fontWeight: FontWeight.bold,
                                    ),
                                    onSelected: (_) => setState(() => _selectedGender = 'female'),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),

                            // 6. مجموعة العملي
                            Row(
                              children: ['A', 'B', 'C', 'D'].map((g) {
                                final sel = _selectedGroup == g;
                                return Expanded(
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 3),
                                    child: ChoiceChip(
                                      label: Center(child: Text('مجموعة $g', style: const TextStyle(fontSize: 11.5))),
                                      selected: sel,
                                      selectedColor: primary,
                                      labelStyle: TextStyle(
                                        color: sel ? Colors.white : null,
                                        fontWeight: FontWeight.bold,
                                      ),
                                      onSelected: (_) => setState(() => _selectedGroup = g),
                                    ),
                                  ),
                                );
                              }).toList(),
                            ),
                            const SizedBox(height: 18),

                            SizedBox(
                              height: 50,
                              child: ElevatedButton.icon(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: primary,
                                  foregroundColor: Colors.white,
                                  shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(14)),
                                ),
                                icon: _submitting
                                    ? const SizedBox(
                                        width: 18,
                                        height: 18,
                                        child: CircularProgressIndicator(
                                            strokeWidth: 2, color: Colors.white),
                                      )
                                    : const Icon(Icons.login_rounded),
                                label: const Text(
                                  'الدخول إلى بوابة الكلية',
                                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                                ),
                                onPressed: _submitting ? null : _submitRegistration,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}
