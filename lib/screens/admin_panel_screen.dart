import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../app_prefs.dart';
import '../services/notification_service.dart';

/// ----------------------------------------------------------------------------
/// لوحة إدارة الدفعة بنمط بطاقات إعدادات التطبيق (Samsung OneUI Cards)
/// تدعم العزل الكامل بين شطر الطلاب (3939)، شطر الطالبات (3999)، وإدارة VIP
/// ----------------------------------------------------------------------------
class AdminPanelSelectorScreen extends StatefulWidget {
  const AdminPanelSelectorScreen({super.key});

  @override
  State<AdminPanelSelectorScreen> createState() =>
      _AdminPanelSelectorScreenState();
}

class _AdminPanelSelectorScreenState extends State<AdminPanelSelectorScreen> {
  final TextEditingController _pinCtrl = TextEditingController();
  bool _unlocked = false;
  String _sectionScope = 'male'; // 'male' | 'female' | 'vip'
  String _adminName = 'مشرف الدفعة';
  String _errorMsg = '';

  bool _isSearching = false;
  String _searchQuery = '';
  final TextEditingController _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _checkSavedAdminRole();
  }

  @override
  void dispose() {
    _pinCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _checkSavedAdminRole() async {
    final prefs = await SharedPreferences.getInstance();
    final isVip = prefs.getBool('is_vip_admin') ?? false;
    final isAdmin = prefs.getBool('is_admin') ?? false;
    final gender = prefs.getString('student_gender') ?? 'male';
    final name = prefs.getString('student_name') ?? 'مشرف الدفعة';

    if (mounted) {
      setState(() {
        _adminName = name;
        if (isVip) {
          _sectionScope = 'vip';
          _unlocked = true;
        } else if (isAdmin) {
          _sectionScope = gender == 'female' ? 'female' : 'male';
          _unlocked = true;
        }
      });
    }
  }

  void _verifyAdminCode() {
    final code = _pinCtrl.text.trim();
    if (code == '3939') {
      setState(() {
        _sectionScope = 'male';
        _unlocked = true;
        _errorMsg = '';
      });
    } else if (code == '3999') {
      setState(() {
        _sectionScope = 'female';
        _unlocked = true;
        _errorMsg = '';
      });
    } else if (code == '3900' || code == '780780') {
      setState(() {
        _sectionScope = 'vip';
        _unlocked = true;
        _errorMsg = '';
      });
    } else {
      setState(() {
        _errorMsg = AppPrefs.tr(
          'رمز الدخول غير صحيح. أدخل رمز الشطر أو الإدارة.',
          'Invalid access code. Enter section or VIP code.',
        );
      });
    }
  }

  String get _panelTitle {
    if (_sectionScope == 'vip') {
      return AppPrefs.tr(
          'لوحة إدارة الدفعة العامة (VIP)', 'Batch General Admin (VIP)');
    }
    if (_sectionScope == 'female') {
      return AppPrefs.tr(
          'لوحة إدارة شطر الطالبات', 'Female Section Admin Panel');
    }
    return AppPrefs.tr('لوحة إدارة شطر الطلاب', 'Male Section Admin Panel');
  }

  Widget _samsungGroupCard(BuildContext context, List<Widget> children) {
    if (children.isEmpty) return const SizedBox.shrink();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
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

  Widget _samsungAdminTile({
    required IconData icon,
    required Color iconBg,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
      leading: Container(
        width: 42,
        height: 42,
        decoration: BoxDecoration(
          color: iconBg,
          borderRadius: BorderRadius.circular(13),
        ),
        child: Icon(icon, color: Colors.white, size: 22),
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
      trailing: Icon(
        AppPrefs.isEnglish
            ? Icons.chevron_right_rounded
            : Icons.chevron_left_rounded,
        color: Colors.grey,
      ),
      onTap: onTap,
    );
  }

  bool _matches(String ar, String en, String subAr, String subEn) {
    if (_searchQuery.isEmpty) return true;
    final q = _searchQuery.toLowerCase();
    return ar.toLowerCase().contains(q) ||
        en.toLowerCase().contains(q) ||
        subAr.toLowerCase().contains(q) ||
        subEn.toLowerCase().contains(q);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    const primary = AppPrefs.pharmaPrimary;

    if (!_unlocked) {
      return Directionality(
        textDirection: AppPrefs.textDirection,
        child: Scaffold(
          backgroundColor:
              isDark ? AppPrefs.darkScaffoldBg : AppPrefs.pharmaScaffoldBg,
          appBar: AppBar(
            title: Text(AppPrefs.tr('بوابة الإدارة والمناديب', 'Admin Portal')),
          ),
          body: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Card(
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(24)),
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircleAvatar(
                        radius: 34,
                        backgroundColor: primary.withOpacity(0.14),
                        child: const Icon(Icons.admin_panel_settings_rounded,
                            size: 38, color: primary),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        AppPrefs.tr('رمز التحقق الإداري', 'Admin Access Code'),
                        style: const TextStyle(
                            fontSize: 19, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        AppPrefs.tr(
                          'أدخل رمز شطر الطلاب أو الطالبات أو إدارة VIP للمتابعة',
                          'Enter Male, Female, or VIP admin code to continue',
                        ),
                        textAlign: TextAlign.center,
                        style:
                            const TextStyle(fontSize: 12.5, color: Colors.grey),
                      ),
                      const SizedBox(height: 18),
                      TextField(
                        controller: _pinCtrl,
                        keyboardType: TextInputType.number,
                        obscureText: true,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                            fontSize: 20,
                            letterSpacing: 6,
                            fontWeight: FontWeight.bold),
                        decoration: InputDecoration(
                          hintText: '••••',
                          errorText: _errorMsg.isEmpty ? null : _errorMsg,
                          border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14)),
                        ),
                      ),
                      const SizedBox(height: 16),
                      SizedBox(
                        width: double.infinity,
                        height: 48,
                        child: ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: primary,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14)),
                          ),
                          onPressed: _verifyAdminCode,
                          child: Text(
                            AppPrefs.tr('دخول لوحة الإدارة', 'Enter Admin Panel'),
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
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

    final group1 = <Widget>[
      if (_matches(
        'الإعلانات والتصويت والتقويم',
        'Announcements, Polls & Calendar',
        'نشر إعلانات الدفعة، استطلاعات الرأي، والمناسبات',
        'Publish batch announcements, polls & events',
      ))
        _samsungAdminTile(
          icon: Icons.campaign_rounded,
          iconBg: const Color(0xFF00897B),
          title: AppPrefs.tr(
              'الإعلانات والتصويت والتقويم', 'Announcements, Polls & Calendar'),
          subtitle: AppPrefs.tr(
              'نشر إعلان في الشريط العلوي، تصويت، أو مناسبة',
              'Post top banner news, poll, or calendar event'),
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) =>
                  _AdminAnnouncementsSubPage(sectionScope: _sectionScope),
            ),
          ),
        ),
    ];

    final group2 = <Widget>[
      if (_matches(
        'المواد والمحاضرات والملفات',
        'Subjects, Lectures & Files',
        'إضافة المواد الدراسية ورفع ملفات PDF والملخصات',
        'Add subjects and upload PDFs & lecture files',
      ))
        _samsungAdminTile(
          icon: Icons.menu_book_rounded,
          iconBg: const Color(0xFF1E88E5),
          title: AppPrefs.tr(
              'المواد والمحاضرات والملفات', 'Subjects, Lectures & Files'),
          subtitle: AppPrefs.tr(
              'إدارة المواد الدراسية ورفع المحاضرات النظري والعملي',
              'Manage courses and upload theory & practical files'),
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) =>
                  _AdminMaterialsSubPage(sectionScope: _sectionScope),
            ),
          ),
        ),
      if (_matches(
        'بنك الأسئلة والاختبارات',
        'Question Bank & Quizzes',
        'إضافة وتعديل أسئلة الاختيار من متعدد للمواد',
        'Add and edit MCQ practice questions for subjects',
      ))
        _samsungAdminTile(
          icon: Icons.quiz_rounded,
          iconBg: const Color(0xFF8E24AA),
          title:
              AppPrefs.tr('بنك الأسئلة والاختبارات', 'Question Bank & Quizzes'),
          subtitle: AppPrefs.tr(
              'إضافة أسئلة تدريبية للطلاب في كل مادة',
              'Add practice quiz questions per subject'),
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const _AdminQuestionsSubPage()),
          ),
        ),
    ];

    final group3 = <Widget>[
      if (_matches(
        'الجدول الدراسي وكشف الحضور',
        'Schedule & Attendance Logs',
        'تعديل جدول المحاضرات ومراجعة وتصدير كشوف التحضير',
        'Edit lecture schedule and export attendance records',
      ))
        _samsungAdminTile(
          icon: Icons.event_available_rounded,
          iconBg: const Color(0xFF2E7D32),
          title: AppPrefs.tr(
              'الجدول الدراسي وكشف الحضور', 'Schedule & Attendance Logs'),
          subtitle: AppPrefs.tr(
              'إدارة جدول المحاضرات الأسبوعي وسجلات حضور الطلاب',
              'Manage weekly schedule and student attendance sheets'),
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) =>
                  _AdminScheduleAttendanceSubPage(sectionScope: _sectionScope),
            ),
          ),
        ),
      if (_matches(
        'إدارة الطلاب وفك الارتباط',
        'Students & Device Unlink',
        'مراجعة طلبات تغيير الهاتف وإضافة طلاب الدفعة',
        'Review device unlink requests and manage students',
      ))
        _samsungAdminTile(
          icon: Icons.people_alt_rounded,
          iconBg: const Color(0xFFEF6C00),
          title: AppPrefs.tr(
              'إدارة الطلاب وفك الارتباط', 'Students & Device Unlink'),
          subtitle: AppPrefs.tr(
              'الموافقة على طلبات فك ارتباط الأجهزة وتحديث البيانات',
              'Approve device unlink requests and student records'),
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) =>
                  _AdminStudentsSubPage(sectionScope: _sectionScope),
            ),
          ),
        ),
    ];

    final group4 = <Widget>[
      if (_sectionScope == 'vip' &&
          _matches(
            'إعدادات التطبيق والتحديثات (VIP)',
            'App Settings & Updates (VIP)',
            'نشر تحديثات APK، دليل الاستخدام PDF، وإعدادات الدفعة',
            'Publish APK updates, PDF user guide & global config',
          ))
        _samsungAdminTile(
          icon: Icons.system_update_rounded,
          iconBg: const Color(0xFFD81B60),
          title: AppPrefs.tr(
              'إعدادات التطبيق والتحديثات (VIP)', 'App Settings & Updates'),
          subtitle: AppPrefs.tr(
              'إدارة رابط التحديث التلقائي، المستوى النشط، ودليل الاستخدام',
              'Manage OTA update link, active level & user guide PDF'),
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const _AdminVipSettingsSubPage()),
          ),
        ),
    ];

    return Directionality(
      textDirection: AppPrefs.textDirection,
      child: Scaffold(
        backgroundColor:
            isDark ? AppPrefs.darkScaffoldBg : AppPrefs.pharmaScaffoldBg,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          title: _isSearching
              ? TextField(
                  controller: _searchCtrl,
                  autofocus: true,
                  onChanged: (v) => setState(() => _searchQuery = v.trim()),
                  decoration: InputDecoration(
                    hintText: AppPrefs.tr(
                        'ابحث في أدوات الإدارة...', 'Search admin tools...'),
                    border: InputBorder.none,
                  ),
                )
              : Text(
                  _panelTitle,
                  style: const TextStyle(
                      fontWeight: FontWeight.bold, fontSize: 18.5),
                ),
          actions: [
            IconButton(
              icon: Icon(
                  _isSearching ? Icons.close_rounded : Icons.search_rounded),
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
              tooltip: AppPrefs.tr('قفل لوحة الإدارة', 'Lock Admin Panel'),
              icon: const Icon(Icons.lock_outline_rounded),
              onPressed: () => setState(() {
                _unlocked = false;
                _pinCtrl.clear();
              }),
            ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 28),
          children: [
            if (_searchQuery.isEmpty)
              _samsungGroupCard(context, [
                ListTile(
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  leading: CircleAvatar(
                    radius: 26,
                    backgroundColor: primary.withOpacity(0.15),
                    child: const Icon(Icons.verified_user_rounded,
                        color: primary, size: 28),
                  ),
                  title: Text(
                    _adminName,
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 15.5),
                  ),
                  subtitle: Text(
                    _sectionScope == 'vip'
                        ? AppPrefs.tr(
                            'صلاحية كاملة لكافة أقسام الدفعة',
                            'Full access across all batch sections')
                        : _sectionScope == 'female'
                            ? AppPrefs.tr('نطاق الإدارة: شطر الطالبات فقط',
                                'Scope: Female Section Only')
                            : AppPrefs.tr('نطاق الإدارة: شطر الطلاب فقط',
                                'Scope: Male Section Only'),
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
}

/// ----------------------------------------------------------------------------
/// 1. الصفحة الفرعية: الإعلانات والتصويت والتقويم
/// ----------------------------------------------------------------------------
class _AdminAnnouncementsSubPage extends StatefulWidget {
  final String sectionScope;
  const _AdminAnnouncementsSubPage({required this.sectionScope});

  @override
  State<_AdminAnnouncementsSubPage> createState() =>
      _AdminAnnouncementsSubPageState();
}

class _AdminAnnouncementsSubPageState
    extends State<_AdminAnnouncementsSubPage> {
  final TextEditingController _titleCtrl = TextEditingController();
  final TextEditingController _descCtrl = TextEditingController();
  final TextEditingController _linkCtrl = TextEditingController();
  final TextEditingController _eventDateCtrl = TextEditingController();
  final TextEditingController _eventTextCtrl = TextEditingController();
  late String _targetScope;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _targetScope = widget.sectionScope == 'vip' ? 'all' : widget.sectionScope;
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _descCtrl.dispose();
    _linkCtrl.dispose();
    _eventDateCtrl.dispose();
    _eventTextCtrl.dispose();
    super.dispose();
  }

  Future<void> _publishAnnouncement() async {
    if (_titleCtrl.text.trim().isEmpty) return;
    setState(() => _busy = true);
    try {
      await Supabase.instance.client.from('announcements').insert({
        'title': _titleCtrl.text.trim(),
        'description': _descCtrl.text.trim(),
        'external_url': _linkCtrl.text.trim(),
        'target_gender': _targetScope,
      });
      await NotificationService.sendPushNotification(
        title: '📢 إعلان جديد: ${_titleCtrl.text.trim()}',
        body: _descCtrl.text.trim().isEmpty
            ? 'تم نشر إعلان جديد في لوحة الدفعة'
            : _descCtrl.text.trim(),
        category: 'academic',
      );
      _titleCtrl.clear();
      _descCtrl.clear();
      _linkCtrl.clear();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppPrefs.tr(
                '✅ تم نشر الإعلان بنجاح!', '✅ Announcement published!')),
            backgroundColor: Colors.green,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    const primary = AppPrefs.pharmaPrimary;

    return Directionality(
      textDirection: AppPrefs.textDirection,
      child: Scaffold(
        backgroundColor:
            isDark ? AppPrefs.darkScaffoldBg : AppPrefs.pharmaScaffoldBg,
        appBar: AppBar(
          title: Text(AppPrefs.tr(
              'الإعلانات والتصويت والتقويم', 'Announcements & Calendar')),
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(22)),
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      AppPrefs.tr('نشر إعلان جديد في الشريط العلوي',
                          'Publish Top Banner Announcement'),
                      style: const TextStyle(
                          fontWeight: FontWeight.bold, fontSize: 16),
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: _titleCtrl,
                      decoration: InputDecoration(
                        labelText:
                            AppPrefs.tr('عنوان الإعلان (إلزامي)', 'Title'),
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14)),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _descCtrl,
                      maxLines: 3,
                      decoration: InputDecoration(
                        labelText: AppPrefs.tr(
                            'التفاصيل (اختياري)', 'Description (Optional)'),
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14)),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _linkCtrl,
                      decoration: InputDecoration(
                        labelText: AppPrefs.tr(
                            'رابط خارجي (اختياري)', 'External Link (Optional)'),
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14)),
                      ),
                    ),
                    if (widget.sectionScope == 'vip') ...[
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        value: _targetScope,
                        decoration: InputDecoration(
                          labelText: AppPrefs.tr('نطاق الظهور', 'Target Scope'),
                          border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14)),
                        ),
                        items: [
                          DropdownMenuItem(
                              value: 'all',
                              child: Text(AppPrefs.tr(
                                  'عام للشطرين (طلاب وطالبات)',
                                  'All Sections'))),
                          DropdownMenuItem(
                              value: 'male',
                              child: Text(AppPrefs.tr(
                                  'شطر الطلاب فقط', 'Male Section Only'))),
                          DropdownMenuItem(
                              value: 'female',
                              child: Text(AppPrefs.tr(
                                  'شطر الطالبات فقط', 'Female Section Only'))),
                        ],
                        onChanged: (v) {
                          if (v != null) setState(() => _targetScope = v);
                        },
                      ),
                    ],
                    const SizedBox(height: 16),
                    SizedBox(
                      height: 48,
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: primary,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14)),
                        ),
                        icon: const Icon(Icons.publish_rounded),
                        label: Text(
                          AppPrefs.tr('نشر الإعلان الآن', 'Publish Now'),
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        onPressed: _busy ? null : _publishAnnouncement,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
            Card(
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(22)),
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      AppPrefs.tr('إضافة مناسبة للتقويم', 'Add Calendar Event'),
                      style: const TextStyle(
                          fontWeight: FontWeight.bold, fontSize: 16),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _eventDateCtrl,
                      decoration: InputDecoration(
                        labelText:
                            AppPrefs.tr('التاريخ (مثال: 15-05)', 'Date (DD-MM)'),
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14)),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _eventTextCtrl,
                      decoration: InputDecoration(
                        labelText: AppPrefs.tr('نص المناسبة', 'Event Text'),
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14)),
                      ),
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.event_note_rounded),
                      label: Text(AppPrefs.tr(
                          'حفظ المناسبة في تقويم التطبيق', 'Save Event')),
                      onPressed: () async {
                        if (_eventTextCtrl.text.trim().isEmpty) return;
                        try {
                          await Supabase.instance.client
                              .from('app_settings')
                              .upsert({
                            'key':
                                'calendar_event_${_eventDateCtrl.text.trim()}',
                            'value': _eventTextCtrl.text.trim(),
                          });
                          _eventDateCtrl.clear();
                          _eventTextCtrl.clear();
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(AppPrefs.tr(
                                    '✅ تم حفظ المناسبة بنجاح!',
                                    '✅ Event saved!')),
                                backgroundColor: Colors.green,
                              ),
                            );
                          }
                        } catch (_) {}
                      },
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// ----------------------------------------------------------------------------
/// 2. الصفحة الفرعية: المواد والمحاضرات والملفات
/// ----------------------------------------------------------------------------
class _AdminMaterialsSubPage extends StatefulWidget {
  final String sectionScope;
  const _AdminMaterialsSubPage({required this.sectionScope});

  @override
  State<_AdminMaterialsSubPage> createState() => _AdminMaterialsSubPageState();
}

class _AdminMaterialsSubPageState extends State<_AdminMaterialsSubPage> {
  final TextEditingController _newSubjectCtrl = TextEditingController();
  final TextEditingController _doctorCtrl = TextEditingController();
  final TextEditingController _matTitleCtrl = TextEditingController();
  final TextEditingController _matUrlCtrl = TextEditingController();
  final TextEditingController _lecNumCtrl =
      TextEditingController(text: 'محاضرة 1');

  List<Map<String, dynamic>> _subjects = [];
  int? _selectedSubjectId;
  String _selectedCategory = 'theory';
  bool _uploading = false;

  @override
  void initState() {
    super.initState();
    _loadSubjects();
  }

  @override
  void dispose() {
    _newSubjectCtrl.dispose();
    _doctorCtrl.dispose();
    _matTitleCtrl.dispose();
    _matUrlCtrl.dispose();
    _lecNumCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadSubjects() async {
    try {
      final rows =
          await Supabase.instance.client.from('subjects').select().order('id');
      if (mounted) {
        setState(() {
          _subjects = rows.map((e) => Map<String, dynamic>.from(e)).toList();
          if (_subjects.isNotEmpty && _selectedSubjectId == null) {
            _selectedSubjectId = (_subjects.first['id'] as num).toInt();
          }
        });
      }
    } catch (_) {}
  }

  Future<void> _pickAndUploadFileToSupabase() async {
    final res = await FilePicker.platform.pickFiles();
    if (res == null || res.files.single.path == null) return;

    setState(() => _uploading = true);
    try {
      final file = File(res.files.single.path!);
      final ext = res.files.single.extension ?? 'pdf';
      final fileName =
          'mat_${DateTime.now().millisecondsSinceEpoch}.$ext';

      await Supabase.instance.client.storage
          .from('materials')
          .upload(fileName, file);
      final publicUrl = Supabase.instance.client.storage
          .from('materials')
          .getPublicUrl(fileName);

      if (mounted) {
        setState(() {
          _matUrlCtrl.text = publicUrl;
          if (_matTitleCtrl.text.trim().isEmpty) {
            _matTitleCtrl.text = res.files.single.name;
          }
          _uploading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _uploading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    const primary = AppPrefs.pharmaPrimary;

    return Directionality(
      textDirection: AppPrefs.textDirection,
      child: Scaffold(
        backgroundColor:
            isDark ? AppPrefs.darkScaffoldBg : AppPrefs.pharmaScaffoldBg,
        appBar: AppBar(
          title: Text(AppPrefs.tr(
              'المواد والمحاضرات والملفات', 'Subjects & Materials')),
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(22)),
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      AppPrefs.tr('رفع محاضرة أو ملخص جديد',
                          'Upload New Lecture or File'),
                      style: const TextStyle(
                          fontWeight: FontWeight.bold, fontSize: 16),
                    ),
                    const SizedBox(height: 12),
                    if (_subjects.isNotEmpty)
                      DropdownButtonFormField<int>(
                        value: _selectedSubjectId,
                        decoration: InputDecoration(
                          labelText:
                              AppPrefs.tr('اختر المادة الدراسية', 'Subject'),
                          border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14)),
                        ),
                        items: _subjects
                            .map(
                              (s) => DropdownMenuItem<int>(
                                value: (s['id'] as num).toInt(),
                                child: Text(
                                    (s['name'] ?? s['title'] ?? '').toString()),
                              ),
                            )
                            .toList(),
                        onChanged: (v) =>
                            setState(() => _selectedSubjectId = v),
                      ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      value: _selectedCategory,
                      decoration: InputDecoration(
                        labelText: AppPrefs.tr('القسم', 'Category'),
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14)),
                      ),
                      items: [
                        DropdownMenuItem(
                            value: 'theory',
                            child: Text(AppPrefs.tr('نظري', 'Theory'))),
                        DropdownMenuItem(
                            value: 'practical',
                            child: Text(AppPrefs.tr('عملي', 'Practical'))),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _selectedCategory = v);
                      },
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _matTitleCtrl,
                      decoration: InputDecoration(
                        labelText: AppPrefs.tr('عنوان الملف', 'File Title'),
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14)),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _lecNumCtrl,
                      decoration: InputDecoration(
                        labelText: AppPrefs.tr('رقم المحاضرة', 'Lecture Label'),
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14)),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _matUrlCtrl,
                            decoration: InputDecoration(
                              labelText: AppPrefs.tr('رابط الملف', 'File URL'),
                              border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(14)),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.teal.shade700,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 14),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14)),
                          ),
                          icon: const Icon(Icons.upload_file_rounded, size: 18),
                          label: Text(_uploading
                              ? '...'
                              : AppPrefs.tr('رفع ملف', 'Upload')),
                          onPressed:
                              _uploading ? null : _pickAndUploadFileToSupabase,
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    SizedBox(
                      height: 48,
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: primary,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14)),
                        ),
                        icon: const Icon(Icons.check_circle_rounded),
                        label: Text(
                          AppPrefs.tr('حفظ ونشر الملف للطلاب', 'Save Material'),
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        onPressed: () async {
                          if (_selectedSubjectId == null ||
                              _matTitleCtrl.text.trim().isEmpty ||
                              _matUrlCtrl.text.trim().isEmpty) return;
                          await Supabase.instance.client
                              .from('materials')
                              .insert({
                            'subject_id': _selectedSubjectId,
                            'title': _matTitleCtrl.text.trim(),
                            'lecture_number': _lecNumCtrl.text.trim(),
                            'file_url': _matUrlCtrl.text.trim(),
                            'category': _selectedCategory,
                          });
                          _matTitleCtrl.clear();
                          _matUrlCtrl.clear();
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(AppPrefs.tr(
                                    '✅ تم إضافة الملف للمادة بنجاح!',
                                    '✅ Material added!')),
                                backgroundColor: Colors.green,
                              ),
                            );
                          }
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
            Card(
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(22)),
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      AppPrefs.tr(
                          'إضافة مقرر دراسي جديد', 'Add New Academic Subject'),
                      style: const TextStyle(
                          fontWeight: FontWeight.bold, fontSize: 16),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _newSubjectCtrl,
                      decoration: InputDecoration(
                        labelText: AppPrefs.tr('اسم المادة', 'Subject Name'),
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14)),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _doctorCtrl,
                      decoration: InputDecoration(
                        labelText:
                            AppPrefs.tr('اسم دكتور المادة', 'Doctor Name'),
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14)),
                      ),
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.add_circle_outline_rounded),
                      label: Text(AppPrefs.tr('إضافة المادة', 'Add Subject')),
                      onPressed: () async {
                        if (_newSubjectCtrl.text.trim().isEmpty) return;
                        await Supabase.instance.client.from('subjects').insert({
                          'name': _newSubjectCtrl.text.trim(),
                          'doctor_name': _doctorCtrl.text.trim(),
                        });
                        _newSubjectCtrl.clear();
                        _doctorCtrl.clear();
                        await _loadSubjects();
                      },
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// ----------------------------------------------------------------------------
/// 3. الصفحة الفرعية: بنك الأسئلة
/// ----------------------------------------------------------------------------
class _AdminQuestionsSubPage extends StatefulWidget {
  const _AdminQuestionsSubPage();

  @override
  State<_AdminQuestionsSubPage> createState() => _AdminQuestionsSubPageState();
}

class _AdminQuestionsSubPageState extends State<_AdminQuestionsSubPage> {
  final TextEditingController _qCtrl = TextEditingController();
  final TextEditingController _aCtrl = TextEditingController();
  final TextEditingController _bCtrl = TextEditingController();
  final TextEditingController _cCtrl = TextEditingController();
  final TextEditingController _dCtrl = TextEditingController();
  int _correctIndex = 0;
  List<Map<String, dynamic>> _subjects = [];
  int? _selectedSubjectId;

  @override
  void initState() {
    super.initState();
    _loadSubjects();
  }

  Future<void> _loadSubjects() async {
    try {
      final rows =
          await Supabase.instance.client.from('subjects').select().order('id');
      if (mounted) {
        setState(() {
          _subjects = rows.map((e) => Map<String, dynamic>.from(e)).toList();
          if (_subjects.isNotEmpty) {
            _selectedSubjectId = (_subjects.first['id'] as num).toInt();
          }
        });
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    const primary = AppPrefs.pharmaPrimary;

    return Directionality(
      textDirection: AppPrefs.textDirection,
      child: Scaffold(
        backgroundColor:
            isDark ? AppPrefs.darkScaffoldBg : AppPrefs.pharmaScaffoldBg,
        appBar: AppBar(
          title: Text(AppPrefs.tr('بنك الأسئلة والاختبارات', 'Question Bank')),
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(22)),
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_subjects.isNotEmpty)
                      DropdownButtonFormField<int>(
                        value: _selectedSubjectId,
                        decoration: InputDecoration(
                          labelText: AppPrefs.tr('المادة', 'Subject'),
                          border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14)),
                        ),
                        items: _subjects
                            .map((s) => DropdownMenuItem<int>(
                                  value: (s['id'] as num).toInt(),
                                  child: Text((s['name'] ?? '').toString()),
                                ))
                            .toList(),
                        onChanged: (v) =>
                            setState(() => _selectedSubjectId = v),
                      ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _qCtrl,
                      maxLines: 2,
                      decoration: InputDecoration(
                        labelText: AppPrefs.tr('نص السؤال', 'Question'),
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14)),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                        controller: _aCtrl,
                        decoration: InputDecoration(
                            labelText: AppPrefs.tr('الخيار أ', 'Option A'))),
                    TextField(
                        controller: _bCtrl,
                        decoration: InputDecoration(
                            labelText: AppPrefs.tr('الخيار ب', 'Option B'))),
                    TextField(
                        controller: _cCtrl,
                        decoration: InputDecoration(
                            labelText: AppPrefs.tr('الخيار ج', 'Option C'))),
                    TextField(
                        controller: _dCtrl,
                        decoration: InputDecoration(
                            labelText: AppPrefs.tr('الخيار د', 'Option D'))),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<int>(
                      value: _correctIndex,
                      decoration: InputDecoration(
                        labelText:
                            AppPrefs.tr('الإجابة الصحيحة', 'Correct Option'),
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14)),
                      ),
                      items: [
                        DropdownMenuItem(
                            value: 0,
                            child: Text(AppPrefs.tr('الخيار أ', 'Option A'))),
                        DropdownMenuItem(
                            value: 1,
                            child: Text(AppPrefs.tr('الخيار ب', 'Option B'))),
                        DropdownMenuItem(
                            value: 2,
                            child: Text(AppPrefs.tr('الخيار ج', 'Option C'))),
                        DropdownMenuItem(
                            value: 3,
                            child: Text(AppPrefs.tr('الخيار د', 'Option D'))),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _correctIndex = v);
                      },
                    ),
                    const SizedBox(height: 16),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: primary,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                      icon: const Icon(Icons.add_task_rounded),
                      label: Text(AppPrefs.tr('حفظ السؤال', 'Save Question')),
                      onPressed: () async {
                        if (_selectedSubjectId == null ||
                            _qCtrl.text.trim().isEmpty) return;
                        await Supabase.instance.client
                            .from('questions')
                            .insert({
                          'subject_id': _selectedSubjectId,
                          'question_text': _qCtrl.text.trim(),
                          'option_a': _aCtrl.text.trim(),
                          'option_b': _bCtrl.text.trim(),
                          'option_c': _cCtrl.text.trim(),
                          'option_d': _dCtrl.text.trim(),
                          'correct_index': _correctIndex,
                        });
                        _qCtrl.clear();
                        _aCtrl.clear();
                        _bCtrl.clear();
                        _cCtrl.clear();
                        _dCtrl.clear();
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(AppPrefs.tr(
                                  '✅ تمت إضافة السؤال بنجاح!',
                                  '✅ Question added!')),
                              backgroundColor: Colors.green,
                            ),
                          );
                        }
                      },
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// ----------------------------------------------------------------------------
/// 4. الصفحة الفرعية: الجدول الدراسي وكشف الحضور
/// ----------------------------------------------------------------------------
class _AdminScheduleAttendanceSubPage extends StatefulWidget {
  final String sectionScope;
  const _AdminScheduleAttendanceSubPage({required this.sectionScope});

  @override
  State<_AdminScheduleAttendanceSubPage> createState() =>
      _AdminScheduleAttendanceSubPageState();
}

class _AdminScheduleAttendanceSubPageState
    extends State<_AdminScheduleAttendanceSubPage> {
  List<Map<String, dynamic>> _records = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadAttendanceRecords();
  }

  Future<void> _loadAttendanceRecords() async {
    try {
      var query =
          Supabase.instance.client.from('attendance_records').select();
      if (widget.sectionScope != 'vip') {
        query = query.eq('target_gender', widget.sectionScope);
      }
      final rows = await query.order('id', ascending: false).limit(60);
      if (mounted) {
        setState(() {
          _records = rows.map((e) => Map<String, dynamic>.from(e)).toList();
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Directionality(
      textDirection: AppPrefs.textDirection,
      child: Scaffold(
        backgroundColor:
            isDark ? AppPrefs.darkScaffoldBg : AppPrefs.pharmaScaffoldBg,
        appBar: AppBar(
          title: Text(AppPrefs.tr('كشف الحضور المسجّل', 'Attendance Records')),
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _records.isEmpty
                ? Center(
                    child: Text(
                      AppPrefs.tr('لا توجد سجلات حضور مسجلة حالياً.',
                          'No attendance records found.'),
                      style: const TextStyle(color: Colors.grey),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.all(16),
                    itemCount: _records.length,
                    itemBuilder: (_, idx) {
                      final r = _records[idx];
                      return Card(
                        margin: const EdgeInsets.only(bottom: 10),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(18)),
                        child: ListTile(
                          leading: const CircleAvatar(
                            backgroundColor: Color(0xFFE0F2F1),
                            child: Icon(Icons.check_circle_rounded,
                                color: AppPrefs.pharmaPrimary),
                          ),
                          title: Text(
                            (r['student_name'] ?? '').toString(),
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          subtitle: Text(
                            '${r['student_id']} • ${r['subject_name'] ?? r['session_code'] ?? ''}',
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                      );
                    },
                  ),
      ),
    );
  }
}

/// ----------------------------------------------------------------------------
/// 5. الصفحة الفرعية: إدارة الطلاب وفك الارتباط
/// ----------------------------------------------------------------------------
class _AdminStudentsSubPage extends StatefulWidget {
  final String sectionScope;
  const _AdminStudentsSubPage({required this.sectionScope});

  @override
  State<_AdminStudentsSubPage> createState() => _AdminStudentsSubPageState();
}

class _AdminStudentsSubPageState extends State<_AdminStudentsSubPage> {
  List<Map<String, dynamic>> _requests = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadRequests();
  }

  Future<void> _loadRequests() async {
    try {
      final rows = await Supabase.instance.client
          .from('device_unlock_requests')
          .select()
          .eq('status', 'pending')
          .order('id', ascending: false);
      if (mounted) {
        setState(() {
          _requests = rows.map((e) => Map<String, dynamic>.from(e)).toList();
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _approveRequest(Map<String, dynamic> req) async {
    try {
      await Supabase.instance.client.from('students').update({
        'device_id': (req['new_device_id'] ?? '').toString(),
      }).eq('student_id', req['student_id']);

      await Supabase.instance.client
          .from('device_unlock_requests')
          .update({'status': 'approved'}).eq('id', req['id']);

      await _loadRequests();
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Directionality(
      textDirection: AppPrefs.textDirection,
      child: Scaffold(
        backgroundColor:
            isDark ? AppPrefs.darkScaffoldBg : AppPrefs.pharmaScaffoldBg,
        appBar: AppBar(
          title: Text(AppPrefs.tr(
              'طلبات فك ارتباط الأجهزة', 'Device Unlink Requests')),
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _requests.isEmpty
                ? Center(
                    child: Text(
                      AppPrefs.tr('لا توجد طلبات فك ارتباط معلّقة.',
                          'No pending unlock requests.'),
                      style: const TextStyle(color: Colors.grey),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.all(16),
                    itemCount: _requests.length,
                    itemBuilder: (_, idx) {
                      final r = _requests[idx];
                      return Card(
                        margin: const EdgeInsets.only(bottom: 10),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(18)),
                        child: ListTile(
                          title: Text(
                            (r['student_name'] ?? '').toString(),
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          subtitle: Text('${r['student_id']}'),
                          trailing: ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppPrefs.pharmaPrimary,
                              foregroundColor: Colors.white,
                            ),
                            onPressed: () => _approveRequest(r),
                            child: Text(AppPrefs.tr('موافقة', 'Approve')),
                          ),
                        ),
                      );
                    },
                  ),
      ),
    );
  }
}

/// ----------------------------------------------------------------------------
/// 6. الصفحة الفرعية: إعدادات التطبيق والتحديثات (VIP)
/// ----------------------------------------------------------------------------
class _AdminVipSettingsSubPage extends StatefulWidget {
  const _AdminVipSettingsSubPage();

  @override
  State<_AdminVipSettingsSubPage> createState() =>
      _AdminVipSettingsSubPageState();
}

class _AdminVipSettingsSubPageState extends State<_AdminVipSettingsSubPage> {
  final TextEditingController _verCtrl = TextEditingController();
  final TextEditingController _apkUrlCtrl = TextEditingController();
  final TextEditingController _notesCtrl = TextEditingController();
  final TextEditingController _levelCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _loadCurrentSettings();
  }

  Future<void> _loadCurrentSettings() async {
    try {
      final rows = await Supabase.instance.client
          .from('app_settings')
          .select('key, value');
      for (final r in rows) {
        final k = (r['key'] ?? '').toString();
        final v = (r['value'] ?? '').toString();
        if (k == 'latest_version') _verCtrl.text = v;
        if (k == 'apk_download_url') _apkUrlCtrl.text = v;
        if (k == 'release_notes') _notesCtrl.text = v;
        if (k == 'active_level_label') _levelCtrl.text = v;
      }
      if (mounted) setState(() {});
    } catch (_) {}
  }

  Future<void> _saveVipSettings() async {
    try {
      await Supabase.instance.client.from('app_settings').upsert([
        {'key': 'latest_version', 'value': _verCtrl.text.trim()},
        {'key': 'apk_download_url', 'value': _apkUrlCtrl.text.trim()},
        {'key': 'release_notes', 'value': _notesCtrl.text.trim()},
        {'key': 'active_level_label', 'value': _levelCtrl.text.trim()},
      ]);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppPrefs.tr(
                '✅ تم حفظ إعدادات التحديث والمستوى بنجاح!',
                '✅ VIP settings saved!')),
            backgroundColor: Colors.green,
          ),
        );
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    const primary = AppPrefs.pharmaPrimary;

    return Directionality(
      textDirection: AppPrefs.textDirection,
      child: Scaffold(
        backgroundColor:
            isDark ? AppPrefs.darkScaffoldBg : AppPrefs.pharmaScaffoldBg,
        appBar: AppBar(
          title: Text(AppPrefs.tr('إعدادات التحديثات والمستوى (VIP)',
              'VIP Updates & Level Config')),
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(22)),
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      controller: _verCtrl,
                      decoration: InputDecoration(
                        labelText: AppPrefs.tr(
                            'رقم آخر إصدار (مثال: 1.7.0)', 'Latest Version'),
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14)),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _apkUrlCtrl,
                      decoration: InputDecoration(
                        labelText:
                            AppPrefs.tr('رابط تحميل ملف APK', 'APK URL'),
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14)),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _notesCtrl,
                      maxLines: 2,
                      decoration: InputDecoration(
                        labelText:
                            AppPrefs.tr('ملاحظات التحديث', 'Release Notes'),
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14)),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _levelCtrl,
                      decoration: InputDecoration(
                        labelText: AppPrefs.tr(
                            'عنوان المستوى الدراسي النشط', 'Active Level Label'),
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14)),
                      ),
                    ),
                    const SizedBox(height: 16),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: primary,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                      icon: const Icon(Icons.save_rounded),
                      label: Text(AppPrefs.tr(
                          'حفظ ونشر الإعدادات', 'Save & Publish Settings')),
                      onPressed: _saveVipSettings,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
