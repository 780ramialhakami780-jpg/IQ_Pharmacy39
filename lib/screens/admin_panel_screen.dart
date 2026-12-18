import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../app_prefs.dart';
import '../attendance_radar.dart';
import '../services/notification_service.dart';
import '../services/offline_attendance_service.dart';
import '../services/university_cloud_router.dart';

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
  String _collegeName = 'كلية الصيدلة';
  String _departmentName = 'صيدلة عامة';
  int _levelNumber = 1;

  String? _unlockedPanelType;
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
      _collegeName = prefs.getString('college_name') ?? 'كلية الصيدلة';
      _departmentName = prefs.getString('department_name') ?? 'صيدلة عامة';
      _levelNumber = prefs.getInt('level_number') ?? 1;
      _pinMale = prefs.getString('cache_pin_male') ?? '3939';
      _pinFemale = prefs.getString('cache_pin_female') ?? '3999';
      _pinVip = prefs.getString('cache_pin_vip') ?? '3900';
      _unlockedPanelType = null;
    });

    try {
      final rows = await UniversityCloudRouter.activeClient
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
              labelText: AppPrefs.tr('أدخل رمز الدخول الخاص باللوحة (PIN)', 'Enter Panel PIN'),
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
                backgroundColor: AppPrefs.primaryColor,
                foregroundColor: Colors.white,
              ),
              onPressed: () {
                if (pinController.text.trim() == expectedPin) {
                  Navigator.pop(ctx, true);
                } else {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(AppPrefs.tr('❌ رمز الدخول غير صحيح أو لا تملك الصلاحية.', '❌ Invalid PIN or permission.')),
                      backgroundColor: Colors.red,
                    ),
                  );
                }
              },
              child: Text(AppPrefs.tr('فتح اللوحة', 'Unlock Panel')),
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
        body: Center(child: Text(AppPrefs.tr('هذه المنطقة مخصصة للمشرفين فقط.', 'Admins only area.'))),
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
        backgroundColor: AppPrefs.activeScaffoldBg,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          title: Text(
            '${AppPrefs.tr('بوابة إدارة', 'Admin Portal')} $_collegeName ($_departmentName - ${AppPrefs.tr('م', 'L')}$_levelNumber)',
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
          ),
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
              child: Text(
                AppPrefs.tr('اختر لوحة الإدارة المطلوبة وأدخل رمزها الخاص:', 'Select required admin panel and enter its PIN:'),
                style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.bold),
              ),
            ),
            const SizedBox(height: 8),
            Container(
              decoration: BoxDecoration(
                color: isDark ? AppPrefs.activeCardBg : Colors.white,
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
                      title: AppPrefs.tr('لوحة إدارة رئاسة الجامعة والدفعة العامة (VIP)', 'University & General VIP Panel'),
                      subtitle: AppPrefs.tr('إدارة الكليات والتخصصات، ترقية ونقل الطلاب، النشر العام، والأجهزة', 'Manage colleges, student promotion, announcements & devices'),
                      onTap: () => _promptPinForPanel(
                        panelType: 'vip',
                        panelTitle: AppPrefs.tr('لوحة الإدارة العامة VIP', 'VIP Admin Panel'),
                        expectedPin: _pinVip,
                      ),
                    ),
                    if (canSeeMale || canSeeFemale)
                      Divider(height: 1, indent: 64, endIndent: 16, color: Colors.grey.withOpacity(0.16)),
                  ],
                  if (canSeeMale) ...[
                    _portalTile(
                      icon: Icons.school_rounded,
                      iconBg: AppPrefs.primaryColor,
                      title: AppPrefs.tr('لوحة إدارة شطر الطلاب (بنين)', 'Male Section Admin Panel'),
                      subtitle: AppPrefs.tr('إعلانات ومواد وجدول وتحضير شطر الطلاب', 'Manage male section announcements, subjects & attendance'),
                      onTap: () => _promptPinForPanel(
                        panelType: 'male',
                        panelTitle: AppPrefs.tr('لوحة شطر الطلاب', 'Male Panel'),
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
                      subtitle: AppPrefs.tr('إعلانات ومواد وجدول وتحضير شطر الطالبات', 'Manage female section announcements, subjects & attendance'),
                      onTap: () => _promptPinForPanel(
                        panelType: 'female',
                        panelTitle: AppPrefs.tr('لوحة شطر الطالبات', 'Female Panel'),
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
    final boxSize = AppPrefs.scaledIconSize(42);
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      leading: Container(
        width: boxSize,
        height: boxSize,
        decoration: AppPrefs.iconBoxDecoration(iconBg, radius: 13),
        child: Icon(icon, color: AppPrefs.iconForegroundColor(iconBg), size: AppPrefs.scaledIconSize(22)),
      ),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
      subtitle: Text(subtitle, style: const TextStyle(fontSize: 12, color: Colors.grey)),
      trailing: const Icon(Icons.lock_outline_rounded, color: Colors.grey),
      onTap: onTap,
    );
  }
}

class _AdminWorkspaceScaffold extends StatefulWidget {
  final String panelType;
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

class _AdminWorkspaceScaffoldState extends State<_AdminWorkspaceScaffold> {
  bool _loading = false;
  bool _isSearching = false;
  bool _uploadingApk = false;
  String _searchQuery = '';
  final TextEditingController _searchCtrl = TextEditingController();

  late String _targetScope;

  String _collegeCode = 'PHAR';
  String _departmentId = 'PHAR_GEN';
  String _departmentName = 'صيدلة عامة';
  int _levelNumber = 1;

  List<Map<String, dynamic>> _subjects = [];
  List<Map<String, dynamic>> _announcements = [];
  List<Map<String, dynamic>> _materials = [];
  List<Map<String, dynamic>> _inquiries = [];
  List<Map<String, dynamic>> _calendarEvents = [];
  List<Map<String, dynamic>> _directoryItems = [];
  Map<String, dynamic> _localOfflineSessions = {};
  List<Map<String, dynamic>> _savedExcelReports = [];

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

  final _latestVerCtrl = TextEditingController();
  final _minVerCtrl = TextEditingController();
  final _pracDurCtrl = TextEditingController(text: '15');
  final _apkUrlCtrl = TextEditingController();
  final _releaseNotesCtrl = TextEditingController();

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

  final _newColNameCtrl = TextEditingController();
  final _newColCodeCtrl = TextEditingController();
  final _newDepNameCtrl = TextEditingController();
  final _newDepLevelsCtrl = TextEditingController(text: '5');

  bool get _isVipPanel => widget.panelType == 'vip' && widget.isVipAdmin;

  @override
  void initState() {
    super.initState();
    _targetScope = _isVipPanel ? 'all' : widget.panelType;
    _initScopeAndLoad();
  }

  Future<void> _initScopeAndLoad() async {
    final prefs = await SharedPreferences.getInstance();
    _collegeCode = prefs.getString('college_code') ?? 'PHAR';
    _departmentId = prefs.getString('department_id') ?? 'PHAR_GEN';
    _departmentName = prefs.getString('department_name') ?? 'صيدلة عامة';
    _levelNumber = prefs.getInt('level_number') ?? 1;
    await _loadAdminData();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  bool _matchesPanelScope(Map<String, dynamic> item) {
    if (_isVipPanel) return true;
    final t = (item['target_gender'] ?? 'all').toString().trim().toLowerCase();
    if (t != widget.panelType && t != 'all') return false;

    final itemDep = (item['department_id'] ?? '').toString().trim();
    if (itemDep.isNotEmpty &&
        itemDep != 'all' &&
        itemDep != 'default_pharm' &&
        _departmentId != 'default_pharm' &&
        itemDep != _departmentId) {
      return false;
    }

    final itemLvl = (item['level_number'] as num?)?.toInt() ?? 0;
    if (itemLvl > 0 && itemLvl != _levelNumber) {
      return false;
    }

    return true;
  }

  Future<void> _loadAdminData() async {
    setState(() => _loading = true);
    final client = UniversityCloudRouter.activeClient;
    final prefs = await SharedPreferences.getInstance();

    try {
      try {
        final rawSessions = await OfflineAttendanceService.instance.getAllLocalSessions();
        _localOfflineSessions = Map<String, dynamic>.from(rawSessions);
      } catch (_) {
        _localOfflineSessions = {};
      }

      try {
        final rawReports = prefs.getString('saved_attendance_excel_reports') ?? '[]';
        _savedExcelReports = (jsonDecode(rawReports) as List)
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
      } catch (_) {
        _savedExcelReports = [];
      }

      try {
        final subs = await client.from('subjects').select().order('id').timeout(const Duration(seconds: 8));
        _subjects = subs.map((e) => Map<String, dynamic>.from(e)).where(_matchesPanelScope).toList();
        final ids = _subjects.map((e) => e['id'].toString()).toSet();
        if (_subjects.isNotEmpty && (_selectedSubjectId == null || !ids.contains(_selectedSubjectId))) {
          _selectedSubjectId = _subjects.first['id'].toString();
        }
      } catch (_) {}

      try {
        final anns = await client.from('announcements').select().order('id', ascending: false).timeout(const Duration(seconds: 8));
        _announcements = anns.map((e) => Map<String, dynamic>.from(e)).where(_matchesPanelScope).toList();
      } catch (_) {}

      try {
        final mats = await client.from('materials').select().order('id', ascending: false).timeout(const Duration(seconds: 10));
        _materials = mats.map((e) => Map<String, dynamic>.from(e)).where(_matchesPanelScope).toList();
      } catch (_) {}

      try {
        final inqs = await client.from('assistant_inquiries').select().order('id', ascending: false).timeout(const Duration(seconds: 8));
        _inquiries = inqs.map((e) => Map<String, dynamic>.from(e)).where((item) {
          if (_isVipPanel) return true;
          return (item['gender'] ?? 'male').toString() == widget.panelType;
        }).toList();
      } catch (_) {}

      try {
        final settings = await client.from('app_settings').select('key, value').timeout(const Duration(seconds: 8));
        final Map<String, String> map = {
          for (final r in settings) (r['key'] ?? '').toString(): (r['value'] ?? '').toString()
        };
        _urgentCtrl.text = map['urgent_banner'] ?? '';
        _latestVerCtrl.text = map['latest_version'] ?? '2.9.2';
        _minVerCtrl.text = map['min_required_version'] ?? '2.9.0';
        _pracDurCtrl.text = map['practical_duration_minutes'] ?? '15';
        _apkUrlCtrl.text = map['apk_download_url'] ?? '';
        _releaseNotesCtrl.text = map['release_notes'] ?? '';
        _activeLevelCtrl.text = map['active_level_label'] ?? AppPrefs.activeLevelLabel;

        try {
          final rawCal = jsonDecode(map['calendar_events'] ?? '[]') as List;
          _calendarEvents = rawCal.map((e) => Map<String, dynamic>.from(e as Map)).toList();
        } catch (_) {}

        try {
          final rawDir = jsonDecode(map['batch_directory'] ?? '[]') as List;
          _directoryItems = rawDir.map((e) => Map<String, dynamic>.from(e as Map)).toList();
        } catch (_) {}
      } catch (_) {}
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _upsertAppSetting(String key, String value) async {
    await UniversityCloudRouter.activeClient.from('app_settings').upsert({
      'key': key,
      'value': value,
    }, onConflict: 'key');
  }

  Future<String?> _pickAndUploadToStorage(String folder, List<String>? extensions) async {
    final res = await FilePicker.platform.pickFiles(
      type: extensions != null ? FileType.custom : FileType.any,
      allowedExtensions: extensions,
      withData: kIsWeb,
    );
    if (res == null || res.files.isEmpty) return null;

    final picked = res.files.single;
    final ext = (picked.extension ?? picked.name.split('.').last).toLowerCase();
    final fileName = '${DateTime.now().millisecondsSinceEpoch}.$ext';
    final storagePath = '$folder/$fileName';

    if (kIsWeb) {
      final bytes = picked.bytes;
      if (bytes == null) return null;
      await UniversityCloudRouter.activeClient.storage.from('materials').uploadBinary(storagePath, bytes);
    } else {
      if (picked.path == null) return null;
      final file = File(picked.path!);
      await UniversityCloudRouter.activeClient.storage.from('materials').upload(storagePath, file);
    }
    return UniversityCloudRouter.activeClient.storage.from('materials').getPublicUrl(storagePath);
  }

  void _snack(String msg, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: error ? Colors.red : AppPrefs.primaryColor,
      ),
    );
  }

  Widget _scopeBadgeOrSelector() {
    if (!_isVipPanel) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: AppPrefs.primaryColor.withOpacity(0.1),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            Icon(Icons.lock_outline_rounded, size: 18, color: AppPrefs.primaryColor),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                widget.panelType == 'female'
                    ? '${AppPrefs.tr('النطاق:', 'Scope:')} $_departmentName (${AppPrefs.tr('م', 'L')}$_levelNumber) — ${AppPrefs.tr('شطر الطالبات', 'Female Section')}'
                    : '${AppPrefs.tr('النطاق:', 'Scope:')} $_departmentName (${AppPrefs.tr('م', 'L')}$_levelNumber) — ${AppPrefs.tr('شطر الطلاب', 'Male Section')}',
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
              ),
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
        DropdownMenuItem(value: 'all', child: Text(AppPrefs.tr('عام للشطرين (طلاب وطالبات)', 'Both Sections'))),
        DropdownMenuItem(value: 'male', child: Text(AppPrefs.tr('شطر الطلاب فقط', 'Male Section Only'))),
        DropdownMenuItem(value: 'female', child: Text(AppPrefs.tr('شطر الطالبات فقط', 'Female Section Only'))),
      ],
      onChanged: (v) {
        if (v != null) setState(() => _targetScope = v);
      },
    );
  }

  Widget _samsungGroupCard(BuildContext context, List<Widget> children) {
    if (children.isEmpty) return const SizedBox.shrink();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: isDark ? AppPrefs.activeCardBg : Colors.white,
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
        children: List.generate(children.length, (index) {
          return Column(
            children: [
              children[index],
              if (index < children.length - 1)
                Divider(
                  height: 1,
                  indent: 64,
                  endIndent: 16,
                  color: Colors.grey.withOpacity(0.16),
                ),
            ],
          );
        }),
      ),
    );
  }

  Widget _samsungNavTile({
    required IconData icon,
    required Color iconBg,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
    Widget? trailingBadge,
  }) {
    final boxSize = AppPrefs.scaledIconSize(42);
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
      leading: Container(
        width: boxSize,
        height: boxSize,
        decoration: AppPrefs.iconBoxDecoration(iconBg, radius: 13),
        child: Icon(
          icon,
          color: AppPrefs.iconForegroundColor(iconBg),
          size: AppPrefs.scaledIconSize(22),
        ),
      ),
      title: Text(
        title,
        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
      ),
      subtitle: Text(
        subtitle,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 12, color: Colors.grey),
      ),
      trailing: trailingBadge ??
          Icon(
            AppPrefs.isEnglish
                ? Icons.chevron_right_rounded
                : Icons.chevron_left_rounded,
            color: Colors.grey,
          ),
      onTap: onTap,
    );
  }

  bool _matchesAdminSearch(String title, String sub) {
    if (_searchQuery.isEmpty) return true;
    final q = _searchQuery.toLowerCase();
    return title.toLowerCase().contains(q) || sub.toLowerCase().contains(q);
  }

  void _openAdminSubPage(String title, Widget Function() bodyBuilder) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => _AdminSectionSubPage(
          title: title,
          onRefresh: _loadAdminData,
          bodyBuilder: bodyBuilder,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final primary = AppPrefs.primaryColor;
    final title = _isVipPanel
        ? AppPrefs.tr('لوحة إدارة رئاسة الجامعة والدفعة العامة (VIP)', 'University & VIP Admin Panel')
        : (widget.panelType == 'female'
            ? AppPrefs.tr('لوحة إدارة شطر الطالبات', 'Female Section Admin')
            : AppPrefs.tr('لوحة إدارة شطر الطلاب', 'Male Section Admin'));

    final group1 = <Widget>[
      if (_matchesAdminSearch(
        'الإعلانات والتصويت والتقويم',
        'نشر إعلانات الدفعة، التصويت، المناسبات، التنبيه العاجل، الإشعارات، والتكاليف',
      ))
        _samsungNavTile(
          icon: Icons.campaign_rounded,
          iconBg: const Color(0xFF00897B),
          title: AppPrefs.tr('الإعلانات والتصويت والتقويم', 'Announcements, Polls & Calendar'),
          subtitle: AppPrefs.tr('تبويبات مستقلة للإعلانات، المناسبات، التنبيه العاجل، الإشعارات والتكاليف', 'Separate tools for polls, calendar, urgent banner, alerts & tasks'),
          onTap: () => _openAdminSubPage(
            AppPrefs.tr('الإعلانات والتصويت والتقويم', 'Announcements, Polls & Calendar'),
            _buildAnnouncementsCategoryMenu,
          ),
        ),
    ];

    final group2 = <Widget>[
      if (_matchesAdminSearch(
        'المواد والمرجع العام',
        'إضافة المواد الدراسية، رفع المحاضرات والملفات، وبطاقات ليلة الامتحان',
      ))
        _samsungNavTile(
          icon: Icons.menu_book_rounded,
          iconBg: const Color(0xFF1E88E5),
          title: AppPrefs.tr('المواد والمرجع العام', 'Subjects & Quick Reference'),
          subtitle: AppPrefs.tr('إضافة المواد، رفع المحاضرات والملفات، وبطاقات المرجع السريع', 'Add subjects, upload files & exam night cards'),
          onTap: () => _openAdminSubPage(
            AppPrefs.tr('المواد والمرجع العام', 'Subjects & Quick Reference'),
            _buildSubjectsCategoryMenu,
          ),
        ),
      if (_matchesAdminSearch(
        'بنك الأسئلة',
        'إضافة أسئلة الاختيار من متعدد والتوضيحات العلمية للمواد',
      ))
        _samsungNavTile(
          icon: Icons.quiz_rounded,
          iconBg: const Color(0xFF8E24AA),
          title: AppPrefs.tr('بنك الأسئلة', 'Question Bank'),
          subtitle: AppPrefs.tr('إضافة أسئلة الاختيار من متعدد والتوضيحات العلمية للمواد', 'Add MCQs and explanations for subjects'),
          onTap: () => _openAdminSubPage(
            AppPrefs.tr('بنك الأسئلة', 'Question Bank'),
            _buildQuestionBankTab,
          ),
        ),
    ];

    final group3 = <Widget>[
      if (_matchesAdminSearch(
        'الجدول وكشف الحضور',
        'رادار التحضير السريع، كشوف Excel المعتمدة، ترتيب مجموعات العملي A-D، ودمج كشوف المشرفين',
      ))
        _samsungNavTile(
          icon: Icons.radar_rounded,
          iconBg: const Color(0xFF2E7D32),
          title: AppPrefs.tr('الجدول وكشف الحضور', 'Schedule & Attendance'),
          subtitle: '${AppPrefs.tr('رادار التحضير، كشوف Excel المعتمدة', 'Radar, Excel sheets')} (${_savedExcelReports.length})، ${AppPrefs.tr('والجدول', '& Schedule')}',
          onTap: () => _openAdminSubPage(
            AppPrefs.tr('الجدول وكشف الحضور', 'Schedule & Attendance'),
            _buildScheduleAndAttendanceCategoryMenu,
          ),
        ),
      if (_matchesAdminSearch(
        'المساعد الذكي واستفسارات الطلاب',
        'مراجعة استفسارات الطلاب والرد عليها مباشرة',
      ))
        _samsungNavTile(
          icon: Icons.support_agent_rounded,
          iconBg: const Color(0xFFEF6C00),
          title: AppPrefs.tr('المساعد الذكي واستفسارات الطلاب', 'Smart Assistant & Inquiries'),
          subtitle: '${AppPrefs.tr('استفسارات الطلاب الواردة والرد المباشر عليها', 'Student inquiries & replies')} (${_inquiries.length})',
          trailingBadge: _inquiries.isNotEmpty
              ? Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                  decoration: BoxDecoration(
                    color: Colors.orange.withOpacity(0.16),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    '${_inquiries.length}',
                    style: const TextStyle(
                      color: Colors.deepOrange,
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                    ),
                  ),
                )
              : null,
          onTap: () => _openAdminSubPage(
            AppPrefs.tr('المساعد الذكي واستفسارات الطلاب', 'Smart Assistant & Inquiries'),
            _buildSmartAssistantTab,
          ),
        ),
    ];

    final group4 = <Widget>[
      if (_isVipPanel &&
          _matchesAdminSearch(
            'التحديث والكليات والدعم والأجهزة (VIP)',
            'ترقية ونقل الطلاب بين المستويات والتخصصات، إدارة كليات الجامعة، شعار الترويسة، رفع ملف التحديث APK، وفك الارتباط',
          ))
        _samsungNavTile(
          icon: Icons.workspace_premium_rounded,
          iconBg: const Color(0xFFD81B60),
          title: AppPrefs.tr('التحديث والكليات والترقية والأجهزة (VIP)', 'Updates, Colleges, Promotion & Devices (VIP)'),
          subtitle: AppPrefs.tr('ترقية الدفعات ونقل التخصصات، الكليات، رفع APK، وفك الارتباط', 'Promote batches, transfer majors, colleges & APK updates'),
          onTap: () => _openAdminSubPage(
            AppPrefs.tr('إدارة الرئاسة والنظام (VIP)', 'University & VIP Management'),
            _buildVipCategoryMenu,
          ),
        ),
    ];

    return Directionality(
      textDirection: AppPrefs.textDirection,
      child: Scaffold(
        backgroundColor: AppPrefs.activeScaffoldBg,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          title: _isSearching
              ? TextField(
                  controller: _searchCtrl,
                  autofocus: true,
                  onChanged: (v) => setState(() => _searchQuery = v.trim()),
                  decoration: InputDecoration(
                    hintText: AppPrefs.tr('ابحث في أدوات الإدارة...', 'Search admin tools...'),
                    border: InputBorder.none,
                  ),
                )
              : Text(
                  title,
                  style: const TextStyle(fontSize: 17.5, fontWeight: FontWeight.bold),
                ),
          actions: [
            IconButton(
              tooltip: AppPrefs.tr('بحث في الإدارة', 'Search Admin'),
              icon: Icon(_isSearching ? Icons.close_rounded : Icons.search_rounded),
              onPressed: () {
                setState(() {
                  if (_isSearching) {
                    _isSearching = false;
                    _searchQuery = '';
                    _searchCtrl.clear();
                  } else {
                    _isSearching = true;
                  }
                });
              },
            ),
            IconButton(
              tooltip: AppPrefs.tr('تحديث البيانات', 'Refresh'),
              icon: const Icon(Icons.refresh_rounded),
              onPressed: _loadAdminData,
            ),
            IconButton(
              tooltip: AppPrefs.tr('قفل اللوحة والعودة للاختيار', 'Lock & Return'),
              icon: const Icon(Icons.lock_outline_rounded),
              onPressed: widget.onLockBack,
            ),
          ],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 28),
                children: [
                  if (_searchQuery.isEmpty)
                    _samsungGroupCard(context, [
                      ListTile(
                        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                        leading: CircleAvatar(
                          radius: 26,
                          backgroundColor: primary.withOpacity(0.15),
                          child: Icon(
                            _isVipPanel ? Icons.workspace_premium_rounded : Icons.verified_user_rounded,
                            color: _isVipPanel ? Colors.amber.shade800 : primary,
                            size: 28,
                          ),
                        ),
                        title: Text(
                          widget.adminName,
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15.5),
                        ),
                        subtitle: Text(
                          _isVipPanel
                              ? AppPrefs.tr('إدارة VIP العامة • صلاحية كاملة لكافة الكليات والأقسام', 'General VIP Admin • Full University Access')
                              : (widget.panelType == 'female'
                                  ? '${AppPrefs.tr('نطاق الإدارة:', 'Scope:')} $_departmentName (${AppPrefs.tr('م', 'L')}$_levelNumber) — ${AppPrefs.tr('طالبات', 'Female')}'
                                  : '${AppPrefs.tr('نطاق الإدارة:', 'Scope:')} $_departmentName (${AppPrefs.tr('م', 'L')}$_levelNumber) — ${AppPrefs.tr('طلاب', 'Male')}'),
                          style: const TextStyle(fontSize: 12, color: Colors.grey),
                        ),
                      ),
                    ]),
                  _samsungGroupCard(context, group1),
                  _samsungGroupCard(context, group2),
                  _samsungGroupCard(context, group3),
                  _samsungGroupCard(context, group4),
                ],
              ),
      ),
    );
  }

  /// قائمة أدوات «الإعلانات والتصويت والتقويم» كعناصر قابلة للضغط تفتح صفحة مستقلة
  Widget _buildAnnouncementsCategoryMenu() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _samsungGroupCard(context, [
          _samsungNavTile(
            icon: Icons.poll_rounded,
            iconBg: const Color(0xFF00897B),
            title: AppPrefs.tr('نشر إعلان أو تصويت دفعة', 'Publish Poll or Announcement'),
            subtitle: AppPrefs.tr('يظهر في الشريط العلوي للشاشة الرئيسية للطلاب', 'Appears in top home banner for students'),
            onTap: () => _openAdminSubPage(
              AppPrefs.tr('نشر إعلان أو تصويت دفعة', 'Publish Poll or Announcement'),
              () => ListView(padding: const EdgeInsets.all(16), children: [_buildPollFormCard()]),
            ),
          ),
          _samsungNavTile(
            icon: Icons.event_available_rounded,
            iconBg: const Color(0xFF1E88E5),
            title: AppPrefs.tr('إضافة مناسبة للتقويم الميلادي', 'Add Calendar Occasion'),
            subtitle: AppPrefs.tr('تظهر تلقائياً في ترويسة الترحيب في تاريخها', 'Shown in greeting badge on its date'),
            onTap: () => _openAdminSubPage(
              AppPrefs.tr('إضافة مناسبة للتقويم', 'Calendar Occasions'),
              () => ListView(padding: const EdgeInsets.all(16), children: [_buildCalendarFormCard()]),
            ),
          ),
          _samsungNavTile(
            icon: Icons.campaign_rounded,
            iconBg: Colors.redAccent,
            title: AppPrefs.tr('شريط التنبيه العاجل', 'Urgent Top Banner'),
            subtitle: AppPrefs.tr('تثبيت أو إخفاء تنبيه عاجل أعلى الرئيسية', 'Pin or hide urgent alert banner'),
            onTap: () => _openAdminSubPage(
              AppPrefs.tr('شريط التنبيه العاجل', 'Urgent Top Banner'),
              () => ListView(padding: const EdgeInsets.all(16), children: [_buildUrgentBannerCard()]),
            ),
          ),
          _samsungNavTile(
            icon: Icons.notifications_active_rounded,
            iconBg: const Color(0xFFF59E0B),
            title: AppPrefs.tr('إرسال إشعار عام للدفعة', 'Send Push Notification'),
            subtitle: AppPrefs.tr('إرسال إشعار فوري لهواتف الطلاب مع ربط التحضير', 'Send instant push alert to student phones'),
            onTap: () => _openAdminSubPage(
              AppPrefs.tr('إرسال إشعار عام للدفعة', 'Send Push Notification'),
              () => ListView(padding: const EdgeInsets.all(16), children: [_buildPushNotifFormCard()]),
            ),
          ),
          _samsungNavTile(
            icon: Icons.assignment_turned_in_rounded,
            iconBg: const Color(0xFF5C6BC0),
            title: AppPrefs.tr('إضافة تكليف / واجب جديد', 'Add New Assignment'),
            subtitle: AppPrefs.tr('إضافة واجب دراسي وتحديد موعد التسليم', 'Add assignment & due date'),
            onTap: () => _openAdminSubPage(
              AppPrefs.tr('إضافة تكليف / واجب جديد', 'Add New Assignment'),
              () => ListView(padding: const EdgeInsets.all(16), children: [_buildAssignmentFormCard()]),
            ),
          ),
        ]),
      ],
    );
  }

  /// قائمة أدوات «المواد والمرجع العام» كعناصر قابلة للضغط
  Widget _buildSubjectsCategoryMenu() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _samsungGroupCard(context, [
          _samsungNavTile(
            icon: Icons.library_add_rounded,
            iconBg: const Color(0xFF1E88E5),
            title: AppPrefs.tr('إضافة مادة دراسية جديدة', 'Add New Subject'),
            subtitle: AppPrefs.tr('إدراج مقرر جديد في قائمة مواد الشطر', 'Add a new course to section subjects'),
            onTap: () => _openAdminSubPage(
              AppPrefs.tr('إضافة مادة دراسية جديدة', 'Add New Subject'),
              () => ListView(padding: const EdgeInsets.all(16), children: [_buildAddSubjectCard()]),
            ),
          ),
          _samsungNavTile(
            icon: Icons.upload_file_rounded,
            iconBg: const Color(0xFF00897B),
            title: AppPrefs.tr('رفع محاضرة أو ملف لمادة', 'Upload Lecture or File'),
            subtitle: AppPrefs.tr('رفع PDF, Word, Excel, PowerPoint أو روابط صوتية ومرئية', 'Upload documents or media links to a subject'),
            onTap: () => _openAdminSubPage(
              AppPrefs.tr('رفع محاضرة أو ملف لمادة', 'Upload Lecture or File'),
              () => ListView(padding: const EdgeInsets.all(16), children: [_buildUploadMaterialCard()]),
            ),
          ),
          _samsungNavTile(
            icon: Icons.bookmark_add_rounded,
            iconBg: const Color(0xFFF59E0B),
            title: AppPrefs.tr('إضافة بطاقة مرجع سريع (ليلة الامتحان)', 'Add Quick Reference Card'),
            subtitle: AppPrefs.tr('تلخيصات وقوانين سريعة تظهر في حقيبة ليلة الامتحان', 'Summaries & formulas for Exam Night Bag'),
            onTap: () => _openAdminSubPage(
              AppPrefs.tr('إضافة بطاقة مرجع سريع', 'Add Quick Reference Card'),
              () => ListView(padding: const EdgeInsets.all(16), children: [_buildReferenceCardForm()]),
            ),
          ),
        ]),
      ],
    );
  }

  /// قائمة أدوات «الجدول وكشف الحضور» كعناصر قابلة للضغط
  Widget _buildScheduleAndAttendanceCategoryMenu() {
    final targetSection = _isVipPanel ? 'male' : widget.panelType;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _samsungGroupCard(context, [
          _samsungNavTile(
            icon: Icons.radar_rounded,
            iconBg: const Color(0xFF2E7D32),
            title: AppPrefs.tr('تشغيل رادار التحضير السريع', 'Launch Attendance Radar'),
            subtitle: AppPrefs.tr('تحضير معزول بالتخصص والمستوى + كود متغير + مسح QR', 'Department & level isolated radar, PIN & QR'),
            onTap: () async {
              await Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => AdminRadarScreen(
                    adminName: widget.adminName,
                    targetSection: targetSection,
                  ),
                ),
              );
              await _loadAdminData();
            },
          ),
          _samsungNavTile(
            icon: Icons.table_view_rounded,
            iconBg: const Color(0xFF00897B),
            title: '${AppPrefs.tr('كشوف الحضور المعتمدة (Excel)', 'Approved Excel Sheets')} (${_savedExcelReports.length})',
            subtitle: AppPrefs.tr('استعراض ومشاركة كشوف الحضور المصدّرة بصيغة Excel', 'View and share exported Excel attendance sheets'),
            onTap: () => _openAdminSubPage(
              AppPrefs.tr('كشوف الحضور المعتمدة (Excel)', 'Approved Excel Sheets'),
              () => ListView(padding: const EdgeInsets.all(16), children: [_buildSavedExcelReportsCard()]),
            ),
          ),
          _samsungNavTile(
            icon: Icons.merge_type_rounded,
            iconBg: const Color(0xFF1565C0),
            title: AppPrefs.tr('سجلات التحضير المحلية وتوحيد المشرفين', 'Local Sessions & Supervisor Merge'),
            subtitle: AppPrefs.tr('دمج كشوف أكثر من مشرف بدون تكرار ونسخها لـ Excel', 'Merge multi-supervisor logs without duplicates'),
            onTap: () => _openAdminSubPage(
              AppPrefs.tr('سجلات التحضير المحلية وتوحيد المشرفين', 'Local Sessions & Merge'),
              () => ListView(padding: const EdgeInsets.all(16), children: [_buildOfflineSessionsCard()]),
            ),
          ),
          _samsungNavTile(
            icon: Icons.calendar_month_rounded,
            iconBg: const Color(0xFF5C6BC0),
            title: AppPrefs.tr('إضافة محاضرة للجدول أو ترتيب مجموعات العملي', 'Add Lecture or Order Lab Groups'),
            subtitle: AppPrefs.tr('تحديث الجدول الأسبوعي وترتيب مجموعات العملي A-D', 'Update weekly schedule & A-D lab order'),
            onTap: () => _openAdminSubPage(
              AppPrefs.tr('إدارة الجدول الدراسي', 'Manage Schedule'),
              () => ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  _buildPracticalGroupsCard(),
                  const SizedBox(height: 14),
                  _buildAddScheduleCard(),
                ],
              ),
            ),
          ),
        ]),
      ],
    );
  }

  /// قائمة أدوات «إدارة VIP» كعناصر قابلة للضغط
  Widget _buildVipCategoryMenu() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _samsungGroupCard(context, [
          _samsungNavTile(
            icon: Icons.upgrade_rounded,
            iconBg: const Color(0xFF00897B),
            title: AppPrefs.tr('ترقية الدفعات ونقل الطلاب بين التخصصات', 'Batch Promotion & Major Transfer'),
            subtitle: AppPrefs.tr('ترقية مستوى دراسي كامل أو نقل طلاب المستوى الرابع بين العامة والسريرية', 'Promote levels or transfer students across majors'),
            onTap: () => _openAdminSubPage(
              AppPrefs.tr('ترقية الدفعات ونقل التخصصات', 'Promotion & Major Transfer'),
              () => ListView(
                padding: const EdgeInsets.all(16),
                children: [_buildStudentPromotionAndTransferCard()],
              ),
            ),
          ),
          _samsungNavTile(
            icon: Icons.account_balance_rounded,
            iconBg: const Color(0xFF00796B),
            title: AppPrefs.tr('إدارة كليات وتخصصات الجامعة', 'Manage University Colleges & Majors'),
            subtitle: AppPrefs.tr('إضافة كليات وتخصصات جديدة إلى بوابة جامعة صنعاء', 'Add new faculties & majors to Sana\'a University portal'),
            onTap: () => _openAdminSubPage(
              AppPrefs.tr('إدارة كليات وتخصصات الجامعة', 'Colleges & Majors'),
              () => ListView(padding: const EdgeInsets.all(16), children: [_buildCollegesManagementCard()]),
            ),
          ),
          _samsungNavTile(
            icon: Icons.system_update_alt_rounded,
            iconBg: const Color(0xFF1565C0),
            title: AppPrefs.tr('تحديثات البرنامج ورفع ملف APK', 'App Updates & Upload APK'),
            subtitle: AppPrefs.tr('نشر إصدار جديد ورفع ملف APK للتحديث المباشر', 'Publish new version & upload direct APK'),
            onTap: () => _openAdminSubPage(
              AppPrefs.tr('تحديثات البرنامج (APK)', 'App Updates (APK)'),
              () => ListView(padding: const EdgeInsets.all(16), children: [_buildAppUpdatesVipCard()]),
            ),
          ),
          _samsungNavTile(
            icon: Icons.palette_rounded,
            iconBg: const Color(0xFF8E24AA),
            title: AppPrefs.tr('الشعار والنغمات والخلفيات والخطوط السحابية', 'Logo, Tones, Wallpapers & Cloud Fonts'),
            subtitle: AppPrefs.tr('تخصيص شعار الترويسة ورفع خطوط ونغمات وخلفيات للطلاب', 'Customize header logo & cloud assets'),
            onTap: () => _openAdminSubPage(
              AppPrefs.tr('التخصيص والموارد السحابية', 'Cloud Assets & Branding'),
              () => ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  _buildHeaderLogoCard(),
                  const SizedBox(height: 14),
                  _buildCloudAssetsCard(),
                ],
              ),
            ),
          ),
          _samsungNavTile(
            icon: Icons.phonelink_erase_rounded,
            iconBg: Colors.redAccent,
            title: AppPrefs.tr('فك ارتباط هاتف طالب', 'Unbind Student Device'),
            subtitle: AppPrefs.tr('إلغاء ربط الجهاز لحساب طالب (محمي بكلمة مرور)', 'Reset device binding for a student account'),
            onTap: () => _openAdminSubPage(
              AppPrefs.tr('فك ارتباط هاتف طالب', 'Unbind Student Device'),
              () => ListView(padding: const EdgeInsets.all(16), children: [_buildUnbindDeviceCard()]),
            ),
          ),
          _samsungNavTile(
            icon: Icons.contact_phone_rounded,
            iconBg: const Color(0xFF2E7D32),
            title: AppPrefs.tr('إدارة دليل المناديب والروابط', 'Manage Directory & Links'),
            subtitle: AppPrefs.tr('إضافة أرقام المناديب والروابط الأكاديمية للدليل', 'Add representatives & academic links'),
            onTap: () => _openAdminSubPage(
              AppPrefs.tr('إدارة دليل المناديب والروابط', 'Directory & Links'),
              () => ListView(padding: const EdgeInsets.all(16), children: [_buildDirectoryFormCard()]),
            ),
          ),
        ]),
      ],
    );
  }

  /// ==========================================================================
  /// أداة VIP: ترقية الدفعات السنوية ونقل الطلاب بين التخصصات (عامة / سريرية)
  /// ==========================================================================
  Widget _buildStudentPromotionAndTransferCard() {
    String srcCollege = 'PHAR';
    String srcDeptId = 'PHAR_GEN';
    int srcLevel = 1;
    String srcGenderFilter = 'all';

    String dstDeptId = 'PHAR_GEN';
    int dstLevel = 2;

    bool busy = false;
    List<Map<String, dynamic>> loadedStudents = [];
    final Set<String> selectedIds = {};
    final studentSearchCtrl = TextEditingController();

    final deptNames = <String, String>{
      'PHAR_GEN': 'صيدلة عامة',
      'PHAR_CLIN': 'صيدلة سريرية',
    };

    return StatefulBuilder(
      builder: (context, setPromoState) {
        Future<void> fetchCohortStudents() async {
          setPromoState(() => busy = true);
          try {
            var query = UniversityCloudRouter.masterClient
                .from('students')
                .select('student_id, full_name, gender, college_code, department_id, department_name, level_number')
                .eq('college_code', srcCollege)
                .eq('department_id', srcDeptId)
                .eq('level_number', srcLevel);

            if (srcGenderFilter != 'all') {
              query = query.eq('gender', srcGenderFilter);
            }

            final rows = await query.order('full_name', ascending: true);
            final list = rows.map((e) => Map<String, dynamic>.from(e as Map)).toList();

            setPromoState(() {
              loadedStudents = list;
              selectedIds
                ..clear()
                ..addAll(list.map((s) => (s['student_id'] ?? '').toString()));
            });
          } catch (e) {
            _snack('⚠️ تعذر جلب قائمة الطلاب: $e', error: true);
          } finally {
            setPromoState(() => busy = false);
          }
        }

        Future<void> searchSingleStudent() async {
          final q = studentSearchCtrl.text.trim();
          if (q.isEmpty) return;
          setPromoState(() => busy = true);
          try {
            final rows = await UniversityCloudRouter.masterClient
                .from('students')
                .select('student_id, full_name, gender, college_code, department_id, department_name, level_number')
                .or('student_id.eq.$q,full_name.ilike.%$q%')
                .limit(20);
            final list = rows.map((e) => Map<String, dynamic>.from(e as Map)).toList();
            setPromoState(() {
              loadedStudents = list;
              selectedIds
                ..clear()
                ..addAll(list.map((s) => (s['student_id'] ?? '').toString()));
            });
            if (list.isEmpty) {
              _snack('لم يتم العثور على طلاب مطابقين للبحث', error: true);
            }
          } catch (e) {
            _snack('⚠️ خطأ أثناء البحث: $e', error: true);
          } finally {
            setPromoState(() => busy = false);
          }
        }

        Future<void> applyPromotionOrTransfer() async {
          if (selectedIds.isEmpty) {
            _snack('يرجى تحديد طالب واحد على الأقل أولاً', error: true);
            return;
          }
          final targetDeptName = deptNames[dstDeptId] ?? 'صيدلة عامة';
          final confirmed = await showDialog<bool>(
            context: context,
            builder: (ctx) => Directionality(
              textDirection: AppPrefs.textDirection,
              child: AlertDialog(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                title: const Text('تأكيد ترقية / نقل الطلاب'),
                content: Text(
                  'سيتم تحديث بيانات (${selectedIds.length}) طالب/ة إلى:\n'
                  '• التخصص: $targetDeptName ($dstDeptId)\n'
                  '• المستوى الدراسي: المستوى $dstLevel\n\n'
                  'هل تريد المتابعة؟',
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: const Text('إلغاء'),
                  ),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppPrefs.primaryColor,
                      foregroundColor: Colors.white,
                    ),
                    onPressed: () => Navigator.pop(ctx, true),
                    child: const Text('تأكيد التنفيذ'),
                  ),
                ],
              ),
            ),
          );

          if (confirmed != true) return;

          setPromoState(() => busy = true);
          try {
            await UniversityCloudRouter.masterClient
                .from('students')
                .update({
                  'department_id': dstDeptId,
                  'department_name': targetDeptName,
                  'level_number': dstLevel,
                })
                .inFilter('student_id', selectedIds.toList());

            _snack('✅ تم تحديث بيانات (${selectedIds.length}) طالب/ة إلى $targetDeptName - المستوى $dstLevel بنجاح');
            await fetchCohortStudents();
          } catch (e) {
            _snack('❌ تعذر تحديث بيانات الطلاب: $e', error: true);
          } finally {
            setPromoState(() => busy = false);
          }
        }

        return _sectionCard(
          title: '🎓 ترقية الدفعات السنوية ونقل الطلاب بين التخصصات',
          children: [
            const Text(
              'استخدم هذه الأداة لترقية دفعة كاملة إلى المستوى الأعلى في بداية العام الدراسي، أو لتوزيع طلاب المستوى الرابع بين «صيدلة عامة» و«صيدلة سريرية».',
              style: TextStyle(fontSize: 12.5, color: Colors.grey, height: 1.45),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    value: srcDeptId,
                    decoration: const InputDecoration(
                      labelText: 'التخصص الحالي',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: const [
                      DropdownMenuItem(value: 'PHAR_GEN', child: Text('صيدلة عامة')),
                      DropdownMenuItem(value: 'PHAR_CLIN', child: Text('صيدلة سريرية')),
                    ],
                    onChanged: (v) {
                      if (v != null) setPromoState(() => srcDeptId = v);
                    },
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: DropdownButtonFormField<int>(
                    value: srcLevel,
                    decoration: const InputDecoration(
                      labelText: 'المستوى الحالي',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: [1, 2, 3, 4, 5]
                        .map((lvl) => DropdownMenuItem(
                              value: lvl,
                              child: Text('المستوى $lvl'),
                            ))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) {
                        setPromoState(() {
                          srcLevel = v;
                          if (dstLevel <= v && v < 5) dstLevel = v + 1;
                        });
                      }
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    value: srcGenderFilter,
                    decoration: const InputDecoration(
                      labelText: 'الشطر',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: const [
                      DropdownMenuItem(value: 'all', child: Text('الجميع (طلاب وطالبات)')),
                      DropdownMenuItem(value: 'male', child: Text('طلاب فقط')),
                      DropdownMenuItem(value: 'female', child: Text('طالبات فقط')),
                    ],
                    onChanged: (v) {
                      if (v != null) setPromoState(() => srcGenderFilter = v);
                    },
                  ),
                ),
                const SizedBox(width: 8),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppPrefs.primaryColor,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                  ),
                  icon: const Icon(Icons.group_rounded, size: 18),
                  label: const Text('جلب الدفعة'),
                  onPressed: busy ? null : fetchCohortStudents,
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: studentSearchCtrl,
                    decoration: const InputDecoration(
                      labelText: 'أو ابحث عن طالب بالاسم / الرقم الجامعي',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  onPressed: busy ? null : searchSingleStudent,
                  child: const Text('بحث'),
                ),
              ],
            ),
            if (busy) ...[
              const SizedBox(height: 14),
              const Center(child: CircularProgressIndicator()),
            ],
            if (loadedStudents.isNotEmpty) ...[
              const Divider(height: 22),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'المحددون: ${selectedIds.length} من ${loadedStudents.length}',
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                  ),
                  Row(
                    children: [
                      TextButton(
                        onPressed: () => setPromoState(() {
                          selectedIds.addAll(
                            loadedStudents.map((s) => (s['student_id'] ?? '').toString()),
                          );
                        }),
                        child: const Text('تحديد الكل'),
                      ),
                      TextButton(
                        onPressed: () => setPromoState(() => selectedIds.clear()),
                        child: const Text('إلغاء الكل'),
                      ),
                    ],
                  ),
                ],
              ),
              Container(
                constraints: const BoxConstraints(maxHeight: 230),
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.grey.withOpacity(0.25)),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: loadedStudents.length,
                  itemBuilder: (ctx, i) {
                    final st = loadedStudents[i];
                    final sid = (st['student_id'] ?? '').toString();
                    final sname = (st['full_name'] ?? '').toString();
                    final sdept = (st['department_name'] ?? 'صيدلة عامة').toString();
                    final slvl = st['level_number'] ?? 1;
                    final checked = selectedIds.contains(sid);

                    return CheckboxListTile(
                      dense: true,
                      value: checked,
                      activeColor: AppPrefs.primaryColor,
                      title: Text(sname, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                      subtitle: Text('$sid • $sdept (م$slvl)', style: const TextStyle(fontSize: 11.5)),
                      onChanged: (val) {
                        setPromoState(() {
                          if (val == true) {
                            selectedIds.add(sid);
                          } else {
                            selectedIds.remove(sid);
                          }
                        });
                      },
                    );
                  },
                ),
              ),
              const SizedBox(height: 14),
              const Text(
                'الوجهة الجديدة للطلاب المحددين:',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      value: dstDeptId,
                      decoration: const InputDecoration(
                        labelText: 'التخصص الجديد',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      items: const [
                        DropdownMenuItem(value: 'PHAR_GEN', child: Text('صيدلة عامة')),
                        DropdownMenuItem(value: 'PHAR_CLIN', child: Text('صيدلة سريرية')),
                      ],
                      onChanged: (v) {
                        if (v != null) setPromoState(() => dstDeptId = v);
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: DropdownButtonFormField<int>(
                      value: dstLevel,
                      decoration: const InputDecoration(
                        labelText: 'المستوى الجديد',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      items: [1, 2, 3, 4, 5]
                          .map((lvl) => DropdownMenuItem(
                                value: lvl,
                                child: Text('المستوى $lvl'),
                              ))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setPromoState(() => dstLevel = v);
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF00897B),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  icon: const Icon(Icons.check_circle_outline_rounded),
                  label: Text(
                    'تنفيذ الترقية / النقل (${selectedIds.length} طالب)',
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                  ),
                  onPressed: busy ? null : applyPromotionOrTransfer,
                ),
              ),
            ],
          ],
        );
      },
    );
  }

  // --- Individual Cards used inside dedicated sub-pages ---

  Widget _buildPollFormCard() {
    return _sectionCard(
      title: '📊 نشر إعلان أو تصويت دفعة في الشريط العلوي',
      children: [
        TextField(
          controller: _pollTitleCtrl,
          decoration: const InputDecoration(labelText: 'عنوان الإعلان أو سؤال التصويت (إلزامي)', border: OutlineInputBorder()),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _pollOptionsCtrl,
          maxLines: 3,
          decoration: const InputDecoration(labelText: 'خيارات التصويت (اختياري - اكتب كل خيار في سطر مستقل)', border: OutlineInputBorder()),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _pollDescCtrl,
          decoration: const InputDecoration(labelText: 'وصف تفصيلي (اختياري)', border: OutlineInputBorder()),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _pollImageCtrl,
                decoration: const InputDecoration(labelText: 'رابط الصورة (اختياري)', border: OutlineInputBorder()),
              ),
            ),
            const SizedBox(width: 8),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(backgroundColor: AppPrefs.primaryColor, foregroundColor: Colors.white),
              icon: const Icon(Icons.upload_rounded, size: 18),
              label: const Text('رفع صورة'),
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
          decoration: const InputDecoration(labelText: 'رابط خارجي لزر "فتح الرابط" (اختياري)', border: OutlineInputBorder()),
        ),
        const SizedBox(height: 10),
        _scopeBadgeOrSelector(),
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          height: 46,
          child: ElevatedButton.icon(
            style: ElevatedButton.styleFrom(backgroundColor: AppPrefs.primaryColor, foregroundColor: Colors.white),
            icon: const Icon(Icons.publish_rounded),
            label: const Text('نشر الإعلان / التصويت الآن', style: TextStyle(fontWeight: FontWeight.bold)),
            onPressed: () async {
              if (_pollTitleCtrl.text.trim().isEmpty) return;
              await UniversityCloudRouter.activeClient.from('announcements').insert({
                'title': _pollTitleCtrl.text.trim(),
                'poll_options': _pollOptionsCtrl.text.trim(),
                'description': _pollDescCtrl.text.trim(),
                'image_url': _pollImageCtrl.text.trim(),
                'external_link': _pollLinkCtrl.text.trim(),
                'target_gender': _targetScope,
                'college_code': _collegeCode,
                'department_id': _isVipPanel ? 'all' : _departmentId,
                'level_number': _isVipPanel ? 0 : _levelNumber,
              });
              _pollTitleCtrl.clear();
              _pollOptionsCtrl.clear();
              _pollDescCtrl.clear();
              _snack('✅ تم نشر الإعلان / التصويت بنجاح');
              _loadAdminData();
            },
          ),
        ),
        if (_announcements.isNotEmpty) ...[
          const Divider(height: 24),
          const Text('الإعلانات والتصويتات النشطة حالياً:', style: TextStyle(fontWeight: FontWeight.bold)),
          ..._announcements.map((a) => ListTile(
                title: Text((a['title'] ?? '').toString(), style: const TextStyle(fontWeight: FontWeight.bold)),
                trailing: IconButton(
                  icon: const Icon(Icons.delete_outline_rounded, color: Colors.red),
                  onPressed: () async {
                    await UniversityCloudRouter.activeClient.from('announcements').delete().eq('id', a['id']);
                    _loadAdminData();
                  },
                ),
              )),
        ],
      ],
    );
  }

  Widget _buildCalendarFormCard() {
    return _sectionCard(
      title: '🎉 إضافة مناسبة للتقويم الميلادي (تظهر مكان الترحيب)',
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _calDateCtrl,
                decoration: const InputDecoration(labelText: 'التاريخ (DD-MM-YYYY)', border: OutlineInputBorder()),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: 2,
              child: TextField(
                controller: _calTitleCtrl,
                decoration: const InputDecoration(labelText: 'نص المناسبة', border: OutlineInputBorder()),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          icon: const Icon(Icons.event_available_rounded),
          label: const Text('حفظ المناسبة في تقويم التطبيق'),
          onPressed: () async {
            if (_calDateCtrl.text.trim().isEmpty || _calTitleCtrl.text.trim().isEmpty) return;
            _calendarEvents.add({'date': _calDateCtrl.text.trim(), 'title': _calTitleCtrl.text.trim()});
            await _upsertAppSetting('calendar_events', jsonEncode(_calendarEvents));
            _calDateCtrl.clear();
            _calTitleCtrl.clear();
            _snack('✅ تم حفظ المناسبة في التقويم');
            setState(() {});
          },
        ),
        ..._calendarEvents.map((ev) => ListTile(
              title: Text(ev['title'] ?? ''),
              subtitle: Text('التاريخ: ${ev['date']}'),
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
    );
  }

  Widget _buildUrgentBannerCard() {
    return _sectionCard(
      title: '🚨 شريط التنبيه العاجل أعلى الرئيسية',
      children: [
        TextField(
          controller: _urgentCtrl,
          decoration: const InputDecoration(labelText: 'نص التنبيه العاجل', border: OutlineInputBorder()),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent, foregroundColor: Colors.white),
                icon: const Icon(Icons.campaign_rounded),
                label: const Text('تثبيت التنبيه'),
                onPressed: () async {
                  await _upsertAppSetting('urgent_banner', _urgentCtrl.text.trim());
                  _snack('✅ تم تثبيت شريط التنبيه العاجل');
                },
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton.icon(
              icon: const Icon(Icons.visibility_off_rounded),
              label: const Text('إخفاء الشريط'),
              onPressed: () async {
                _urgentCtrl.clear();
                await _upsertAppSetting('urgent_banner', '');
                _snack('تم إخفاء شريط التنبيه');
              },
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildPushNotifFormCard() {
    return _sectionCard(
      title: '📢 إرسال إشعار عام للدفعة (مع ربط التحضير)',
      children: [
        TextField(
          controller: _notifTitleCtrl,
          decoration: const InputDecoration(labelText: 'عنوان الإشعار', border: OutlineInputBorder()),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _notifBodyCtrl,
          maxLines: 2,
          decoration: const InputDecoration(labelText: 'نص الإشعار', border: OutlineInputBorder()),
        ),
        const SizedBox(height: 10),
        _scopeBadgeOrSelector(),
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          child: ElevatedButton.icon(
            style: ElevatedButton.styleFrom(backgroundColor: AppPrefs.primaryColor, foregroundColor: Colors.white),
            icon: const Icon(Icons.send_rounded),
            label: const Text('نشر الإشعار الآن'),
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
              _snack('✅ تم إرسال الإشعار بنجاح');
            },
          ),
        ),
      ],
    );
  }

  Widget _buildAssignmentFormCard() {
    return _sectionCard(
      title: '📌 إضافة تكليف / واجب جديد',
      children: [
        TextField(controller: _assignSubCtrl, decoration: const InputDecoration(labelText: 'اسم المادة', border: OutlineInputBorder())),
        const SizedBox(height: 8),
        TextField(controller: _assignTitleCtrl, decoration: const InputDecoration(labelText: 'عنوان التكليف', border: OutlineInputBorder())),
        const SizedBox(height: 8),
        TextField(controller: _assignDetailsCtrl, decoration: const InputDecoration(labelText: 'التفاصيل المطلوبة', border: OutlineInputBorder())),
        const SizedBox(height: 8),
        TextField(controller: _assignDueCtrl, decoration: const InputDecoration(labelText: 'موعد التسليم (YYYY-MM-DD)', border: OutlineInputBorder())),
        const SizedBox(height: 10),
        _scopeBadgeOrSelector(),
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            icon: const Icon(Icons.assignment_turned_in_rounded),
            label: const Text('حفظ التكليف'),
            onPressed: () async {
              if (_assignTitleCtrl.text.trim().isEmpty) return;
              await UniversityCloudRouter.activeClient.from('assignments').insert({
                'subject_name': _assignSubCtrl.text.trim(),
                'title': _assignTitleCtrl.text.trim(),
                'details': _assignDetailsCtrl.text.trim(),
                'due_date': _assignDueCtrl.text.trim(),
                'target_gender': _targetScope,
                'college_code': _collegeCode,
                'department_id': _isVipPanel ? 'all' : _departmentId,
                'level_number': _isVipPanel ? 0 : _levelNumber,
              });
              _assignTitleCtrl.clear();
              _assignDetailsCtrl.clear();
              _snack('✅ تم حفظ التكليف');
            },
          ),
        ),
      ],
    );
  }

  Widget _buildAddSubjectCard() {
    return _sectionCard(
      title: '📚 إضافة مادة دراسية جديدة',
      children: [
        TextField(controller: _subNameCtrl, decoration: const InputDecoration(labelText: 'اسم المادة (مثلاً: Pharmacology)', border: OutlineInputBorder())),
        const SizedBox(height: 8),
        TextField(controller: _subDescCtrl, decoration: const InputDecoration(labelText: 'وصف مختصر أو اسم الدكتور', border: OutlineInputBorder())),
        const SizedBox(height: 10),
        _scopeBadgeOrSelector(),
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            icon: const Icon(Icons.add_circle_outline_rounded),
            label: const Text('إضافة المادة'),
            onPressed: () async {
              if (_subNameCtrl.text.trim().isEmpty) return;
              await UniversityCloudRouter.activeClient.from('subjects').insert({
                'name': _subNameCtrl.text.trim(),
                'description': _subDescCtrl.text.trim(),
                'target_gender': _targetScope,
                'college_code': _collegeCode,
                'department_id': _departmentId,
                'level_number': _levelNumber,
              });
              _subNameCtrl.clear();
              _subDescCtrl.clear();
              _snack('✅ تمت إضافة المادة بنجاح');
              _loadAdminData();
            },
          ),
        ),
      ],
    );
  }

  Widget _buildUploadMaterialCard() {
    return _sectionCard(
      title: '📂 إضافة ملف أو محاضرة لمادة',
      children: [
        if (_subjects.isNotEmpty)
          DropdownButtonFormField<String>(
            value: _selectedSubjectId,
            decoration: const InputDecoration(labelText: 'اختر المادة', border: OutlineInputBorder()),
            items: _subjects.map((s) => DropdownMenuItem(value: s['id'].toString(), child: Text((s['name'] ?? '').toString()))).toList(),
            onChanged: (v) => setState(() => _selectedSubjectId = v),
          ),
        const SizedBox(height: 8),
        TextField(controller: _lecNumCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'رقم المحاضرة', border: OutlineInputBorder())),
        const SizedBox(height: 8),
        TextField(controller: _matTitleCtrl, decoration: const InputDecoration(labelText: 'عنوان الملف أو المحاضرة', border: OutlineInputBorder())),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          value: _matType,
          decoration: const InputDecoration(labelText: 'نوع الملف (الامتداد)', border: OutlineInputBorder()),
          items: ['PDF', 'DOCX', 'PPTX', 'XLSX', 'MP3', 'MP4', 'JPG'].map((t) => DropdownMenuItem(value: t, child: Text(t))).toList(),
          onChanged: (v) {
            if (v != null) setState(() => _matType = v);
          },
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextField(controller: _matUrlCtrl, decoration: const InputDecoration(labelText: 'رابط الملف المباشر أو ارفعه', border: OutlineInputBorder())),
            ),
            const SizedBox(width: 8),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(backgroundColor: AppPrefs.primaryColor, foregroundColor: Colors.white),
              icon: const Icon(Icons.upload_file_rounded, size: 18),
              label: const Text('رفع ملف'),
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
            style: ElevatedButton.styleFrom(backgroundColor: AppPrefs.primaryColor, foregroundColor: Colors.white),
            icon: const Icon(Icons.save_rounded),
            label: const Text('حفظ الملف في المادة'),
            onPressed: () async {
              if (_selectedSubjectId == null || _matTitleCtrl.text.trim().isEmpty) return;
              try {
                await UniversityCloudRouter.activeClient.from('materials').insert({
                  'subject_id': int.tryParse(_selectedSubjectId!) ?? _selectedSubjectId,
                  'lecture_number': int.tryParse(_lecNumCtrl.text.trim()) ?? 1,
                  'title': _matTitleCtrl.text.trim(),
                  'file_type': _matType,
                  'file_url': _matUrlCtrl.text.trim(),
                  'target_gender': _targetScope,
                  'college_code': _collegeCode,
                  'department_id': _isVipPanel ? 'all' : _departmentId,
                  'level_number': _isVipPanel ? 0 : _levelNumber,
                });
              } catch (e) {
                _snack('❌ تعذر حفظ الملف: $e', error: true);
                return;
              }
              _matTitleCtrl.clear();
              _matUrlCtrl.clear();
              _snack('✅ تم حفظ الملف في المادة');
              _loadAdminData();
            },
          ),
        ),
        if (_materials.isNotEmpty) ...[
          const Divider(height: 24),
          const Text('آخر الملفات المرفوعة في المواد:', style: TextStyle(fontWeight: FontWeight.bold)),
          ..._materials.map((m) => ListTile(
                title: Text((m['title'] ?? '').toString(), style: const TextStyle(fontWeight: FontWeight.bold)),
                subtitle: Text('محاضرة ${m['lecture_number'] ?? 1} • ${m['file_type'] ?? ''}'),
                trailing: IconButton(
                  icon: const Icon(Icons.delete_outline, color: Colors.red),
                  onPressed: () async {
                    await UniversityCloudRouter.activeClient.from('materials').delete().eq('id', m['id']);
                    _loadAdminData();
                  },
                ),
              )),
        ],
      ],
    );
  }

  Widget _buildReferenceCardForm() {
    return _sectionCard(
      title: '📕 إضافة بطاقة مرجع سريع لمادة (حقيبة ليلة الامتحان)',
      children: [
        TextField(controller: _refTitleCtrl, decoration: const InputDecoration(labelText: 'عنوان البطاقة (مثلاً: تصنيف أدوية الضغط)', border: OutlineInputBorder())),
        const SizedBox(height: 8),
        TextField(controller: _refContentCtrl, maxLines: 3, decoration: const InputDecoration(labelText: 'المحتوى المختصر والقوانين أو الملاحظات', border: OutlineInputBorder())),
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          child: ElevatedButton.icon(
            style: ElevatedButton.styleFrom(backgroundColor: AppPrefs.primaryColor, foregroundColor: Colors.white),
            icon: const Icon(Icons.bookmark_add_rounded),
            label: const Text('حفظ البطاقة في مرجع المادة'),
            onPressed: () async {
              if (_refTitleCtrl.text.trim().isEmpty) return;
              await UniversityCloudRouter.activeClient.from('reference_cards').insert({
                'title': _refTitleCtrl.text.trim(),
                'content': _refContentCtrl.text.trim(),
                'target_gender': _targetScope,
                'college_code': _collegeCode,
                'department_id': _isVipPanel ? 'all' : _departmentId,
                'level_number': _isVipPanel ? 0 : _levelNumber,
              });
              _refTitleCtrl.clear();
              _refContentCtrl.clear();
              _snack('✅ تم حفظ بطاقة المرجع السريع');
            },
          ),
        ),
      ],
    );
  }

  Widget _buildQuestionBankTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _sectionCard(
          title: '❓ إضافة سؤال جديد لبنك الأسئلة',
          children: [
            if (_subjects.isNotEmpty)
              DropdownButtonFormField<String>(
                value: _selectedSubjectId,
                decoration: const InputDecoration(labelText: 'اختر المادة', border: OutlineInputBorder()),
                items: _subjects.map((s) => DropdownMenuItem(value: s['id'].toString(), child: Text((s['name'] ?? '').toString()))).toList(),
                onChanged: (v) => setState(() => _selectedSubjectId = v),
              ),
            const SizedBox(height: 8),
            TextField(controller: _qTextCtrl, maxLines: 2, decoration: const InputDecoration(labelText: 'نص السؤال', border: OutlineInputBorder())),
            const SizedBox(height: 8),
            TextField(controller: _qOptACtrl, decoration: const InputDecoration(labelText: 'الخيار الأول (A)', border: OutlineInputBorder())),
            const SizedBox(height: 8),
            TextField(controller: _qOptBCtrl, decoration: const InputDecoration(labelText: 'الخيار الثاني (B)', border: OutlineInputBorder())),
            const SizedBox(height: 8),
            TextField(controller: _qOptCCtrl, decoration: const InputDecoration(labelText: 'الخيار الثالث (C)', border: OutlineInputBorder())),
            const SizedBox(height: 8),
            TextField(controller: _qOptDCtrl, decoration: const InputDecoration(labelText: 'الخيار الرابع (D)', border: OutlineInputBorder())),
            const SizedBox(height: 8),
            DropdownButtonFormField<int>(
              value: _qCorrectIdx,
              decoration: const InputDecoration(labelText: 'الإجابة الصحيحة', border: OutlineInputBorder()),
              items: const [
                DropdownMenuItem(value: 0, child: Text('الخيار الأول (A)')),
                DropdownMenuItem(value: 1, child: Text('الخيار الثاني (B)')),
                DropdownMenuItem(value: 2, child: Text('الخيار الثالث (C)')),
                DropdownMenuItem(value: 3, child: Text('الخيار الرابع (D)')),
              ],
              onChanged: (v) {
                if (v != null) setState(() => _qCorrectIdx = v);
              },
            ),
            const SizedBox(height: 8),
            TextField(controller: _qExplCtrl, decoration: const InputDecoration(labelText: 'توضيح الإجابة (اختياري)', border: OutlineInputBorder())),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              height: 46,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(backgroundColor: AppPrefs.primaryColor, foregroundColor: Colors.white),
                icon: const Icon(Icons.check_circle_rounded),
                label: const Text('حفظ السؤال في البنك', style: TextStyle(fontWeight: FontWeight.bold)),
                onPressed: () async {
                  if (_selectedSubjectId == null || _qTextCtrl.text.trim().isEmpty) return;
                  try {
                    await UniversityCloudRouter.activeClient.from('questions').insert({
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
                      'college_code': _collegeCode,
                      'department_id': _isVipPanel ? 'all' : _departmentId,
                      'level_number': _isVipPanel ? 0 : _levelNumber,
                    });
                  } catch (e) {
                    _snack('❌ تعذر حفظ السؤال: $e', error: true);
                    return;
                  }
                  _qTextCtrl.clear();
                  _qOptACtrl.clear();
                  _qOptBCtrl.clear();
                  _qOptCCtrl.clear();
                  _qOptDCtrl.clear();
                  _qExplCtrl.clear();
                  _snack('✅ تم حفظ السؤال في بنك الأسئلة');
                },
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildSavedExcelReportsCard() {
    return _sectionCard(
      title: '📊 كشوف الحضور المعتمدة المحفوظة (Excel)',
      children: [
        if (_savedExcelReports.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 10),
            child: Text(
              'لا توجد كشوف Excel محفوظة بعد. عند الضغط على «إنهاء واعتماد» ثم «تصدير كشف Excel» في شاشة الرادار سيُحفظ الكشف هنا تلقائياً لمشاركته في أي وقت.',
              style: TextStyle(fontSize: 12.5, color: Colors.grey),
            ),
          )
        else
          ..._savedExcelReports.map((rep) {
            final title = (rep['title'] ?? 'كشف حضور').toString();
            final pCount = rep['present_count'] ?? 0;
            final eCount = rep['excused_count'] ?? 0;
            final aCount = rep['absent_count'] ?? 0;
            final filePath = (rep['file_path'] ?? '').toString();
            final dateStr = (rep['created_at'] ?? '').toString().split('T').first;

            return Card(
              margin: const EdgeInsets.only(bottom: 10),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(color: AppPrefs.primaryColor.withOpacity(0.25)),
              ),
              child: ListTile(
                leading: CircleAvatar(
                  backgroundColor: Colors.green.withOpacity(0.14),
                  child: const Icon(Icons.table_view_rounded, color: Colors.green),
                ),
                title: Text(
                  title,
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5),
                ),
                subtitle: Text(
                  'حاضر: $pCount • بعذر: $eCount • غياب: $aCount${dateStr.isNotEmpty ? ' • $dateStr' : ''}',
                  style: const TextStyle(fontSize: 11.5),
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'مشاركة ملف Excel',
                      icon: Icon(Icons.share_rounded, color: AppPrefs.primaryColor),
                      onPressed: () async {
                        if (!kIsWeb && filePath.isNotEmpty && File(filePath).existsSync()) {
                          await Share.shareXFiles([XFile(filePath)], text: title);
                        } else {
                          _snack(kIsWeb ? 'مشاركة ملفات الكشوف المحلية غير مدعومة على الويب' : 'ملف الكشف غير موجود على الجهاز', error: true);
                        }
                      },
                    ),
                    IconButton(
                      tooltip: 'حذف من السجل',
                      icon: const Icon(Icons.delete_outline_rounded, color: Colors.redAccent),
                      onPressed: () async {
                        _savedExcelReports.remove(rep);
                        final prefs = await SharedPreferences.getInstance();
                        await prefs.setString('saved_attendance_excel_reports', jsonEncode(_savedExcelReports));
                        setState(() {});
                      },
                    ),
                  ],
                ),
              ),
            );
          }),
      ],
    );
  }

  Widget _buildPracticalGroupsCard() {
    return _sectionCard(
      title: '📋 ترتيب مجموعات العملي ووقت المحاضرة',
      children: [
        const Text(
          'رتّب مجموعات العملي (A/B/C/D) ومدة المحاضرة (ساعة، ساعة ونصف، ساعتين أو وقت مخصص) واحفظها مباشرة في الجدول.',
          style: TextStyle(fontSize: 12.5, color: Colors.grey),
        ),
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            icon: const Icon(Icons.sort_rounded),
            label: const Text('ترتيب مجموعات العملي والوقت الآن'),
            onPressed: _showPracticalGroupOrderDialog,
          ),
        ),
      ],
    );
  }

  Widget _buildAddScheduleCard() {
    return _sectionCard(
      title: '📅 إضافة محاضرة إلى الجدول',
      children: [
        DropdownButtonFormField<String>(
          value: _schDay,
          decoration: const InputDecoration(labelText: 'اليوم', border: OutlineInputBorder()),
          items: ['السبت', 'الأحد', 'الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس']
              .map((d) => DropdownMenuItem(value: d, child: Text(d)))
              .toList(),
          onChanged: (v) {
            if (v != null) setState(() => _schDay = v);
          },
        ),
        const SizedBox(height: 8),
        TextField(controller: _schSlotCtrl, decoration: const InputDecoration(labelText: 'ترتيب المحاضرة أو رمز المجموعة (A/B/C/D)', border: OutlineInputBorder())),
        const SizedBox(height: 8),
        TextField(controller: _schTimeCtrl, decoration: const InputDecoration(labelText: 'الوقت', border: OutlineInputBorder())),
        const SizedBox(height: 8),
        TextField(controller: _schSubCtrl, decoration: const InputDecoration(labelText: 'اسم المادة', border: OutlineInputBorder())),
        const SizedBox(height: 8),
        TextField(controller: _schHallCtrl, decoration: const InputDecoration(labelText: 'القاعة', border: OutlineInputBorder())),
        const SizedBox(height: 8),
        TextField(controller: _schDocCtrl, decoration: const InputDecoration(labelText: 'اسم الدكتور', border: OutlineInputBorder())),
        const SizedBox(height: 10),
        _scopeBadgeOrSelector(),
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          child: ElevatedButton.icon(
            style: ElevatedButton.styleFrom(backgroundColor: AppPrefs.primaryColor, foregroundColor: Colors.white),
            icon: const Icon(Icons.add_task_rounded),
            label: const Text('إضافة للجدول'),
            onPressed: () async {
              if (_schSubCtrl.text.trim().isEmpty) return;
              await UniversityCloudRouter.activeClient.from('schedules').insert({
                'day_name': _schDay,
                'slot_label': _schSlotCtrl.text.trim(),
                'time_range': _schTimeCtrl.text.trim(),
                'subject_name': _schSubCtrl.text.trim(),
                'hall': _schHallCtrl.text.trim(),
                'doctor_name': _schDocCtrl.text.trim(),
                'target_gender': _targetScope,
                'college_code': _collegeCode,
                'department_id': _isVipPanel ? 'all' : _departmentId,
                'level_number': _isVipPanel ? 0 : _levelNumber,
              });
              _schSubCtrl.clear();
              _snack('✅ تمت إضافة المحاضرة إلى الجدول');
            },
          ),
        ),
      ],
    );
  }

  Widget _buildOfflineSessionsCard() {
    return _sectionCard(
      title: '✅ كشوف الحضور المحلية وتوحيد الجلسات (أوفلاين 100%)',
      children: [
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                icon: const Icon(Icons.merge_type_rounded, size: 18),
                label: const Text('دمج كشف مشرف', style: TextStyle(fontSize: 12)),
                onPressed: _showMergeSupervisorDialog,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(backgroundColor: AppPrefs.primaryColor, foregroundColor: Colors.white),
                icon: const Icon(Icons.copy_all_rounded, size: 18),
                label: const Text('نسخ لـ Excel', style: TextStyle(fontSize: 12)),
                onPressed: () async {
                  if (_localOfflineSessions.isEmpty) {
                    _snack('لا توجد جلسات حضور محلية بعد', error: true);
                    return;
                  }
                  final lastKey = _localOfflineSessions.keys.last;
                  final formatted = await OfflineAttendanceService.instance.formatUnifiedSheetForDoctor(lastKey);
                  await Clipboard.setData(ClipboardData(text: formatted));
                  _snack('✅ تم نسخ الكشف الموحد بصيغة جاهزة لـ Excel');
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (_localOfflineSessions.isEmpty)
          const Padding(
            padding: EdgeInsets.all(12),
            child: Text('لا توجد سجلات حضور محلية مسجلة حالياً.', style: TextStyle(color: Colors.grey)),
          )
        else
          ..._localOfflineSessions.entries.map((entry) {
            final session = Map<String, dynamic>.from(entry.value as Map);
            final attendees = Map<String, dynamic>.from(session['attendees'] as Map? ?? {});
            return ListTile(
              leading: const Icon(Icons.fact_check_rounded, color: Colors.green),
              title: Text((session['subject_name'] ?? entry.key).toString(), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5)),
              subtitle: Text('عدد الحضور: ${attendees.length} طالب • محلي 100%'),
              trailing: IconButton(
                tooltip: 'مشاركة حزمة الجلسة للدمج',
                icon: Icon(Icons.share_rounded, color: AppPrefs.primaryColor),
                onPressed: () async {
                  final pkg = await OfflineAttendanceService.instance.exportSessionPackageForMerge(entry.key);
                  await Clipboard.setData(ClipboardData(text: pkg));
                  _snack('✅ تم نسخ حزمة الجلسة لمشاركتها مع المشرف الآخر');
                },
              ),
            );
          }),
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
            title: const Text('ترتيب مجموعات العملي ومدة المحاضرة'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<String>(
                    value: selectedDay,
                    decoration: const InputDecoration(labelText: 'اليوم'),
                    items: ['السبت', 'الأحد', 'الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس']
                        .map((d) => DropdownMenuItem(value: d, child: Text(d)))
                        .toList(),
                    onChanged: (v) => setDlg(() => selectedDay = v!),
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    value: duration,
                    decoration: const InputDecoration(labelText: 'مدة كل مجموعة'),
                    items: ['ساعة (60 دقيقة)', 'ساعة ونصف (90 دقيقة)', 'ساعتين (120 دقيقة)']
                        .map((d) => DropdownMenuItem(value: d, child: Text(d)))
                        .toList(),
                    onChanged: (v) => setDlg(() => duration = v!),
                  ),
                  const SizedBox(height: 8),
                  TextField(controller: subCtrl, decoration: const InputDecoration(labelText: 'اسم مادة العملي')),
                  const SizedBox(height: 8),
                  TextField(controller: hallCtrl, decoration: const InputDecoration(labelText: 'المعمل / القاعة')),
                  const SizedBox(height: 10),
                  const Text('اضغط بالأسهم لتغيير ترتيب المجموعات:', style: TextStyle(fontSize: 12, color: Colors.grey)),
                  ...List.generate(groups.length, (i) {
                    return ListTile(
                      dense: true,
                      title: Text('الفترة ${i + 1}: مجموعة ${groups[i]} ($duration)'),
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
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
              ElevatedButton(
                onPressed: () async {
                  for (int i = 0; i < groups.length; i++) {
                    await UniversityCloudRouter.activeClient.from('schedules').insert({
                      'day_name': selectedDay,
                      'slot_label': 'مجموعة ${groups[i]} (الفترة ${i + 1})',
                      'time_range': duration,
                      'subject_name': subCtrl.text.trim().isEmpty ? 'معمل عملي' : subCtrl.text.trim(),
                      'hall': hallCtrl.text.trim(),
                      'target_gender': _targetScope,
                      'college_code': _collegeCode,
                      'department_id': _departmentId,
                      'level_number': _levelNumber,
                    });
                  }
                  if (ctx.mounted) Navigator.pop(ctx);
                  _snack('✅ تم حفظ ترتيب مجموعات العملي في الجدول');
                },
                child: const Text('حفظ الترتيب'),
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
          title: const Text('توحيد كشف الجلسة (دمج كشف مشرف آخر)'),
          content: TextField(
            controller: jsonCtrl,
            maxLines: 4,
            decoration: const InputDecoration(
              hintText: 'الصق هنا كود حزمة الجلسة المنسوخة من هاتف المشرف الآخر...',
              border: OutlineInputBorder(),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
            ElevatedButton(
              onPressed: () async {
                try {
                  final added = await OfflineAttendanceService.instance
                      .mergeSupervisorSessionPayload(jsonCtrl.text.trim());
                  if (ctx.mounted) Navigator.pop(ctx);
                  _snack('✅ تم دمج الكشف بنجاح (أُضيف $added طالب دون تكرار)');
                  _loadAdminData();
                } catch (_) {
                  _snack('❌ صيغة حزمة الجلسة غير صالحة', error: true);
                }
              },
              child: const Text('دمج وتوحيد الآن'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSmartAssistantTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _sectionCard(
          title: _isVipPanel
              ? '🤖 استفسارات المساعد الذكي (جميع الشطرين)'
              : (widget.panelType == 'female'
                  ? '🤖 استفسارات المساعد الذكي (شطر الطالبات)'
                  : '🤖 استفسارات المساعد الذكي (شطر الطلاب)'),
          children: [
            if (_inquiries.isEmpty)
              const Padding(
                padding: EdgeInsets.all(20),
                child: Text('لا توجد استفسارات واردة حالياً.', style: TextStyle(color: Colors.grey)),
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
                          style: TextStyle(fontWeight: FontWeight.bold, color: AppPrefs.primaryColor),
                        ),
                        const SizedBox(height: 6),
                        Text((inq['question_text'] ?? '').toString(), style: const TextStyle(fontSize: 14)),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: replyCtrl,
                                decoration: const InputDecoration(
                                  hintText: 'اكتب رد المشرف على الاستفسار...',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(backgroundColor: AppPrefs.primaryColor, foregroundColor: Colors.white),
                              icon: const Icon(Icons.reply_rounded, size: 18),
                              label: const Text('رد'),
                              onPressed: () async {
                                await UniversityCloudRouter.activeClient.from('assistant_inquiries').update({
                                  'admin_reply': replyCtrl.text.trim(),
                                  'status': 'answered',
                                }).eq('id', inq['id']);
                                _snack('✅ تم إرسال الرد للطالب');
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

  Widget _buildCollegesManagementCard() {
    return _sectionCard(
      title: '🏛️ إدارة كليات وتخصصات الجامعة (رئاسة الجامعة)',
      children: [
        TextField(
          controller: _newColNameCtrl,
          decoration: const InputDecoration(
            labelText: 'اسم الكلية الجديدة (مثلاً: كلية طب الأسنان)',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _newColCodeCtrl,
          decoration: const InputDecoration(
            labelText: 'رمز الكلية بالإنجليزية (مثلاً: DENT)',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          child: ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppPrefs.primaryColor,
              foregroundColor: Colors.white,
            ),
            icon: const Icon(Icons.add_business_rounded),
            label: const Text('إضافة الكلية إلى دليل الجامعة'),
            onPressed: () async {
              final cName = _newColNameCtrl.text.trim();
              final cCode = _newColCodeCtrl.text.trim().toUpperCase();
              if (cName.isEmpty || cCode.isEmpty) return;
              await UniversityCloudRouter.masterClient
                  .from('colleges_registry')
                  .insert({
                'name_ar': cName,
                'name_en': cCode,
                'code': cCode,
                'supabase_url': UniversityCloudRouter.masterUrl,
                'supabase_anon_key': UniversityCloudRouter.masterAnonKey,
              });
              _newColNameCtrl.clear();
              _newColCodeCtrl.clear();
              _snack('✅ تمت إضافة الكلية إلى بوابة الجامعة');
            },
          ),
        ),
        const Divider(height: 22),
        TextField(
          controller: _newDepNameCtrl,
          decoration: const InputDecoration(
            labelText: 'اسم التخصص الجديد (يُضاف للكلية الحالية)',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _newDepLevelsCtrl,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            labelText: 'عدد المستويات الدراسية (مثلاً: 5)',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            icon: const Icon(Icons.account_tree_rounded),
            label: const Text('إضافة التخصص للكلية الحالية'),
            onPressed: () async {
              final dName = _newDepNameCtrl.text.trim();
              if (dName.isEmpty) return;
              final prefs = await SharedPreferences.getInstance();
              final colId = prefs.getString('college_id') ?? '';
              if (colId.isEmpty) {
                _snack('يرجى اختيار كلية صالحة أولاً', error: true);
                return;
              }
              await UniversityCloudRouter.masterClient
                  .from('departments')
                  .insert({
                'college_id': colId,
                'name_ar': dName,
                'name_en': dName,
                'levels_count':
                    int.tryParse(_newDepLevelsCtrl.text.trim()) ?? 5,
              });
              _newDepNameCtrl.clear();
              _snack('✅ تمت إضافة التخصص بنجاح');
            },
          ),
        ),
      ],
    );
  }

  Widget _buildHeaderLogoCard() {
    return _sectionCard(
      title: '🎨 شعار الترويسة المطبوع في وسط الشاشة الرئيسية',
      children: [
        Row(
          children: [
            Expanded(
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(backgroundColor: AppPrefs.primaryColor, foregroundColor: Colors.white),
                icon: const Icon(Icons.upload_rounded),
                label: const Text('اختيار ورفع شعار جديد (PNG شفاف)'),
                onPressed: () async {
                  final url = await _pickAndUploadToStorage('branding', ['png']);
                  if (url != null) {
                    await _upsertAppSetting('header_logo_url', url);
                    _snack('✅ تم تحديث شعار الترويسة لجميع الطلاب');
                  }
                },
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton(
              onPressed: () async {
                await _upsertAppSetting('header_logo_url', '');
                _snack('تمت استعادة الشعار الافتراضي');
              },
              child: const Text('افتراضي'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildAppUpdatesVipCard() {
    return StatefulBuilder(
      builder: (context, setVipState) => _sectionCard(
        title: '🚀 إدارة تحديثات البرنامج (التحديث الداخلي)',
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(controller: _latestVerCtrl, decoration: const InputDecoration(labelText: 'أحدث إصدار متاح', border: OutlineInputBorder())),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(controller: _minVerCtrl, decoration: const InputDecoration(labelText: 'الحد الأدنى الإجباري', border: OutlineInputBorder())),
              ),
            ],
          ),
          const SizedBox(height: 8),
          TextField(controller: _pracDurCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'مدة تحضير العملي بالدقائق', border: OutlineInputBorder())),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _apkUrlCtrl,
                  decoration: const InputDecoration(
                    labelText: 'رابط تحميل التحديث المباشر (APK)',
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF1565C0),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
                ),
                icon: _uploadingApk
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : const Icon(Icons.upload_file_rounded, size: 18),
                label: Text(_uploadingApk ? 'جاري الرفع...' : 'رفع APK'),
                onPressed: _uploadingApk
                    ? null
                    : () async {
                        setVipState(() => _uploadingApk = true);
                        try {
                          final url = await _pickAndUploadToStorage('apk_releases', ['apk']);
                          if (url != null) {
                            _apkUrlCtrl.text = url;
                            await _upsertAppSetting('apk_download_url', url);
                            _snack('✅ تم رفع ملف التحديث APK وتحديث الرابط بنجاح');
                          }
                        } catch (e) {
                          _snack('❌ تعذر رفع ملف APK: $e', error: true);
                        } finally {
                          setVipState(() => _uploadingApk = false);
                        }
                      },
              ),
            ],
          ),
          const SizedBox(height: 8),
          TextField(controller: _releaseNotesCtrl, maxLines: 2, decoration: const InputDecoration(labelText: 'ملاحظات وما الجديد في هذا التحديث', border: OutlineInputBorder())),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            height: 46,
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(backgroundColor: AppPrefs.primaryColor, foregroundColor: Colors.white),
              icon: const Icon(Icons.system_update_alt_rounded),
              label: const Text('حفظ ونشر إعدادات التحديث', style: TextStyle(fontWeight: FontWeight.bold)),
              onPressed: () async {
                await _upsertAppSetting('latest_version', _latestVerCtrl.text.trim());
                await _upsertAppSetting('min_required_version', _minVerCtrl.text.trim());
                await _upsertAppSetting('practical_duration_minutes', _pracDurCtrl.text.trim());
                await _upsertAppSetting('apk_download_url', _apkUrlCtrl.text.trim());
                await _upsertAppSetting('release_notes', _releaseNotesCtrl.text.trim());
                _snack('✅ تم حفظ ونشر التحديث للطلاب بنجاح');
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCloudAssetsCard() {
    return StatefulBuilder(
      builder: (context, setVipState) => _sectionCard(
        title: '🎵 إدارة نغمات الإشعارات، الخلفيات، والخطوط المخصصة',
        children: [
          const Text('إضافة نغمة إشعارات جديدة للدفعة:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(child: TextField(controller: _toneNameCtrl, decoration: const InputDecoration(labelText: 'اسم النغمة', border: OutlineInputBorder(), isDense: true))),
              const SizedBox(width: 6),
              ElevatedButton(
                onPressed: () async {
                  final url = await _pickAndUploadToStorage('ringtones', ['mp3', 'ogg', 'wav', 'm4a']);
                  if (url != null && _toneNameCtrl.text.trim().isNotEmpty) {
                    final list = List<Map<String, dynamic>>.from(AppPrefs.customCloudRingtones);
                    list.add({'id': DateTime.now().millisecondsSinceEpoch, 'name': _toneNameCtrl.text.trim(), 'url': url});
                    await _upsertAppSetting('custom_ringtones', jsonEncode(list));
                    await AppPrefs.updateCloudAssets(ringtones: list);
                    _toneNameCtrl.clear();
                    _snack('✅ تمت إضافة النغمة لإعدادات الطلاب');
                    setVipState(() {});
                  }
                },
                child: const Text('رفع نغمة'),
              ),
            ],
          ),
          const Divider(height: 22),

          const Text('إضافة خلفية جديدة لإعدادات الطلاب:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(child: TextField(controller: _wpNameCtrl, decoration: const InputDecoration(labelText: 'اسم الخلفية', border: OutlineInputBorder(), isDense: true))),
              const SizedBox(width: 6),
              ElevatedButton(
                onPressed: () async {
                  final url = await _pickAndUploadToStorage('wallpapers', ['png', 'jpg', 'jpeg', 'webp']);
                  if (url != null) {
                    final list = List<Map<String, dynamic>>.from(AppPrefs.customCloudWallpapers);
                    list.add({
                      'id': DateTime.now().millisecondsSinceEpoch,
                      'name': _wpNameCtrl.text.trim().isEmpty ? 'خلفية الجامعة' : _wpNameCtrl.text.trim(),
                      'url': url,
                    });
                    await _upsertAppSetting('custom_wallpapers', jsonEncode(list));
                    await AppPrefs.updateCloudAssets(wallpapers: list);
                    _wpNameCtrl.clear();
                    _snack('✅ تمت إضافة الخلفية بنجاح');
                    setVipState(() {});
                  }
                },
                child: const Text('رفع خلفية'),
              ),
            ],
          ),
          const Divider(height: 22),

          const Text('إضافة خط مخصص (.ttf / .otf مثل خطوط Word):', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(child: TextField(controller: _fontNameCtrl, decoration: const InputDecoration(labelText: 'اسم الخط الظاهر للطلاب', border: OutlineInputBorder(), isDense: true))),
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
                    _snack('✅ تم رفع الخط وإتاحته في إعدادات الخطوط');
                    setVipState(() {});
                  }
                },
                child: const Text('رفع خط'),
              ),
            ],
          ),
          const Divider(height: 22),

          TextField(controller: _activeLevelCtrl, decoration: const InputDecoration(labelText: 'اسم المستوى والفصل الدراسي النشط', border: OutlineInputBorder(), isDense: true)),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(child: TextField(controller: _dhikrTextCtrl, decoration: const InputDecoration(labelText: 'إضافة ذكر أو دعاء للتنبيه الدوري', border: OutlineInputBorder(), isDense: true))),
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
                  _snack('✅ تم تحديث المستوى وباقة الأذكار');
                },
                child: const Text('حفظ'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildUnbindDeviceCard() {
    return StatefulBuilder(
      builder: (context, setVipState) => _sectionCard(
        title: '📱 فك ارتباط هاتف طالب (محمي بكلمة مرور)',
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _unbindSearchCtrl,
                  decoration: const InputDecoration(labelText: 'رقم القيد أو اسم الطالب', border: OutlineInputBorder()),
                ),
              ),
              const SizedBox(width: 8),
              ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: AppPrefs.primaryColor, foregroundColor: Colors.white),
                onPressed: () async {
                  final q = _unbindSearchCtrl.text.trim();
                  if (q.isEmpty) return;
                  final res = await UniversityCloudRouter.masterClient
                      .from('students')
                      .select()
                      .or('student_id.eq.$q,full_name.ilike.%$q%')
                      .limit(1)
                      .maybeSingle();
                  setVipState(() => _foundStudentForUnbind = res);
                  if (res == null) {
                    _snack('لم يتم العثور على طالب مطابق', error: true);
                  }
                },
                child: const Text('بحث'),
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
                  Text('رقم القيد: ${_foundStudentForUnbind!['student_id']}'),
                  const SizedBox(height: 10),
                  if (_foundStudentForUnbind!['is_admin'] == true ||
                      _foundStudentForUnbind!['is_vip_admin'] == true)
                    const Text(
                      '⛔ حساب مشرف/ة محمي: لا يمكن فك ارتباط أي مشرف أو مشرفة من هذه الواجهة.',
                      style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold, fontSize: 12.5),
                    )
                  else
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent, foregroundColor: Colors.white),
                        icon: const Icon(Icons.lock_open_rounded),
                        label: const Text('فك ارتباط الجهاز (يتطلب كلمة المرور)'),
                        onPressed: () => _confirmPasswordAndUnbindStudent(_foundStudentForUnbind!),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildDirectoryFormCard() {
    return StatefulBuilder(
      builder: (context, setVipState) => _sectionCard(
        title: '🔗 إضافة عنصر لدليل المناديب والروابط',
        children: [
          TextField(controller: _dirTitleCtrl, decoration: const InputDecoration(labelText: 'العنوان (مثلاً: مندوب المادة / رابط القناة)', border: OutlineInputBorder())),
          const SizedBox(height: 8),
          TextField(controller: _dirValCtrl, decoration: const InputDecoration(labelText: 'الرقم أو الرابط', border: OutlineInputBorder())),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            value: _dirType,
            decoration: const InputDecoration(labelText: 'النوع', border: OutlineInputBorder()),
            items: const [
              DropdownMenuItem(value: 'رابط', child: Text('رابط إلكتروني')),
              DropdownMenuItem(value: 'هاتف', child: Text('رقم تواصل')),
            ],
            onChanged: (v) => setVipState(() => _dirType = v!),
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            value: _dirGender,
            decoration: const InputDecoration(labelText: 'يظهر لـ', border: OutlineInputBorder()),
            items: const [
              DropdownMenuItem(value: 'all', child: Text('الجميع (طلاب وطالبات)')),
              DropdownMenuItem(value: 'male', child: Text('شطر الطلاب فقط')),
              DropdownMenuItem(value: 'female', child: Text('شطر الطالبات فقط')),
            ],
            onChanged: (v) => setVipState(() => _dirGender = v!),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              icon: const Icon(Icons.add_link_rounded),
              label: const Text('إضافة إلى الدليل'),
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
                _snack('✅ تمت الإضافة إلى دليل الطلاب والروابط');
                setVipState(() {});
              },
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmPasswordAndUnbindStudent(Map<String, dynamic> student) async {
    if (student['is_admin'] == true || student['is_vip_admin'] == true) {
      _snack('⛔ لا يمكن فك ارتباط حساب مشرف أو مشرفة.', error: true);
      return;
    }

    String expectedPass = '3900VIP';
    try {
      final row = await UniversityCloudRouter.activeClient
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
          title: const Text('تأكيد كلمة مرور فك الارتباط'),
          content: TextField(
            controller: passCtrl,
            obscureText: true,
            decoration: const InputDecoration(
              labelText: 'أدخل كلمة المرور الخاصة بفك ارتباط الأجهزة',
              border: OutlineInputBorder(),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent, foregroundColor: Colors.white),
              onPressed: () {
                if (passCtrl.text.trim() == expectedPass) {
                  Navigator.pop(ctx, true);
                } else {
                  _snack('❌ كلمة مرور فك الارتباط غير صحيحة', error: true);
                }
              },
              child: const Text('فك الارتباط الآن'),
            ),
          ],
        ),
      ),
    );

    if (ok == true) {
      await UniversityCloudRouter.masterClient
          .from('students')
          .update({'device_id': null})
          .eq('student_id', student['student_id']);
      setState(() => _foundStudentForUnbind = null);
      _snack('✅ تم فك ارتباط هاتف الطالب بنجاح');
    }
  }

  Widget _sectionCard({required String title, required List<Widget> children}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? AppPrefs.activeCardBg : Colors.white,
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
          Text(title, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: AppPrefs.primaryColor)),
          const SizedBox(height: 12),
          ...children,
        ],
      ),
    );
  }
}

class _AdminSectionSubPage extends StatefulWidget {
  final String title;
  final Future<void> Function() onRefresh;
  final Widget Function() bodyBuilder;

  const _AdminSectionSubPage({
    required this.title,
    required this.onRefresh,
    required this.bodyBuilder,
  });

  @override
  State<_AdminSectionSubPage> createState() => _AdminSectionSubPageState();
}

class _AdminSectionSubPageState extends State<_AdminSectionSubPage> {
  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: AppPrefs.textDirection,
      child: Scaffold(
        backgroundColor: AppPrefs.activeScaffoldBg,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          title: Text(
            widget.title,
            style: const TextStyle(fontSize: 17.5, fontWeight: FontWeight.bold),
          ),
          actions: [
            IconButton(
              tooltip: AppPrefs.tr('تحديث البيانات', 'Refresh'),
              icon: const Icon(Icons.refresh_rounded),
              onPressed: () async {
                await widget.onRefresh();
                if (mounted) setState(() {});
              },
            ),
          ],
        ),
        body: widget.bodyBuilder(),
      ),
    );
  }
}
