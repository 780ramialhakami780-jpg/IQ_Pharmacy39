import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../app_prefs.dart';
import '../attendance_radar.dart';
import '../services/notification_service.dart';
import '../services/offline_attendance_service.dart';

class AdminPanelSelectorScreen extends StatefulWidget {
  const AdminPanelSelectorScreen({super.key});

  @override
  State<AdminPanelSelectorScreen> createState() =>
      _AdminPanelSelectorScreenState();
}

class _AdminPanelSelectorScreenState extends State<AdminPanelSelectorScreen> {
  String _studentId = '';
  String _adminName = '';
  String _gender = 'male';
  bool _isAdmin = false;
  bool _isVipAdmin = false;

  String? _unlockedPanelType; // null | 'male' | 'female' | 'vip'
  String _pinMale = '3939';
  String _pinFemale = '3999';
  String _pinVip = '3900';

  @override
  void initState() {
    super.initState();
    _loadRoleAndPins();
  }

  Future<void> _loadRoleAndPins() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _studentId = prefs.getString('student_id') ?? '';
      _adminName = prefs.getString('student_name') ?? 'مشرف الدفعة';
      _gender = prefs.getString('student_gender') ?? 'male';
      _isAdmin = prefs.getBool('is_admin') ?? false;
      _isVipAdmin = prefs.getBool('is_vip_admin') ?? false;
      _pinMale = prefs.getString('cache_pin_male') ?? '3939';
      _pinFemale = prefs.getString('cache_pin_female') ?? '3999';
      _pinVip = prefs.getString('cache_pin_vip') ?? '3900';
      _unlockedPanelType = null;
    });

    try {
      final rows = await Supabase.instance.client
          .from('app_settings')
          .select('key, value')
          .inFilter('key', ['admin_pin_male', 'admin_pin_female', 'admin_pin_vip']);
      for (final r in rows) {
        final k = (r['key'] ?? '').toString();
        final v = (r['value'] ?? '').toString().trim();
        if (k == 'admin_pin_male' && v.isNotEmpty) {
          _pinMale = v;
          await prefs.setString('cache_pin_male', v);
        } else if (k == 'admin_pin_female' && v.isNotEmpty) {
          _pinFemale = v;
          await prefs.setString('cache_pin_female', v);
        } else if (k == 'admin_pin_vip' && v.isNotEmpty) {
          _pinVip = v;
          await prefs.setString('cache_pin_vip', v);
        }
      }
      if (mounted) setState(() {});
    } catch (_) {}
  }

  Future<void> _promptPinForPanel({
    required String panelType,
    required String panelTitle,
    required String expectedPin,
  }) async {
    if (panelType == 'vip' && !_isVipAdmin) return;
    if (panelType == 'male' && !_isVipAdmin && !(_isAdmin && _gender == 'male')) return;
    if (panelType == 'female' && !_isVipAdmin && !(_isAdmin && _gender == 'female')) return;

    final pinController = TextEditingController();
    final verified = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: AppPrefs.textDirection,
        child: AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Text('${AppPrefs.tr('دخول', 'Enter')} $panelTitle'),
          content: TextField(
            controller: pinController,
            keyboardType: TextInputType.number,
            obscureText: true,
            maxLength: 8,
            decoration: InputDecoration(
              labelText: AppPrefs.tr('أدخل رمز الدخول الخاص باللوحة (PIN)', 'Enter Panel PIN Code'),
              prefixIcon: const Icon(Icons.pin_rounded),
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
                if (pinController.text.trim() == expectedPin) {
                  Navigator.pop(ctx, true);
                } else {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(AppPrefs.tr('❌ رمز الدخول غير صحيح أو لا تملك الصلاحية.', '❌ Invalid PIN or unauthorized.')),
                      backgroundColor: Colors.red,
                    ),
                  );
                }
              },
              child: Text(AppPrefs.tr('فتح اللوحة', 'Open Panel')),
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
      return Scaffold(
        body: Center(child: Text(AppPrefs.tr('هذه المنطقة مخصصة للمشرفين فقط.', 'This area is restricted to admins only.'))),
      );
    }

    if (_unlockedPanelType != null) {
      return _AdminWorkspaceScaffold(
        panelType: _unlockedPanelType!,
        adminId: _studentId,
        adminName: _adminName,
        isVipAdmin: _isVipAdmin,
        onLockBack: () => setState(() => _unlockedPanelType = null),
      );
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final canSeeVip = _isVipAdmin;
    final canSeeMale = _isVipAdmin || (_isAdmin && _gender == 'male');
    final canSeeFemale = _isVipAdmin || (_isAdmin && _gender == 'female');

    return Directionality(
      textDirection: AppPrefs.textDirection,
      child: Scaffold(
        backgroundColor: isDark ? AppPrefs.darkScaffoldBg : AppPrefs.pharmaScaffoldBg,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          title: Text(
            AppPrefs.tr('بوابة إدارة دفعة 39 (صناع الدواء)', 'Batch 39 Admin Portal (Sonaa Al-Dawa)'),
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
          ),
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
              child: Text(
                AppPrefs.tr('اختر لوحة الإدارة المطلوبة وأدخل رمزها الخاص:', 'Select the required admin panel and enter its PIN:'),
                style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.bold),
              ),
            ),
            const SizedBox(height: 8),
            Container(
              decoration: BoxDecoration(
                color: isDark ? AppPrefs.darkCardBg : Colors.white,
                borderRadius: BorderRadius.circular(22),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(isDark ? 0.22 : 0.04),
                    blurRadius: 10,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              child: Column(
                children: [
                  if (canSeeVip) ...[
                    _portalTile(
                      icon: Icons.workspace_premium_rounded,
                      iconBg: Colors.amber.shade700,
                      title: AppPrefs.tr('لوحة إدارة الدفعة العامة (VIP)', 'General Batch VIP Panel'),
                      subtitle: AppPrefs.tr('النشر العام للشطرين، التحديثات، الدعم، والأجهزة', 'Global publishing, updates, support & devices'),
                      onTap: () => _promptPinForPanel(
                        panelType: 'vip',
                        panelTitle: AppPrefs.tr('لوحة الإدارة العامة VIP', 'General VIP Panel'),
                        expectedPin: _pinVip,
                      ),
                    ),
                    if (canSeeMale || canSeeFemale)
                      Divider(height: 1, indent: 64, endIndent: 16, color: Colors.grey.withOpacity(0.16)),
                  ],
                  if (canSeeMale) ...[
                    _portalTile(
                      icon: Icons.school_rounded,
                      iconBg: AppPrefs.pharmaPrimary,
                      title: AppPrefs.tr('لوحة إدارة شطر الطلاب (بنين)', 'Male Section Admin Panel'),
                      subtitle: AppPrefs.tr('إعلانات ومواد وجدول وتحضير شطر الطلاب', 'Male section announcements, files, schedule & attendance'),
                      onTap: () => _promptPinForPanel(
                        panelType: 'male',
                        panelTitle: AppPrefs.tr('لوحة شطر الطلاب', 'Male Section Panel'),
                        expectedPin: _pinMale,
                      ),
                    ),
                    if (canSeeFemale)
                      Divider(height: 1, indent: 64, endIndent: 16, color: Colors.grey.withOpacity(0.16)),
                  ],
                  if (canSeeFemale)
                    _portalTile(
                      icon: Icons.female_rounded,
                      iconBg: Colors.pink.shade600,
                      title: AppPrefs.tr('لوحة إدارة شطر الطالبات (بنات)', 'Female Section Admin Panel'),
                      subtitle: AppPrefs.tr('إعلانات ومواد وجدول وتحضير شطر الطالبات', 'Female section announcements, files, schedule & attendance'),
                      onTap: () => _promptPinForPanel(
                        panelType: 'female',
                        panelTitle: AppPrefs.tr('لوحة شطر الطالبات', 'Female Section Panel'),
                        expectedPin: _pinFemale,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _portalTile({
    required IconData icon,
    required Color iconBg,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      leading: Container(
        width: 42,
        height: 42,
        decoration: BoxDecoration(
          color: iconBg,
          borderRadius: BorderRadius.circular(13),
        ),
        child: Icon(icon, color: Colors.white, size: 22),
      ),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
      subtitle: Text(subtitle, style: const TextStyle(fontSize: 12, color: Colors.grey)),
      trailing: const Icon(Icons.lock_outline_rounded, color: Colors.grey),
      onTap: onTap,
    );
  }
}

class _AdminWorkspaceScaffold extends StatefulWidget {
  final String panelType; // 'male' | 'female' | 'vip'
  final String adminId;
  final String adminName;
  final bool isVipAdmin;
  final VoidCallback onLockBack;

  const _AdminWorkspaceScaffold({
    required this.panelType,
    required this.adminId,
    required this.adminName,
    required this.isVipAdmin,
    required this.onLockBack,
  });

  @override
  State<_AdminWorkspaceScaffold> createState() => _AdminWorkspaceScaffoldState();
}

class _AdminWorkspaceScaffoldState extends State<_AdminWorkspaceScaffold>
    with SingleTickerProviderStateMixin {
  late TabController _tabCtrl;
  bool _loading = false;
  late String _targetScope;

  List<Map<String, dynamic>> _subjects = [];
  List<Map<String, dynamic>> _announcements = [];
  List<Map<String, dynamic>> _materials = [];
  List<Map<String, dynamic>> _inquiries = [];
  List<Map<String, dynamic>> _calendarEvents = [];
  List<Map<String, dynamic>> _directoryItems = [];
  Map<String, dynamic> _localOfflineSessions = {};

  final _pollTitleCtrl = TextEditingController();
  final _pollOptionsCtrl = TextEditingController();
  final _pollDescCtrl = TextEditingController();
  final _pollImageCtrl = TextEditingController();
  final _pollLinkCtrl = TextEditingController();

  final _calDateCtrl = TextEditingController();
  final _calTitleCtrl = TextEditingController();
  final _urgentCtrl = TextEditingController();

  final _notifTitleCtrl = TextEditingController();
  final _notifBodyCtrl = TextEditingController();

  final _assignSubCtrl = TextEditingController();
  final _assignTitleCtrl = TextEditingController();
  final _assignDetailsCtrl = TextEditingController();
  final _assignDueCtrl = TextEditingController();

  final _subNameCtrl = TextEditingController();
  final _subDescCtrl = TextEditingController();

  String? _selectedSubjectId;
  final _lecNumCtrl = TextEditingController(text: '1');
  final _matTitleCtrl = TextEditingController();
  String _matType = 'PDF';
  final _matUrlCtrl = TextEditingController();

  final _refTitleCtrl = TextEditingController();
  final _refContentCtrl = TextEditingController();

  final _qTextCtrl = TextEditingController();
  final _qOptACtrl = TextEditingController();
  final _qOptBCtrl = TextEditingController();
  final _qOptCCtrl = TextEditingController();
  final _qOptDCtrl = TextEditingController();
  int _qCorrectIdx = 0;
  final _qExplCtrl = TextEditingController();

  String _schDay = 'السبت';
  final _schSlotCtrl = TextEditingController(text: 'المحاضرة الأولى');
  final _schTimeCtrl = TextEditingController(text: '08:00 - 10:00');
  final _schSubCtrl = TextEditingController();
  final _schHallCtrl = TextEditingController();
  final _schDocCtrl = TextEditingController();

  // VIP controls
  final _latestVerCtrl = TextEditingController();
  final _minVerCtrl = TextEditingController();
  final _pracDurCtrl = TextEditingController(text: '15');
  final _apkUrlCtrl = TextEditingController();
  final _releaseNotesCtrl = TextEditingController();
  final _userGuideUrlCtrl = TextEditingController();

  final _toneNameCtrl = TextEditingController();
  final _wpNameCtrl = TextEditingController();
  final _fontNameCtrl = TextEditingController();
  final _activeLevelCtrl = TextEditingController();
  final _dhikrTextCtrl = TextEditingController();

  final _unbindSearchCtrl = TextEditingController();
  Map<String, dynamic>? _foundStudentForUnbind;

  final _dirTitleCtrl = TextEditingController();
  final _dirValCtrl = TextEditingController();
  String _dirType = 'رابط';
  String _dirGender = 'all';

  bool get _isVipPanel => widget.panelType == 'vip' && widget.isVipAdmin;

  @override
  void initState() {
    super.initState();
    _targetScope = _isVipPanel ? 'all' : widget.panelType;
    _tabCtrl = TabController(length: _isVipPanel ? 6 : 5, vsync: this);
    _loadAdminData();
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    super.dispose();
  }

  bool _matchesPanelScope(Map<String, dynamic> item) {
    if (_isVipPanel) return true;
    final t = (item['target_gender'] ?? 'all').toString().trim().toLowerCase();
    return t == widget.panelType || t == 'all';
  }

  Future<void> _loadAdminData() async {
    setState(() => _loading = true);
    final client = Supabase.instance.client;

    try {
      final subs = await client.from('subjects').select().order('id');
      _subjects = subs.map((e) => Map<String, dynamic>.from(e)).where(_matchesPanelScope).toList();
      if (_subjects.isNotEmpty && _selectedSubjectId == null) {
        _selectedSubjectId = _subjects.first['id'].toString();
      }
    } catch (_) {}

    try {
      final anns = await client.from('announcements').select().order('id', ascending: false);
      _announcements = anns.map((e) => Map<String, dynamic>.from(e)).where(_matchesPanelScope).toList();
    } catch (_) {}

    try {
      final mats = await client.from('materials').select().order('id', ascending: false).limit(15);
      _materials = mats.map((e) => Map<String, dynamic>.from(e)).where(_matchesPanelScope).toList();
    } catch (_) {}

    try {
      final inqs = await client.from('assistant_inquiries').select().order('id', ascending: false);
      _inquiries = inqs.map((e) => Map<String, dynamic>.from(e)).where((item) {
        if (_isVipPanel) return true;
        return (item['gender'] ?? 'male').toString() == widget.panelType;
      }).toList();
    } catch (_) {}

    try {
      final settings = await client.from('app_settings').select('key, value');
      final Map<String, String> map = {
        for (final r in settings) (r['key'] ?? '').toString(): (r['value'] ?? '').toString()
      };
      _urgentCtrl.text = map['urgent_banner'] ?? '';
      _latestVerCtrl.text = map['latest_version'] ?? '1.6.0';
      _minVerCtrl.text = map['min_required_version'] ?? '1.5.0';
      _pracDurCtrl.text = map['practical_duration_minutes'] ?? '15';
      _apkUrlCtrl.text = map['apk_download_url'] ?? '';
      _releaseNotesCtrl.text = map['release_notes'] ?? '';
      _userGuideUrlCtrl.text = map['user_guide_pdf_url'] ?? '';
      _activeLevelCtrl.text = map['active_level_label'] ?? AppPrefs.activeLevelLabel;

      try {
        _calendarEvents = List<Map<String, dynamic>>.from(
          (jsonDecode(map['calendar_events'] ?? '[]') as List).map((e) => Map<String, dynamic>.from(e)),
        );
      } catch (_) {}

      try {
        _directoryItems = List<Map<String, dynamic>>.from(
          (jsonDecode(map['batch_directory'] ?? '[]') as List).map((e) => Map<String, dynamic>.from(e)),
        );
      } catch (_) {}
    } catch (_) {}

    _localOfflineSessions = await OfflineAttendanceService.instance.getAllLocalSessions();
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _upsertAppSetting(String key, String value) async {
    await Supabase.instance.client.from('app_settings').upsert({
      'key': key,
      'value': value,
    }, onConflict: 'key');
  }

  Future<String?> _pickAndUploadToStorage(String folder, List<String>? extensions) async {
    final res = await FilePicker.platform.pickFiles(
      type: extensions != null ? FileType.custom : FileType.any,
      allowedExtensions: extensions,
    );
    if (res == null || res.files.single.path == null) return null;

    final file = File(res.files.single.path!);
    final ext = file.path.split('.').last;
    final fileName = '${DateTime.now().millisecondsSinceEpoch}.$ext';
    final storagePath = '$folder/$fileName';

    await Supabase.instance.client.storage.from('materials').upload(storagePath, file);
    return Supabase.instance.client.storage.from('materials').getPublicUrl(storagePath);
  }

  void _snack(String msg, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: error ? Colors.red : AppPrefs.pharmaPrimary,
      ),
    );
  }

  Widget _scopeBadgeOrSelector() {
    if (!_isVipPanel) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: AppPrefs.pharmaPrimary.withOpacity(0.1),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            const Icon(Icons.lock_outline_rounded, size: 18, color: AppPrefs.pharmaPrimary),
            const SizedBox(width: 8),
            Text(
              widget.panelType == 'female'
                  ? AppPrefs.tr('النطاق: خاص بشطر الطالبات فقط', 'Scope: Female Section Only')
                  : AppPrefs.tr('النطاق: خاص بشطر الطلاب فقط', 'Scope: Male Section Only'),
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
            ),
          ],
        ),
      );
    }

    return DropdownButtonFormField<String>(
      value: _targetScope,
      decoration: InputDecoration(
        labelText: AppPrefs.tr('نطاق الظهور', 'Visibility Scope'),
        border: const OutlineInputBorder(),
      ),
      items: [
        DropdownMenuItem(value: 'all', child: Text(AppPrefs.tr('عام للشطرين (طلاب وطالبات)', 'All Sections (Male & Female)'))),
        DropdownMenuItem(value: 'male', child: Text(AppPrefs.tr('شطر الطلاب فقط', 'Male Section Only'))),
        DropdownMenuItem(value: 'female', child: Text(AppPrefs.tr('شطر الطالبات فقط', 'Female Section Only'))),
      ],
      onChanged: (v) {
        if (v != null) setState(() => _targetScope = v);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final title = _isVipPanel
        ? AppPrefs.tr('👑 لوحة إدارة الدفعة العامة (VIP)', '👑 General Batch VIP Panel')
        : (widget.panelType == 'female'
            ? AppPrefs.tr('لوحة إدارة شطر الطالبات', 'Female Section Admin Panel')
            : AppPrefs.tr('لوحة إدارة شطر الطلاب', 'Male Section Admin Panel'));

    return Directionality(
      textDirection: AppPrefs.textDirection,
      child: Scaffold(
        backgroundColor: isDark ? AppPrefs.darkScaffoldBg : AppPrefs.pharmaScaffoldBg,
        appBar: AppBar(
          backgroundColor: AppPrefs.pharmaPrimary,
          foregroundColor: Colors.white,
          title: Text(title, style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.bold)),
          actions: [
            IconButton(
              tooltip: AppPrefs.tr('تحديث البيانات', 'Refresh Data'),
              icon: const Icon(Icons.refresh_rounded),
              onPressed: _loadAdminData,
            ),
            IconButton(
              tooltip: AppPrefs.tr('قفل اللوحة والعودة للاختيار', 'Lock Panel'),
              icon: const Icon(Icons.lock_rounded),
              onPressed: widget.onLockBack,
            ),
          ],
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(42),
            child: TabBar(
              controller: _tabCtrl,
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              indicatorColor: Colors.amberAccent,
              indicatorWeight: 2.5,
              labelColor: Colors.white,
              unselectedLabelColor: Colors.white70,
              labelPadding: const EdgeInsets.symmetric(horizontal: 12),
              labelStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold),
              tabs: [
                Tab(height: 38, text: AppPrefs.tr('الإعلانات والتصويت', 'Announcements & Polls')),
                Tab(height: 38, text: AppPrefs.tr('المواد والمرجع العام', 'Subjects & Reference')),
                Tab(height: 38, text: AppPrefs.tr('بنك الأسئلة', 'Question Bank')),
                Tab(height: 38, text: AppPrefs.tr('الجدول وكشف الحضور', 'Schedule & Attendance')),
                Tab(height: 38, text: AppPrefs.tr('المساعد الذكي', 'Smart Assistant')),
                if (_isVipPanel)
                  Tab(height: 38, text: AppPrefs.tr('التحديث والدعم والأجهزة', 'Update, Support & Devices')),
              ],
            ),
          ),
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : TabBarView(
                controller: _tabCtrl,
                children: [
                  _buildAnnouncementsAndPollsTab(),
                  _buildSubjectsAndMaterialsTab(),
                  _buildQuestionBankTab(),
                  _buildScheduleAndAttendanceTab(),
                  _buildSmartAssistantTab(),
                  if (_isVipPanel) _buildVipSystemTab(),
                ],
              ),
      ),
    );
  }

  /// 1. تبويب الإعلانات والتصويت + المناسبات + الشريط العاجل + الإشعارات + التكاليف
  Widget _buildAnnouncementsAndPollsTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _sectionCard(
          title: AppPrefs.tr('📊 نشر إعلان أو تصويت دفعة في الشريط العلوي', '📊 Publish Announcement or Poll'),
          children: [
            TextField(
              controller: _pollTitleCtrl,
              decoration: InputDecoration(
                labelText: AppPrefs.tr('عنوان الإعلان أو سؤال التصويت (إلزامي)', 'Title or Poll Question (Required)'),
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _pollOptionsCtrl,
              maxLines: 3,
              decoration: InputDecoration(
                labelText: AppPrefs.tr('خيارات التصويت (اختياري - اكتب كل خيار في سطر مستقل)', 'Poll Options (Optional - one per line)'),
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _pollDescCtrl,
              decoration: InputDecoration(
                labelText: AppPrefs.tr('وصف تفصيلي (اختياري)', 'Detailed Description (Optional)'),
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _pollImageCtrl,
                    decoration: InputDecoration(
                      labelText: AppPrefs.tr('رابط الصورة (اختياري)', 'Image URL (Optional)'),
                      border: const OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(backgroundColor: AppPrefs.pharmaPrimary, foregroundColor: Colors.white),
                  icon: const Icon(Icons.upload_rounded, size: 18),
                  label: Text(AppPrefs.tr('رفع صورة', 'Upload')),
                  onPressed: () async {
                    final url = await _pickAndUploadToStorage('polls', ['png', 'jpg', 'jpeg', 'webp']);
                    if (url != null) setState(() => _pollImageCtrl.text = url);
                  },
                ),
              ],
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _pollLinkCtrl,
              decoration: InputDecoration(
                labelText: AppPrefs.tr('رابط خارجي لزر "فتح الرابط" (اختياري)', 'External Link (Optional)'),
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            _scopeBadgeOrSelector(),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              height: 46,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(backgroundColor: AppPrefs.pharmaPrimary, foregroundColor: Colors.white),
                icon: const Icon(Icons.publish_rounded),
                label: Text(AppPrefs.tr('نشر الإعلان / التصويت الآن', 'Publish Now'), style: const TextStyle(fontWeight: FontWeight.bold)),
                onPressed: () async {
                  if (_pollTitleCtrl.text.trim().isEmpty) return;
                  await Supabase.instance.client.from('announcements').insert({
                    'title': _pollTitleCtrl.text.trim(),
                    'poll_options': _pollOptionsCtrl.text.trim(),
                    'description': _pollDescCtrl.text.trim(),
                    'image_url': _pollImageCtrl.text.trim(),
                    'external_link': _pollLinkCtrl.text.trim(),
                    'target_gender': _targetScope,
                  });
                  _pollTitleCtrl.clear();
                  _pollOptionsCtrl.clear();
                  _pollDescCtrl.clear();
                  _snack(AppPrefs.tr('✅ تم نشر الإعلان / التصويت بنجاح', '✅ Published successfully'));
                  _loadAdminData();
                },
              ),
            ),
            if (_announcements.isNotEmpty) ...[
              const Divider(height: 24),
              Text(AppPrefs.tr('الإعلانات والتصويتات النشطة حالياً:', 'Active Announcements & Polls:'), style: const TextStyle(fontWeight: FontWeight.bold)),
              ..._announcements.map((a) => ListTile(
                    title: Text((a['title'] ?? '').toString(), style: const TextStyle(fontWeight: FontWeight.bold)),
                    trailing: IconButton(
                      icon: const Icon(Icons.delete_outline_rounded, color: Colors.red),
                      onPressed: () async {
                        await Supabase.instance.client.from('announcements').delete().eq('id', a['id']);
                        _loadAdminData();
                      },
                    ),
                  )),
            ],
          ],
        ),

        const SizedBox(height: 14),
        _sectionCard(
          title: AppPrefs.tr('🎉 إضافة مناسبة للتقويم الميلادي (تظهر مكان الترحيب)', '🎉 Add Calendar Occasion'),
          children: [
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _calDateCtrl,
                    decoration: InputDecoration(labelText: AppPrefs.tr('التاريخ (DD-MM-YYYY)', 'Date (DD-MM-YYYY)'), border: const OutlineInputBorder()),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 2,
                  child: TextField(
                    controller: _calTitleCtrl,
                    decoration: InputDecoration(labelText: AppPrefs.tr('نص المناسبة', 'Occasion Title'), border: const OutlineInputBorder()),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              icon: const Icon(Icons.event_available_rounded),
              label: Text(AppPrefs.tr('حفظ المناسبة في تقويم التطبيق', 'Save Occasion')),
              onPressed: () async {
                if (_calDateCtrl.text.trim().isEmpty || _calTitleCtrl.text.trim().isEmpty) return;
                _calendarEvents.add({'date': _calDateCtrl.text.trim(), 'title': _calTitleCtrl.text.trim()});
                await _upsertAppSetting('calendar_events', jsonEncode(_calendarEvents));
                _calDateCtrl.clear();
                _calTitleCtrl.clear();
                _snack(AppPrefs.tr('✅ تم حفظ المناسبة في التقويم', '✅ Occasion saved'));
                setState(() {});
              },
            ),
            ..._calendarEvents.map((ev) => ListTile(
                  title: Text(ev['title'] ?? ''),
                  subtitle: Text('${AppPrefs.tr('التاريخ:', 'Date:')} ${ev['date']}'),
                  trailing: IconButton(
                    icon: const Icon(Icons.delete_outline, color: Colors.red),
                    onPressed: () async {
                      _calendarEvents.remove(ev);
                      await _upsertAppSetting('calendar_events', jsonEncode(_calendarEvents));
                      setState(() {});
                    },
                  ),
                )),
          ],
        ),

        const SizedBox(height: 14),
        _sectionCard(
          title: AppPrefs.tr('🚨 شريط التنبيه العاجل أعلى الرئيسية', '🚨 Urgent Top Banner'),
          children: [
            TextField(
              controller: _urgentCtrl,
              decoration: InputDecoration(labelText: AppPrefs.tr('نص التنبيه العاجل', 'Urgent Banner Text'), border: const OutlineInputBorder()),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent, foregroundColor: Colors.white),
                    icon: const Icon(Icons.campaign_rounded),
                    label: Text(AppPrefs.tr('تثبيت التنبيه', 'Pin Banner')),
                    onPressed: () async {
                      await _upsertAppSetting('urgent_banner', _urgentCtrl.text.trim());
                      _snack(AppPrefs.tr('✅ تم تثبيت شريط التنبيه العاجل', '✅ Urgent banner pinned'));
                    },
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  icon: const Icon(Icons.visibility_off_rounded),
                  label: Text(AppPrefs.tr('إخفاء الشريط', 'Hide')),
                  onPressed: () async {
                    _urgentCtrl.clear();
                    await _upsertAppSetting('urgent_banner', '');
                    _snack(AppPrefs.tr('تم إخفاء شريط التنبيه', 'Banner hidden'));
                  },
                ),
              ],
            ),
          ],
        ),

        const SizedBox(height: 14),
        _sectionCard(
          title: AppPrefs.tr('📢 إرسال إشعار عام للدفعة (مع ربط التحضير)', '📢 Send Batch Notification'),
          children: [
            TextField(
              controller: _notifTitleCtrl,
              decoration: InputDecoration(labelText: AppPrefs.tr('عنوان الإشعار', 'Notification Title'), border: const OutlineInputBorder()),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _notifBodyCtrl,
              maxLines: 2,
              decoration: InputDecoration(labelText: AppPrefs.tr('نص الإشعار', 'Notification Body'), border: const OutlineInputBorder()),
            ),
            const SizedBox(height: 10),
            _scopeBadgeOrSelector(),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(backgroundColor: AppPrefs.pharmaPrimary, foregroundColor: Colors.white),
                icon: const Icon(Icons.send_rounded),
                label: Text(AppPrefs.tr('نشر الإشعار الآن', 'Send Notification')),
                onPressed: () async {
                  if (_notifTitleCtrl.text.trim().isEmpty) return;
                  final title = _notifTitleCtrl.text.trim();
                  final body = _notifBodyCtrl.text.trim();
                  final isRadarAlert = title.contains('تحضير') || body.contains('تحضير');
                  await NotificationService.sendPushNotification(
                    title: title,
                    body: body,
                    targetGender: _targetScope,
                    category: 'academic',
                    data: isRadarAlert ? {'route': 'attendance_open'} : null,
                  );
                  _notifTitleCtrl.clear();
                  _notifBodyCtrl.clear();
                  _snack(AppPrefs.tr('✅ تم إرسال الإشعار بنجاح', '✅ Notification sent'));
                },
              ),
            ),
          ],
        ),

        const SizedBox(height: 14),
        _sectionCard(
          title: AppPrefs.tr('📌 إضافة تكليف / واجب جديد', '📌 Add New Assignment'),
          children: [
            TextField(controller: _assignSubCtrl, decoration: InputDecoration(labelText: AppPrefs.tr('اسم المادة', 'Subject Name'), border: const OutlineInputBorder())),
            const SizedBox(height: 8),
            TextField(controller: _assignTitleCtrl, decoration: InputDecoration(labelText: AppPrefs.tr('عنوان التكليف', 'Assignment Title'), border: const OutlineInputBorder())),
            const SizedBox(height: 8),
            TextField(controller: _assignDetailsCtrl, decoration: InputDecoration(labelText: AppPrefs.tr('التفاصيل المطلوبة', 'Details'), border: const OutlineInputBorder())),
            const SizedBox(height: 8),
            TextField(controller: _assignDueCtrl, decoration: InputDecoration(labelText: AppPrefs.tr('موعد التسليم (YYYY-MM-DD)', 'Due Date (YYYY-MM-DD)'), border: const OutlineInputBorder())),
            const SizedBox(height: 10),
            _scopeBadgeOrSelector(),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                icon: const Icon(Icons.assignment_turned_in_rounded),
                label: Text(AppPrefs.tr('حفظ التكليف', 'Save Assignment')),
                onPressed: () async {
                  if (_assignTitleCtrl.text.trim().isEmpty) return;
                  await Supabase.instance.client.from('assignments').insert({
                    'subject_name': _assignSubCtrl.text.trim(),
                    'title': _assignTitleCtrl.text.trim(),
                    'details': _assignDetailsCtrl.text.trim(),
                    'due_date': _assignDueCtrl.text.trim(),
                    'target_gender': _targetScope,
                  });
                  _assignTitleCtrl.clear();
                  _assignDetailsCtrl.clear();
                  _snack(AppPrefs.tr('✅ تم حفظ التكليف', '✅ Assignment saved'));
                },
              ),
            ),
          ],
        ),
      ],
    );
  }

  /// 2. تبويب المواد والملفات وبطاقات المرجع العام
  Widget _buildSubjectsAndMaterialsTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _sectionCard(
          title: AppPrefs.tr('📚 إضافة مادة دراسية جديدة', '📚 Add New Subject'),
          children: [
            TextField(controller: _subNameCtrl, decoration: InputDecoration(labelText: AppPrefs.tr('اسم المادة (مثلاً: Pharmacology)', 'Subject Name'), border: const OutlineInputBorder())),
            const SizedBox(height: 8),
            TextField(controller: _subDescCtrl, decoration: InputDecoration(labelText: AppPrefs.tr('وصف مختصر أو اسم الدكتور', 'Description or Lecturer'), border: const OutlineInputBorder())),
            const SizedBox(height: 10),
            _scopeBadgeOrSelector(),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                icon: const Icon(Icons.add_circle_outline_rounded),
                label: Text(AppPrefs.tr('إضافة المادة', 'Add Subject')),
                onPressed: () async {
                  if (_subNameCtrl.text.trim().isEmpty) return;
                  await Supabase.instance.client.from('subjects').insert({
                    'name': _subNameCtrl.text.trim(),
                    'description': _subDescCtrl.text.trim(),
                    'target_gender': _targetScope,
                  });
                  _subNameCtrl.clear();
                  _subDescCtrl.clear();
                  _snack(AppPrefs.tr('✅ تمت إضافة المادة بنجاح', '✅ Subject added'));
                  _loadAdminData();
                },
              ),
            ),
          ],
        ),

        const SizedBox(height: 14),
        _sectionCard(
          title: AppPrefs.tr('📂 إضافة ملف أو محاضرة لمادة', '📂 Upload File or Lecture to Subject'),
          children: [
            if (_subjects.isNotEmpty)
              DropdownButtonFormField<String>(
                value: _selectedSubjectId,
                decoration: InputDecoration(labelText: AppPrefs.tr('اختر المادة', 'Select Subject'), border: const OutlineInputBorder()),
                items: _subjects.map((s) => DropdownMenuItem(value: s['id'].toString(), child: Text((s['name'] ?? '').toString()))).toList(),
                onChanged: (v) => setState(() => _selectedSubjectId = v),
              ),
            const SizedBox(height: 8),
            TextField(controller: _lecNumCtrl, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: AppPrefs.tr('رقم المحاضرة', 'Lecture Number'), border: const OutlineInputBorder())),
            const SizedBox(height: 8),
            TextField(controller: _matTitleCtrl, decoration: InputDecoration(labelText: AppPrefs.tr('عنوان الملف أو المحاضرة', 'File Title'), border: const OutlineInputBorder())),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              value: _matType,
              decoration: InputDecoration(labelText: AppPrefs.tr('نوع الملف (الامتداد)', 'File Type'), border: const OutlineInputBorder()),
              items: ['PDF', 'DOCX', 'PPTX', 'XLSX', 'MP3', 'MP4', 'JPG'].map((t) => DropdownMenuItem(value: t, child: Text(t))).toList(),
              onChanged: (v) {
                if (v != null) setState(() => _matType = v);
              },
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(controller: _matUrlCtrl, decoration: InputDecoration(labelText: AppPrefs.tr('رابط الملف المباشر أو ارفعه', 'Direct URL or Upload'), border: const OutlineInputBorder())),
                ),
                const SizedBox(width: 8),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(backgroundColor: AppPrefs.pharmaPrimary, foregroundColor: Colors.white),
                  icon: const Icon(Icons.upload_file_rounded, size: 18),
                  label: Text(AppPrefs.tr('رفع ملف', 'Upload')),
                  onPressed: () async {
                    final url = await _pickAndUploadToStorage('lectures', null);
                    if (url != null) setState(() => _matUrlCtrl.text = url);
                  },
                ),
              ],
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(backgroundColor: AppPrefs.pharmaPrimary, foregroundColor: Colors.white),
                icon: const Icon(Icons.save_rounded),
                label: Text(AppPrefs.tr('حفظ الملف في المادة', 'Save File')),
                onPressed: () async {
                  if (_selectedSubjectId == null || _matTitleCtrl.text.trim().isEmpty) return;
                  await Supabase.instance.client.from('materials').insert({
                    'subject_id': int.tryParse(_selectedSubjectId!) ?? _selectedSubjectId,
                    'lecture_number': int.tryParse(_lecNumCtrl.text.trim()) ?? 1,
                    'title': _matTitleCtrl.text.trim(),
                    'file_type': _matType,
                    'file_url': _matUrlCtrl.text.trim(),
                    'target_gender': _targetScope,
                  });
                  _matTitleCtrl.clear();
                  _matUrlCtrl.clear();
                  _snack(AppPrefs.tr('✅ تم حفظ الملف في المادة', '✅ File saved'));
                  _loadAdminData();
                },
              ),
            ),
            if (_materials.isNotEmpty) ...[
              const Divider(height: 24),
              Text(AppPrefs.tr('آخر الملفات المرفوعة في المواد:', 'Recent Uploaded Files:'), style: const TextStyle(fontWeight: FontWeight.bold)),
              ..._materials.map((m) => ListTile(
                    title: Text((m['title'] ?? '').toString(), style: const TextStyle(fontWeight: FontWeight.bold)),
                    subtitle: Text('${AppPrefs.tr('محاضرة', 'Lecture')} ${m['lecture_number'] ?? 1} • ${m['file_type'] ?? ''}'),
                    trailing: IconButton(
                      icon: const Icon(Icons.delete_outline, color: Colors.red),
                      onPressed: () async {
                        await Supabase.instance.client.from('materials').delete().eq('id', m['id']);
                        _loadAdminData();
                      },
                    ),
                  )),
            ],
          ],
        ),

        const SizedBox(height: 14),
        _sectionCard(
          title: AppPrefs.tr('📕 إضافة بطاقة مرجع سريع لمادة (حقيبة ليلة الامتحان)', '📕 Add Quick Reference Card'),
          children: [
            TextField(controller: _refTitleCtrl, decoration: InputDecoration(labelText: AppPrefs.tr('عنوان البطاقة', 'Card Title'), border: const OutlineInputBorder())),
            const SizedBox(height: 8),
            TextField(controller: _refContentCtrl, maxLines: 3, decoration: InputDecoration(labelText: AppPrefs.tr('المحتوى المختصر والقوانين أو الملاحظات', 'Content & Notes'), border: const OutlineInputBorder())),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(backgroundColor: AppPrefs.pharmaPrimary, foregroundColor: Colors.white),
                icon: const Icon(Icons.bookmark_add_rounded),
                label: Text(AppPrefs.tr('حفظ البطاقة في مرجع المادة', 'Save Reference Card')),
                onPressed: () async {
                  if (_refTitleCtrl.text.trim().isEmpty) return;
                  await Supabase.instance.client.from('reference_cards').insert({
                    'title': _refTitleCtrl.text.trim(),
                    'content': _refContentCtrl.text.trim(),
                    'target_gender': _targetScope,
                  });
                  _refTitleCtrl.clear();
                  _refContentCtrl.clear();
                  _snack(AppPrefs.tr('✅ تم حفظ بطاقة المرجع السريع', '✅ Reference card saved'));
                },
              ),
            ),
          ],
        ),
      ],
    );
  }

  /// 3. تبويب بنك الأسئلة
  Widget _buildQuestionBankTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _sectionCard(
          title: AppPrefs.tr('❓ إضافة سؤال جديد لبنك الأسئلة', '❓ Add New Question to Bank'),
          children: [
            if (_subjects.isNotEmpty)
              DropdownButtonFormField<String>(
                value: _selectedSubjectId,
                decoration: InputDecoration(labelText: AppPrefs.tr('اختر المادة', 'Select Subject'), border: const OutlineInputBorder()),
                items: _subjects.map((s) => DropdownMenuItem(value: s['id'].toString(), child: Text((s['name'] ?? '').toString()))).toList(),
                onChanged: (v) => setState(() => _selectedSubjectId = v),
              ),
            const SizedBox(height: 8),
            TextField(controller: _qTextCtrl, maxLines: 2, decoration: InputDecoration(labelText: AppPrefs.tr('نص السؤال', 'Question Text'), border: const OutlineInputBorder())),
            const SizedBox(height: 8),
            TextField(controller: _qOptACtrl, decoration: InputDecoration(labelText: AppPrefs.tr('الخيار الأول (A)', 'Option A'), border: const OutlineInputBorder())),
            const SizedBox(height: 8),
            TextField(controller: _qOptBCtrl, decoration: InputDecoration(labelText: AppPrefs.tr('الخيار الثاني (B)', 'Option B'), border: const OutlineInputBorder())),
            const SizedBox(height: 8),
            TextField(controller: _qOptCCtrl, decoration: InputDecoration(labelText: AppPrefs.tr('الخيار الثالث (C)', 'Option C'), border: const OutlineInputBorder())),
            const SizedBox(height: 8),
            TextField(controller: _qOptDCtrl, decoration: InputDecoration(labelText: AppPrefs.tr('الخيار الرابع (D)', 'Option D'), border: const OutlineInputBorder())),
            const SizedBox(height: 8),
            DropdownButtonFormField<int>(
              value: _qCorrectIdx,
              decoration: InputDecoration(labelText: AppPrefs.tr('الإجابة الصحيحة', 'Correct Answer'), border: const OutlineInputBorder()),
              items: [
                DropdownMenuItem(value: 0, child: Text(AppPrefs.tr('الخيار الأول (A)', 'Option A'))),
                DropdownMenuItem(value: 1, child: Text(AppPrefs.tr('الخيار الثاني (B)', 'Option B'))),
                DropdownMenuItem(value: 2, child: Text(AppPrefs.tr('الخيار الثالث (C)', 'Option C'))),
                DropdownMenuItem(value: 3, child: Text(AppPrefs.tr('الخيار الرابع (D)', 'Option D'))),
              ],
              onChanged: (v) {
                if (v != null) setState(() => _qCorrectIdx = v);
              },
            ),
            const SizedBox(height: 8),
            TextField(controller: _qExplCtrl, decoration: InputDecoration(labelText: AppPrefs.tr('توضيح الإجابة (اختياري)', 'Explanation (Optional)'), border: const OutlineInputBorder())),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              height: 46,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(backgroundColor: AppPrefs.pharmaPrimary, foregroundColor: Colors.white),
                icon: const Icon(Icons.check_circle_rounded),
                label: Text(AppPrefs.tr('حفظ السؤال في البنك', 'Save Question'), style: const TextStyle(fontWeight: FontWeight.bold)),
                onPressed: () async {
                  if (_selectedSubjectId == null || _qTextCtrl.text.trim().isEmpty) return;
                  await Supabase.instance.client.from('questions').insert({
                    'subject_id': int.tryParse(_selectedSubjectId!) ?? _selectedSubjectId,
                    'question_text': _qTextCtrl.text.trim(),
                    'options': [
                      _qOptACtrl.text.trim(),
                      _qOptBCtrl.text.trim(),
                      _qOptCCtrl.text.trim(),
                      _qOptDCtrl.text.trim(),
                    ],
                    'correct_index': _qCorrectIdx,
                    'explanation': _qExplCtrl.text.trim(),
                    'target_gender': _targetScope,
                  });
                  _qTextCtrl.clear();
                  _qOptACtrl.clear();
                  _qOptBCtrl.clear();
                  _qOptCCtrl.clear();
                  _qOptDCtrl.clear();
                  _qExplCtrl.clear();
                  _snack(AppPrefs.tr('✅ تم حفظ السؤال في بنك الأسئلة', '✅ Question saved'));
                },
              ),
            ),
          ],
        ),
      ],
    );
  }

  /// 4. تبويب الجدول وكشف الحضور الأوفلاين 100%
  Widget _buildScheduleAndAttendanceTab() {
    final targetSection = _isVipPanel ? 'male' : widget.panelType;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            gradient: const LinearGradient(colors: [Color(0xFF0A2E2A), Color(0xFF0F4C45)]),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.radar_rounded, color: Colors.tealAccent, size: 26),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      AppPrefs.tr('رادار التحضير السريع (نظري + مجموعات العملي A-D)', 'Quick Attendance Radar (Theory + Practical Groups)'),
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                AppPrefs.tr(
                  'يعمل محلياً 100% بدون إنترنت • يسجل المشرف كحاضر تلقائياً • يدعم توحيد كشوف المشرفين ومشاركتها لـ Excel.',
                  'Works 100% offline • Auto-registers supervisor • Supports merging rosters & Excel export.',
                ),
                style: const TextStyle(color: Colors.white70, fontSize: 12),
              ),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                height: 46,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(backgroundColor: Colors.tealAccent, foregroundColor: Colors.black),
                  icon: const Icon(Icons.play_arrow_rounded),
                  label: Text(AppPrefs.tr('فتح رادار التحضير الآن', 'Open Attendance Radar'), style: const TextStyle(fontWeight: FontWeight.bold)),
                  onPressed: () async {
                    final todayId = 'SESSION_${targetSection}_${DateTime.now().year}_${DateTime.now().month}_${DateTime.now().day}';
                    await OfflineAttendanceService.instance.startSupervisorSession(
                      sessionId: todayId,
                      subjectName: 'جلسة تحضير القاعة',
                      lectureType: 'نظري',
                      supervisorId: widget.adminId,
                      supervisorName: widget.adminName,
                      gender: targetSection,
                    );
                    if (!mounted) return;
                    await Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => AdminRadarScreen(
                          adminName: widget.adminName,
                          targetSection: targetSection,
                        ),
                      ),
                    );
                    _loadAdminData();
                  },
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: 14),
        _sectionCard(
          title: AppPrefs.tr('📋 ترتيب مجموعات العملي ووقت المحاضرة', '📋 Order Practical Groups & Duration'),
          children: [
            Text(
              AppPrefs.tr(
                'رتّب مجموعات العملي (A/B/C/D) ومدة المحاضرة واحفظها مباشرة في الجدول.',
                'Order practical groups (A/B/C/D) and duration and save directly to schedule.',
              ),
              style: const TextStyle(fontSize: 12.5, color: Colors.grey),
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                icon: const Icon(Icons.sort_rounded),
                label: Text(AppPrefs.tr('ترتيب مجموعات العملي والوقت الآن', 'Order Practical Groups Now')),
                onPressed: _showPracticalGroupOrderDialog,
              ),
            ),
          ],
        ),

        const SizedBox(height: 14),
        _sectionCard(
          title: AppPrefs.tr('📅 إضافة محاضرة إلى الجدول', '📅 Add Lecture to Schedule'),
          children: [
            DropdownButtonFormField<String>(
              value: _schDay,
              decoration: InputDecoration(labelText: AppPrefs.tr('اليوم', 'Day'), border: const OutlineInputBorder()),
              items: ['السبت', 'الأحد', 'الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس']
                  .map((d) => DropdownMenuItem(value: d, child: Text(d)))
                  .toList(),
              onChanged: (v) {
                if (v != null) setState(() => _schDay = v);
              },
            ),
            const SizedBox(height: 8),
            TextField(controller: _schSlotCtrl, decoration: InputDecoration(labelText: AppPrefs.tr('ترتيب المحاضرة أو رمز المجموعة', 'Slot or Group'), border: const OutlineInputBorder())),
            const SizedBox(height: 8),
            TextField(controller: _schTimeCtrl, decoration: InputDecoration(labelText: AppPrefs.tr('الوقت', 'Time'), border: const OutlineInputBorder())),
            const SizedBox(height: 8),
            TextField(controller: _schSubCtrl, decoration: InputDecoration(labelText: AppPrefs.tr('اسم المادة', 'Subject Name'), border: const OutlineInputBorder())),
            const SizedBox(height: 8),
            TextField(controller: _schHallCtrl, decoration: InputDecoration(labelText: AppPrefs.tr('القاعة', 'Hall'), border: const OutlineInputBorder())),
            const SizedBox(height: 8),
            TextField(controller: _schDocCtrl, decoration: InputDecoration(labelText: AppPrefs.tr('اسم الدكتور', 'Doctor Name'), border: const OutlineInputBorder())),
            const SizedBox(height: 10),
            _scopeBadgeOrSelector(),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(backgroundColor: AppPrefs.pharmaPrimary, foregroundColor: Colors.white),
                icon: const Icon(Icons.add_task_rounded),
                label: Text(AppPrefs.tr('إضافة للجدول', 'Add to Schedule')),
                onPressed: () async {
                  if (_schSubCtrl.text.trim().isEmpty) return;
                  await Supabase.instance.client.from('schedules').insert({
                    'day_name': _schDay,
                    'slot_label': _schSlotCtrl.text.trim(),
                    'time_range': _schTimeCtrl.text.trim(),
                    'subject_name': _schSubCtrl.text.trim(),
                    'hall': _schHallCtrl.text.trim(),
                    'doctor_name': _schDocCtrl.text.trim(),
                    'target_gender': _targetScope,
                  });
                  _schSubCtrl.clear();
                  _snack(AppPrefs.tr('✅ تمت إضافة المحاضرة إلى الجدول', '✅ Lecture added to schedule'));
                },
              ),
            ),
          ],
        ),

        const SizedBox(height: 14),
        _sectionCard(
          title: AppPrefs.tr('✅ كشوف الحضور المحلية وتوحيد الجلسات (أوفلاين 100%)', '✅ Local Offline Attendance Rosters'),
          children: [
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.merge_type_rounded, size: 18),
                    label: Text(AppPrefs.tr('دمج كشف مشرف', 'Merge Roster'), style: const TextStyle(fontSize: 12)),
                    onPressed: _showMergeSupervisorDialog,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(backgroundColor: AppPrefs.pharmaPrimary, foregroundColor: Colors.white),
                    icon: const Icon(Icons.copy_all_rounded, size: 18),
                    label: Text(AppPrefs.tr('نسخ لـ Excel', 'Copy for Excel'), style: const TextStyle(fontSize: 12)),
                    onPressed: () async {
                      if (_localOfflineSessions.isEmpty) {
                        _snack(AppPrefs.tr('لا توجد جلسات حضور محلية بعد', 'No local sessions yet'), error: true);
                        return;
                      }
                      final lastKey = _localOfflineSessions.keys.last;
                      final formatted = await OfflineAttendanceService.instance.formatUnifiedSheetForDoctor(lastKey);
                      await Clipboard.setData(ClipboardData(text: formatted));
                      _snack(AppPrefs.tr('✅ تم نسخ الكشف الموحد بصيغة جاهزة لـ Excel', '✅ Unified roster copied for Excel'));
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (_localOfflineSessions.isEmpty)
              Padding(
                padding: const EdgeInsets.all(12),
                child: Text(AppPrefs.tr('لا توجد سجلات حضور محلية مسجلة حالياً.', 'No local attendance records yet.'), style: const TextStyle(color: Colors.grey)),
              )
            else
              ..._localOfflineSessions.entries.map((entry) {
                final session = Map<String, dynamic>.from(entry.value as Map);
                final attendees = Map<String, dynamic>.from(session['attendees'] as Map? ?? {});
                return ListTile(
                  leading: const Icon(Icons.fact_check_rounded, color: Colors.green),
                  title: Text((session['subject_name'] ?? entry.key).toString(), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5)),
                  subtitle: Text('${AppPrefs.tr('عدد الحضور:', 'Attendees:')} ${attendees.length}'),
                  trailing: IconButton(
                    tooltip: AppPrefs.tr('مشاركة حزمة الجلسة للدمج', 'Share Session Package'),
                    icon: const Icon(Icons.share_rounded, color: AppPrefs.pharmaPrimary),
                    onPressed: () async {
                      final pkg = await OfflineAttendanceService.instance.exportSessionPackageForMerge(entry.key);
                      await Clipboard.setData(ClipboardData(text: pkg));
                      _snack(AppPrefs.tr('✅ تم نسخ حزمة الجلسة لمشاركتها مع المشرف الآخر', '✅ Session package copied'));
                    },
                  ),
                );
              }),
          ],
        ),
      ],
    );
  }

  Future<void> _showPracticalGroupOrderDialog() async {
    final groups = ['A', 'B', 'C', 'D'];
    String selectedDay = 'السبت';
    String duration = 'ساعة (60 دقيقة)';
    final subCtrl = TextEditingController();
    final hallCtrl = TextEditingController();

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => Directionality(
          textDirection: AppPrefs.textDirection,
          child: AlertDialog(
            title: Text(AppPrefs.tr('ترتيب مجموعات العملي ومدة المحاضرة', 'Order Practical Groups')),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<String>(
                    value: selectedDay,
                    decoration: InputDecoration(labelText: AppPrefs.tr('اليوم', 'Day')),
                    items: ['السبت', 'الأحد', 'الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس']
                        .map((d) => DropdownMenuItem(value: d, child: Text(d)))
                        .toList(),
                    onChanged: (v) => setDlg(() => selectedDay = v!),
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    value: duration,
                    decoration: InputDecoration(labelText: AppPrefs.tr('مدة كل مجموعة', 'Duration')),
                    items: ['ساعة (60 دقيقة)', 'ساعة ونصف (90 دقيقة)', 'ساعتين (120 دقيقة)']
                        .map((d) => DropdownMenuItem(value: d, child: Text(d)))
                        .toList(),
                    onChanged: (v) => setDlg(() => duration = v!),
                  ),
                  const SizedBox(height: 8),
                  TextField(controller: subCtrl, decoration: InputDecoration(labelText: AppPrefs.tr('اسم مادة العملي', 'Practical Subject'))),
                  const SizedBox(height: 8),
                  TextField(controller: hallCtrl, decoration: InputDecoration(labelText: AppPrefs.tr('المعمل / القاعة', 'Lab / Hall'))),
                  const SizedBox(height: 10),
                  ...List.generate(groups.length, (i) {
                    return ListTile(
                      dense: true,
                      title: Text('${AppPrefs.tr('الفترة', 'Slot')} ${i + 1}: ${AppPrefs.tr('مجموعة', 'Group')} ${groups[i]} ($duration)'),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (i > 0)
                            IconButton(
                              icon: const Icon(Icons.arrow_upward_rounded, size: 18),
                              onPressed: () {
                                setDlg(() {
                                  final tmp = groups[i - 1];
                                  groups[i - 1] = groups[i];
                                  groups[i] = tmp;
                                });
                              },
                            ),
                          if (i < groups.length - 1)
                            IconButton(
                              icon: const Icon(Icons.arrow_downward_rounded, size: 18),
                              onPressed: () {
                                setDlg(() {
                                  final tmp = groups[i + 1];
                                  groups[i + 1] = groups[i];
                                  groups[i] = tmp;
                                });
                              },
                            ),
                        ],
                      ),
                    );
                  }),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: Text(AppPrefs.tr('إلغاء', 'Cancel'))),
              ElevatedButton(
                onPressed: () async {
                  for (int i = 0; i < groups.length; i++) {
                    await Supabase.instance.client.from('schedules').insert({
                      'day_name': selectedDay,
                      'slot_label': 'مجموعة ${groups[i]} (الفترة ${i + 1})',
                      'time_range': duration,
                      'subject_name': subCtrl.text.trim().isEmpty ? 'معمل عملي' : subCtrl.text.trim(),
                      'hall': hallCtrl.text.trim(),
                      'target_gender': _targetScope,
                    });
                  }
                  if (ctx.mounted) Navigator.pop(ctx);
                  _snack(AppPrefs.tr('✅ تم حفظ ترتيب مجموعات العملي في الجدول', '✅ Practical group order saved'));
                },
                child: Text(AppPrefs.tr('حفظ الترتيب', 'Save Order')),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showMergeSupervisorDialog() async {
    final jsonCtrl = TextEditingController();
    await showDialog(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: AppPrefs.textDirection,
        child: AlertDialog(
          title: Text(AppPrefs.tr('توحيد كشف الجلسة (دمج كشف مشرف آخر)', 'Merge Supervisor Roster')),
          content: TextField(
            controller: jsonCtrl,
            maxLines: 4,
            decoration: InputDecoration(
              hintText: AppPrefs.tr('الصق هنا كود حزمة الجلسة المنسوخة...', 'Paste session package code here...'),
              border: const OutlineInputBorder(),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: Text(AppPrefs.tr('إلغاء', 'Cancel'))),
            ElevatedButton(
              onPressed: () async {
                try {
                  final added = await OfflineAttendanceService.instance
                      .mergeSupervisorSessionPayload(jsonCtrl.text.trim());
                  if (ctx.mounted) Navigator.pop(ctx);
                  _snack(AppPrefs.tr('✅ تم دمج الكشف بنجاح (أُضيف $added طالب دون تكرار)', '✅ Merged successfully (+$added students)'));
                  _loadAdminData();
                } catch (_) {
                  _snack(AppPrefs.tr('❌ صيغة حزمة الجلسة غير صالحة', '❌ Invalid session payload'), error: true);
                }
              },
              child: Text(AppPrefs.tr('دمج وتوحيد الآن', 'Merge Now')),
            ),
          ],
        ),
      ),
    );
  }

  /// 5. تبويب استفسارات المساعد الذكي
  Widget _buildSmartAssistantTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _sectionCard(
          title: _isVipPanel
              ? AppPrefs.tr('🤖 استفسارات المساعد الذكي (جميع الشطرين)', '🤖 Smart Assistant Inquiries (All)')
              : (widget.panelType == 'female'
                  ? AppPrefs.tr('🤖 استفسارات المساعد الذكي (شطر الطالبات)', '🤖 Smart Assistant (Female)')
                  : AppPrefs.tr('🤖 استفسارات المساعد الذكي (شطر الطلاب)', '🤖 Smart Assistant (Male)')),
          children: [
            if (_inquiries.isEmpty)
              Padding(
                padding: const EdgeInsets.all(20),
                child: Text(AppPrefs.tr('لا توجد استفسارات واردة حالياً.', 'No inquiries found.'), style: const TextStyle(color: Colors.grey)),
              )
            else
              ..._inquiries.map((inq) {
                final replyCtrl = TextEditingController(text: (inq['admin_reply'] ?? '').toString());
                return Card(
                  margin: const EdgeInsets.only(bottom: 12),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${inq['student_name']} (${inq['student_id']})',
                          style: const TextStyle(fontWeight: FontWeight.bold, color: AppPrefs.pharmaPrimary),
                        ),
                        const SizedBox(height: 6),
                        Text((inq['question_text'] ?? '').toString(), style: const TextStyle(fontSize: 14)),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: replyCtrl,
                                decoration: InputDecoration(
                                  hintText: AppPrefs.tr('اكتب رد المشرف على الاستفسار...', 'Write admin reply...'),
                                  border: const OutlineInputBorder(),
                                  isDense: true,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(backgroundColor: AppPrefs.pharmaPrimary, foregroundColor: Colors.white),
                              icon: const Icon(Icons.reply_rounded, size: 18),
                              label: Text(AppPrefs.tr('رد', 'Reply')),
                              onPressed: () async {
                                await Supabase.instance.client.from('assistant_inquiries').update({
                                  'admin_reply': replyCtrl.text.trim(),
                                  'status': 'answered',
                                }).eq('id', inq['id']);
                                _snack(AppPrefs.tr('✅ تم إرسال الرد للطالب', '✅ Reply sent'));
                              },
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              }),
          ],
        ),
      ],
    );
  }

  /// 6. تبويب التحديث والدعم والأجهزة (حصري لـ VIP فقط — يتضمن دليل الاستخدام)
  Widget _buildVipSystemTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // شعار الترويسة PNG
        _sectionCard(
          title: AppPrefs.tr('🎨 شعار الترويسة المطبوع في وسط الشاشة الرئيسية', '🎨 Main Header Official Logo (PNG)'),
          children: [
            Row(
              children: [
                Expanded(
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(backgroundColor: AppPrefs.pharmaPrimary, foregroundColor: Colors.white),
                    icon: const Icon(Icons.upload_rounded),
                    label: Text(AppPrefs.tr('اختيار ورفع شعار جديد (PNG شفاف)', 'Upload New Transparent PNG Logo')),
                    onPressed: () async {
                      final url = await _pickAndUploadToStorage('branding', ['png']);
                      if (url != null) {
                        await _upsertAppSetting('header_logo_url', url);
                        _snack(AppPrefs.tr('✅ تم تحديث شعار الترويسة لجميع الطلاب', '✅ Header logo updated'));
                      }
                    },
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  onPressed: () async {
                    await _upsertAppSetting('header_logo_url', '');
                    _snack(AppPrefs.tr('تمت استعادة الشعار الافتراضي', 'Default logo restored'));
                  },
                  child: Text(AppPrefs.tr('افتراضي', 'Default')),
                ),
              ],
            ),
          ],
        ),

        const SizedBox(height: 14),
        // إدارة دليل الاستخدام والتعليمات (مضاف إلى قسم التحديث والدعم والأجهزة في v1.6.0)
        _sectionCard(
          title: AppPrefs.tr('📖 دليل الاستخدام والتعليمات', '📖 User Guide & Instructions'),
          children: [
            Text(
              AppPrefs.tr(
                'ارفع ملف دليل الاستخدام المحدّث أو أدخل رابطه ليظهر للطلاب في قسم حول التطبيق ويُفتح مباشرة.',
                'Upload or link the updated User Guide file so students can open it directly from About App.',
              ),
              style: const TextStyle(fontSize: 12.5, color: Colors.grey),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _userGuideUrlCtrl,
                    decoration: InputDecoration(
                      labelText: AppPrefs.tr('رابط ملف دليل الاستخدام', 'User Guide File URL'),
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(backgroundColor: AppPrefs.pharmaPrimary, foregroundColor: Colors.white),
                  icon: const Icon(Icons.upload_file_rounded, size: 18),
                  label: Text(AppPrefs.tr('رفع الدليل', 'Upload')),
                  onPressed: () async {
                    final url = await _pickAndUploadToStorage('guides', ['pdf']);
                    if (url != null) {
                      setState(() => _userGuideUrlCtrl.text = url);
                      await _upsertAppSetting('user_guide_pdf_url', url);
                      _snack(AppPrefs.tr('✅ تم رفع وتحديث دليل الاستخدام بنجاح', '✅ User Guide uploaded & updated'));
                    }
                  },
                ),
              ],
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                icon: const Icon(Icons.save_rounded, size: 18),
                label: Text(AppPrefs.tr('حفظ رابط دليل الاستخدام', 'Save Guide URL')),
                onPressed: () async {
                  await _upsertAppSetting('user_guide_pdf_url', _userGuideUrlCtrl.text.trim());
                  _snack(AppPrefs.tr('✅ تم حفظ رابط دليل الاستخدام', '✅ Guide URL saved'));
                },
              ),
            ),
          ],
        ),

        const SizedBox(height: 14),
        // إدارة تحديثات البرنامج
        _sectionCard(
          title: AppPrefs.tr('🚀 إدارة تحديثات البرنامج (التحديث الداخلي)', '🚀 Software Update Management'),
          children: [
            Row(
              children: [
                Expanded(
                  child: TextField(controller: _latestVerCtrl, decoration: InputDecoration(labelText: AppPrefs.tr('أحدث إصدار متاح', 'Latest Version'), border: const OutlineInputBorder())),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(controller: _minVerCtrl, decoration: InputDecoration(labelText: AppPrefs.tr('الحد الأدنى الإجباري', 'Min Required Version'), border: const OutlineInputBorder())),
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextField(controller: _pracDurCtrl, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: AppPrefs.tr('مدة تحضير العملي بالدقائق', 'Practical Duration (mins)'), border: const OutlineInputBorder())),
            const SizedBox(height: 8),
            TextField(controller: _apkUrlCtrl, decoration: InputDecoration(labelText: AppPrefs.tr('رابط تحميل التحديث المباشر (APK)', 'APK Download URL'), border: const OutlineInputBorder())),
            const SizedBox(height: 8),
            TextField(controller: _releaseNotesCtrl, maxLines: 2, decoration: InputDecoration(labelText: AppPrefs.tr('ملاحظات وما الجديد في هذا التحديث', 'Release Notes'), border: const OutlineInputBorder())),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(backgroundColor: AppPrefs.pharmaPrimary, foregroundColor: Colors.white),
                icon: const Icon(Icons.system_update_alt_rounded),
                label: Text(AppPrefs.tr('حفظ إعدادات التحديث', 'Save Update Settings')),
                onPressed: () async {
                  await _upsertAppSetting('latest_version', _latestVerCtrl.text.trim());
                  await _upsertAppSetting('min_required_version', _minVerCtrl.text.trim());
                  await _upsertAppSetting('practical_duration_minutes', _pracDurCtrl.text.trim());
                  await _upsertAppSetting('apk_download_url', _apkUrlCtrl.text.trim());
                  await _upsertAppSetting('release_notes', _releaseNotesCtrl.text.trim());
                  _snack(AppPrefs.tr('✅ تم حفظ إعدادات التحديث الداخلي', '✅ Update settings saved'));
                },
              ),
            ),
          ],
        ),

        const SizedBox(height: 14),
        // إدارة الخلفيات والخطوط المخصصة
        _sectionCard(
          title: AppPrefs.tr('🎨 إدارة الخلفيات والخطوط المخصصة للدفعة', '🎨 Custom Batch Wallpapers & Fonts'),
          children: [
            Row(
              children: [
                Expanded(child: TextField(controller: _wpNameCtrl, decoration: InputDecoration(labelText: AppPrefs.tr('اسم الخلفية', 'Wallpaper Name'), border: const OutlineInputBorder(), isDense: true))),
                const SizedBox(width: 6),
                ElevatedButton(
                  onPressed: () async {
                    final url = await _pickAndUploadToStorage('wallpapers', ['png', 'jpg', 'jpeg', 'webp']);
                    if (url != null) {
                      final list = List<Map<String, dynamic>>.from(AppPrefs.customCloudWallpapers);
                      list.add({
                        'id': DateTime.now().millisecondsSinceEpoch,
                        'name': _wpNameCtrl.text.trim().isEmpty ? 'خلفية الدفعة' : _wpNameCtrl.text.trim(),
                        'url': url,
                      });
                      await _upsertAppSetting('custom_wallpapers', jsonEncode(list));
                      await AppPrefs.updateCloudAssets(wallpapers: list);
                      _wpNameCtrl.clear();
                      _snack(AppPrefs.tr('✅ تمت إضافة الخلفية بنجاح', '✅ Wallpaper added'));
                      setState(() {});
                    }
                  },
                  child: Text(AppPrefs.tr('رفع خلفية', 'Upload')),
                ),
              ],
            ),
            const Divider(height: 22),
            Row(
              children: [
                Expanded(child: TextField(controller: _fontNameCtrl, decoration: InputDecoration(labelText: AppPrefs.tr('اسم الخط (.ttf / .otf)', 'Font Name (.ttf/.otf)'), border: const OutlineInputBorder(), isDense: true))),
                const SizedBox(width: 6),
                ElevatedButton(
                  onPressed: () async {
                    final url = await _pickAndUploadToStorage('fonts', ['ttf', 'otf']);
                    if (url != null && _fontNameCtrl.text.trim().isNotEmpty) {
                      final list = List<Map<String, dynamic>>.from(AppPrefs.customCloudFonts);
                      list.add({'id': DateTime.now().millisecondsSinceEpoch, 'name': _fontNameCtrl.text.trim(), 'url': url});
                      await _upsertAppSetting('custom_fonts', jsonEncode(list));
                      await AppPrefs.updateCloudAssets(fonts: list);
                      _fontNameCtrl.clear();
                      _snack(AppPrefs.tr('✅ تم رفع الخط بنجاح', '✅ Font uploaded'));
                      setState(() {});
                    }
                  },
                  child: Text(AppPrefs.tr('رفع خط', 'Upload')),
                ),
              ],
            ),
            const Divider(height: 22),
            TextField(controller: _activeLevelCtrl, decoration: InputDecoration(labelText: AppPrefs.tr('اسم المستوى والفصل الدراسي النشط', 'Active Level Label'), border: const OutlineInputBorder(), isDense: true)),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(child: TextField(controller: _dhikrTextCtrl, decoration: InputDecoration(labelText: AppPrefs.tr('إضافة ذكر للتنبيه الدوري', 'Add Dhikr Text'), border: const OutlineInputBorder(), isDense: true))),
                const SizedBox(width: 6),
                OutlinedButton(
                  onPressed: () async {
                    await _upsertAppSetting('active_level_label', _activeLevelCtrl.text.trim());
                    if (_dhikrTextCtrl.text.trim().isNotEmpty) {
                      NotificationService.customDhikrList.add(_dhikrTextCtrl.text.trim());
                      final serialized = NotificationService.customDhikrList.map((t) => {'text': t}).toList();
                      await _upsertAppSetting('custom_dhikr_list', jsonEncode(serialized));
                      _dhikrTextCtrl.clear();
                    }
                    _snack(AppPrefs.tr('✅ تم تحديث المستوى وباقة الأذكار', '✅ Level & Dhikr updated'));
                  },
                  child: Text(AppPrefs.tr('حفظ', 'Save')),
                ),
              ],
            ),
          ],
        ),

        const SizedBox(height: 14),
        // فك ارتباط هاتف طالب
        _sectionCard(
          title: AppPrefs.tr('📱 فك ارتباط هاتف طالب (محمي بكلمة مرور)', '📱 Unlink Student Device'),
          children: [
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _unbindSearchCtrl,
                    decoration: InputDecoration(labelText: AppPrefs.tr('رقم القيد أو اسم الطالب', 'Student ID or Name'), border: const OutlineInputBorder()),
                  ),
                ),
                const SizedBox(width: 8),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(backgroundColor: AppPrefs.pharmaPrimary, foregroundColor: Colors.white),
                  onPressed: () async {
                    final q = _unbindSearchCtrl.text.trim();
                    if (q.isEmpty) return;
                    final res = await Supabase.instance.client
                        .from('students')
                        .select()
                        .or('student_id.eq.$q,full_name.ilike.%$q%')
                        .limit(1)
                        .maybeSingle();
                    setState(() => _foundStudentForUnbind = res);
                    if (res == null) {
                      _snack(AppPrefs.tr('لم يتم العثور على طالب مطابق', 'No matching student found'), error: true);
                    }
                  },
                  child: Text(AppPrefs.tr('بحث', 'Search')),
                ),
              ],
            ),
            if (_foundStudentForUnbind != null) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.grey.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${_foundStudentForUnbind!['full_name'] ?? _foundStudentForUnbind!['name'] ?? ''}',
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                    ),
                    Text('${AppPrefs.tr('رقم القيد:', 'Student ID:')} ${_foundStudentForUnbind!['student_id']}'),
                    const SizedBox(height: 10),
                    if (_foundStudentForUnbind!['is_admin'] == true ||
                        _foundStudentForUnbind!['is_vip_admin'] == true)
                      Text(
                        AppPrefs.tr('⛔ حساب مشرف/ة محمي: لا يمكن فك ارتباط أي مشرف أو مشرفة.', '⛔ Protected Admin Account.'),
                        style: const TextStyle(color: Colors.red, fontWeight: FontWeight.bold, fontSize: 12.5),
                      )
                    else
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent, foregroundColor: Colors.white),
                          icon: const Icon(Icons.lock_open_rounded),
                          label: Text(AppPrefs.tr('فك ارتباط الجهاز (يتطلب كلمة المرور)', 'Unlink Device (Password Required)')),
                          onPressed: () => _confirmPasswordAndUnbindStudent(_foundStudentForUnbind!),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ],
        ),

        const SizedBox(height: 14),
        // إضافة عنصر لدليل المناديب والروابط
        _sectionCard(
          title: AppPrefs.tr('🔗 إضافة عنصر لدليل المناديب والروابط', '🔗 Add Directory Item'),
          children: [
            TextField(controller: _dirTitleCtrl, decoration: InputDecoration(labelText: AppPrefs.tr('العنوان', 'Title'), border: const OutlineInputBorder())),
            const SizedBox(height: 8),
            TextField(controller: _dirValCtrl, decoration: InputDecoration(labelText: AppPrefs.tr('الرقم أو الرابط', 'Phone or URL'), border: const OutlineInputBorder())),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              value: _dirType,
              decoration: InputDecoration(labelText: AppPrefs.tr('النوع', 'Type'), border: const OutlineInputBorder()),
              items: [
                DropdownMenuItem(value: 'رابط', child: Text(AppPrefs.tr('رابط إلكتروني', 'Link'))),
                DropdownMenuItem(value: 'هاتف', child: Text(AppPrefs.tr('رقم تواصل', 'Phone Number'))),
              ],
              onChanged: (v) => setState(() => _dirType = v!),
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              value: _dirGender,
              decoration: InputDecoration(labelText: AppPrefs.tr('يظهر لـ', 'Visible To'), border: const OutlineInputBorder()),
              items: [
                DropdownMenuItem(value: 'all', child: Text(AppPrefs.tr('الجميع (طلاب وطالبات)', 'All Students'))),
                DropdownMenuItem(value: 'male', child: Text(AppPrefs.tr('شطر الطلاب فقط', 'Male Section Only'))),
                DropdownMenuItem(value: 'female', child: Text(AppPrefs.tr('شطر الطالبات فقط', 'Female Section Only'))),
              ],
              onChanged: (v) => setState(() => _dirGender = v!),
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                icon: const Icon(Icons.add_link_rounded),
                label: Text(AppPrefs.tr('إضافة إلى الدليل', 'Add to Directory')),
                onPressed: () async {
                  if (_dirTitleCtrl.text.trim().isEmpty || _dirValCtrl.text.trim().isEmpty) return;
                  _directoryItems.add({
                    'title': _dirTitleCtrl.text.trim(),
                    'value': _dirValCtrl.text.trim(),
                    'type': _dirType,
                    'target_gender': _dirGender,
                  });
                  await _upsertAppSetting('batch_directory', jsonEncode(_directoryItems));
                  _dirTitleCtrl.clear();
                  _dirValCtrl.clear();
                  _snack(AppPrefs.tr('✅ تمت الإضافة إلى دليل الطلاب والروابط', '✅ Added to directory'));
                  setState(() {});
                },
              ),
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _confirmPasswordAndUnbindStudent(Map<String, dynamic> student) async {
    if (student['is_admin'] == true || student['is_vip_admin'] == true) {
      _snack(AppPrefs.tr('⛔ لا يمكن فك ارتباط حساب مشرف أو مشرفة.', '⛔ Cannot unlink admin account.'), error: true);
      return;
    }

    String expectedPass = '3900VIP';
    try {
      final row = await Supabase.instance.client
          .from('app_settings')
          .select('value')
          .eq('key', 'unbind_password')
          .maybeSingle();
      final dbPass = (row?['value'] ?? '').toString().trim();
      if (dbPass.isNotEmpty) expectedPass = dbPass;
    } catch (_) {}

    if (!mounted) return;
    final passCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: AppPrefs.textDirection,
        child: AlertDialog(
          title: Text(AppPrefs.tr('تأكيد كلمة مرور فك الارتباط', 'Confirm Unlink Password')),
          content: TextField(
            controller: passCtrl,
            obscureText: true,
            decoration: InputDecoration(
              labelText: AppPrefs.tr('أدخل كلمة المرور الخاصة بفك ارتباط الأجهزة', 'Enter device unlink password'),
              border: const OutlineInputBorder(),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(AppPrefs.tr('إلغاء', 'Cancel'))),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent, foregroundColor: Colors.white),
              onPressed: () {
                if (passCtrl.text.trim() == expectedPass) {
                  Navigator.pop(ctx, true);
                } else {
                  _snack(AppPrefs.tr('❌ كلمة مرور فك الارتباط غير صحيحة', '❌ Incorrect password'), error: true);
                }
              },
              child: Text(AppPrefs.tr('فك الارتباط الآن', 'Unlink Now')),
            ),
          ],
        ),
      ),
    );

    if (ok == true) {
      await Supabase.instance.client
          .from('students')
          .update({'device_id': null})
          .eq('student_id', student['student_id']);
      setState(() => _foundStudentForUnbind = null);
      _snack(AppPrefs.tr('✅ تم فك ارتباط هاتف الطالب بنجاح', '✅ Student device unlinked'));
    }
  }

  Widget _sectionCard({required String title, required List<Widget> children}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? AppPrefs.darkCardBg : Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(isDark ? 0.2 : 0.04),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: AppPrefs.pharmaPrimary)),
          const SizedBox(height: 12),
          ...children,
        ],
      ),
    );
  }
}
