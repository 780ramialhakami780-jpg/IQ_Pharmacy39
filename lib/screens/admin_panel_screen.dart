import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// لوحة إدارة الدفعة:
/// - فصل صارم للرتب واللوحات الثلاث:
///   1. لوحة شطر الطلاب (PIN: 3939)
///   2. لوحة شطر الطالبات (PIN: 3999)
///   3. لوحة الإدارة العامة VIP (PIN: 3900) -> مخفية تماماً إلا لحاملي رتبة is_vip_admin
/// - إلغاء الفتح التلقائي لأي لوحة: يتطلب اختيار اللوحة وإدخال الرمز يدوياً في كل مرة
class AdminPanelSelectorScreen extends StatefulWidget {
  const AdminPanelSelectorScreen({super.key});

  @override
  State<AdminPanelSelectorScreen> createState() =>
      _AdminPanelSelectorScreenState();
}

class _AdminPanelSelectorScreenState extends State<AdminPanelSelectorScreen> {
  String _gender = 'male';
  bool _isAdmin = false;
  bool _isVipAdmin = false;
  String? _unlockedPanelType; // null | 'male' | 'female' | 'vip'

  @override
  void initState() {
    super.initState();
    _loadRoleState();
  }

  Future<void> _loadRoleState() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _gender = prefs.getString('student_gender') ?? 'male';
      _isAdmin = prefs.getBool('is_admin') ?? false;
      _isVipAdmin = prefs.getBool('is_vip_admin') ?? false;
      _unlockedPanelType = null; // لا فتح تلقائي نهائياً
    });
  }

  Future<void> _promptPinForPanel({
    required String panelType,
    required String panelTitle,
    required String expectedPin,
  }) async {
    final pinController = TextEditingController();
    final verified = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          title: Text('دخول $panelTitle'),
          content: TextField(
            controller: pinController,
            keyboardType: TextInputType.number,
            obscureText: true,
            maxLength: 6,
            decoration: const InputDecoration(
              labelText: 'أدخل رمز الدخول الخاص باللوحة (PIN)',
              prefixIcon: Icon(Icons.pin_rounded),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء'),
            ),
            ElevatedButton(
              onPressed: () {
                if (pinController.text.trim() == expectedPin) {
                  Navigator.pop(ctx, true);
                } else {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('❌ رمز الدخول غير صحيح أو لا تملك الصلاحية.'),
                      backgroundColor: Colors.red,
                    ),
                  );
                }
              },
              child: const Text('فتح اللوحة'),
            ),
          ],
        ),
      ),
    );

    if (verified == true) {
      setState(() => _unlockedPanelType = panelType);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_isAdmin && !_isVipAdmin) {
      return const Scaffold(
        body: Center(child: Text('هذه المنطقة مخصصة للمشرفين فقط.')),
      );
    }

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: Text(_unlockedPanelType == null
              ? 'بوابة إدارة دفعة 39 (صناع الدواء)'
              : _unlockedPanelType == 'vip'
                  ? 'لوحة الإدارة العامة VIP'
                  : _unlockedPanelType == 'female'
                      ? 'لوحة إدارة شطر الطالبات'
                      : 'لوحة إدارة شطر الطلاب'),
          actions: [
            if (_unlockedPanelType != null)
              IconButton(
                icon: const Icon(Icons.lock_outline_rounded),
                tooltip: 'قفل اللوحة والعودة للاختيار',
                onPressed: () => setState(() => _unlockedPanelType = null),
              ),
          ],
        ),
        body: _unlockedPanelType == null
            ? _buildPanelSelectionList()
            : _buildUnlockedWorkspace(_unlockedPanelType!),
      ),
    );
  }

  Widget _buildPanelSelectionList() {
    final canSeeMale = _isVipAdmin || (_isAdmin && _gender == 'male');
    final canSeeFemale = _isVipAdmin || (_isAdmin && _gender == 'female');
    final canSeeVip = _isVipAdmin; // مخفية تماماً لغير أصحاب VIP

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const Text(
          'اختر لوحة الإدارة المطلوبة وأدخل رمزها الخاص:',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 16),
        if (canSeeMale)
          Card(
            child: ListTile(
              leading: const Icon(Icons.male_rounded, color: Colors.blue),
              title: const Text('لوحة إدارة شطر الطلاب'),
              subtitle: const Text('إدارة مواد وجدول وتحـضير شطر الطلاب'),
              trailing: const Icon(Icons.lock_rounded),
              onTap: () => _promptPinForPanel(
                panelType: 'male',
                panelTitle: 'لوحة شطر الطلاب',
                expectedPin: '3939',
              ),
            ),
          ),
        if (canSeeFemale)
          Card(
            child: ListTile(
              leading: const Icon(Icons.female_rounded, color: Colors.pink),
              title: const Text('لوحة إدارة شطر الطالبات'),
              subtitle: const Text('إدارة مواد وجدول وتحضير شطر الطالبات'),
              trailing: const Icon(Icons.lock_rounded),
              onTap: () => _promptPinForPanel(
                panelType: 'female',
                panelTitle: 'لوحة شطر الطالبات',
                expectedPin: '3999',
              ),
            ),
          ),
        if (canSeeVip)
          Card(
            color: Colors.amber.shade50,
            child: ListTile(
              leading: const Icon(Icons.workspace_premium_rounded,
                  color: Colors.amber),
              title: const Text('لوحة الإدارة العامة VIP'),
              subtitle: const Text(
                  'صلاحيات شاملة، التحديثات، فك ارتباط الأجهزة، وإدارة الرتب'),
              trailing: const Icon(Icons.lock_rounded),
              onTap: () => _promptPinForPanel(
                panelType: 'vip',
                panelTitle: 'لوحة الإدارة العامة VIP',
                expectedPin: '3900',
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildUnlockedWorkspace(String panelType) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        ListTile(
          leading: const Icon(Icons.radar_rounded, color: Colors.green),
          title: const Text('بدء جلسة تحضير أوفلاين (تحضير تلقائي للمشرف)'),
          subtitle: const Text(
              'يعمل محلياً 100% دون إنترنت مع إمكانية توحيد الكشف ومشاركته مع الدكتور'),
          onTap: () {},
        ),
        ListTile(
          leading: const Icon(Icons.merge_type_rounded, color: Colors.indigo),
          title: const Text('توحيد كشف الجلسة بين المشرفين ومشاركته'),
          subtitle: const Text('دمج كشوف المشرفين دون تكرار وتنسيقه لـ Excel'),
          onTap: () {},
        ),
        ListTile(
          leading: const Icon(Icons.support_agent_rounded, color: Colors.teal),
          title: Text(panelType == 'female'
              ? 'استفسارات المساعد الذكي (شطر الطالبات)'
              : 'استفسارات المساعد الذكي (شطر الطلاب)'),
          onTap: () {},
        ),
        if (panelType == 'vip')
          ListTile(
            leading:
                const Icon(Icons.phonelink_lock_rounded, color: Colors.deepOrange),
            title: const Text('طلبات فك ارتباط الأجهزة وإدارة المشرفين'),
            onTap: () {},
          ),
      ],
    );
  }
}
