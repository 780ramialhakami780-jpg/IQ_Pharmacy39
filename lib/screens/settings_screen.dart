import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:syncfusion_flutter_pdfviewer/pdfviewer.dart';
import '../app_prefs.dart';
import '../main.dart';
import '../services/local_storage_manager.dart';
import '../services/notification_service.dart';

class SettingsScreen extends StatefulWidget {
  final VoidCallback onSyncNow;
  const SettingsScreen({super.key, required this.onSyncNow});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  String _studentName = '';
  String _studentId = '';
  String _studentGender = 'male';
  String _uniEmail = '';
  String _practicalGroup = 'A';
  String _roleLabel = '';
  String _avatarPath = '';
  String _lastSync = 'الآن';

  bool _isSearching = false;
  String _searchQuery = '';
  final TextEditingController _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _loadAccountInfo();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadAccountInfo() async {
    final prefs = await SharedPreferences.getInstance();
    final isAdmin = prefs.getBool('is_admin') ?? false;
    final isVip = prefs.getBool('is_vip_admin') ?? false;
    if (!mounted) return;
    setState(() {
      _studentName = prefs.getString('student_name') ?? 'طالب صناع الدواء';
      _studentId = prefs.getString('student_id') ?? '---';
      _studentGender = prefs.getString('student_gender') ?? 'male';
      _uniEmail = prefs.getString('university_email') ?? '';
      _practicalGroup = prefs.getString('practical_group') ?? 'A';
      _avatarPath = prefs.getString('student_avatar_path') ?? '';
      _lastSync = prefs.getString('last_sync_label') ?? 'متزامن';
      if (isVip) {
        _roleLabel =
            AppPrefs.tr('إدارة VIP / مطور التطبيق', 'VIP Admin / Developer');
      } else if (isAdmin) {
        _roleLabel =
            AppPrefs.tr('مشرف / مندوب الدفعة', 'Batch Admin / Representative');
      } else {
        _roleLabel =
            AppPrefs.tr('طالب / طالبة — دفعة 39', 'Student — Batch 39');
      }
    });
  }

  Widget _samsungGroupCard(BuildContext context, List<Widget> children) {
    if (children.isEmpty) return const SizedBox.shrink();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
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
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      leading: Container(
        width: 40,
        height: 40,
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

  bool _matchesSearch(String ar, String en, String subAr, String subEn) {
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
    final hasAvatar = _avatarPath.isNotEmpty && File(_avatarPath).existsSync();

    return ValueListenableBuilder<int>(
      valueListenable: AppPrefs.settingsNotifier,
      builder: (context, _, __) {
        final List<Widget> notificationsGroup = [
          if (_matchesSearch(
            'الإشعارات',
            'Notifications',
            'إشعارات الدفعة، التكاليف، النغمة الموحدة، والأذكار',
            'Batch, assignments, unified tone & reminders',
          ))
            _samsungNavTile(
              icon: Icons.notifications_active_rounded,
              iconBg: const Color(0xFFEF5350),
              title: AppPrefs.tr('الإشعارات', 'Notifications'),
              subtitle: AppPrefs.tr(
                'إشعارات الدفعة، النغمة الموحدة، الاهتزاز، والأذكار',
                'Batch alerts, unified tone, vibration & reminders',
              ),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                    builder: (_) => const _NotificationsSubPage()),
              ),
            ),
        ];

        final List<Widget> appearanceSecurityGroup = [
          if (_matchesSearch(
            'المظهر والخطوط',
            'Appearance and fonts',
            'الوضع الفاتح والداكن، الخلفيات، ونوع الخط',
            'Theme, wallpapers, font & size',
          ))
            _samsungNavTile(
              icon: Icons.palette_rounded,
              iconBg: const Color(0xFF26A69A),
              title: AppPrefs.tr('المظهر والخطوط', 'Appearance and fonts'),
              subtitle: AppPrefs.tr(
                'الوضع الفاتح والداكن، الخلفيات، ونوع الخط',
                'Theme, wallpapers, font & size',
              ),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                    builder: (_) => const _AppearanceAndFontsSubPage()),
              ),
            ),
          if (_matchesSearch(
            'القفل والحماية',
            'Lock and security',
            'بصمة الإصبع، بصمة الوجه، النمط، رمز PIN، وكلمة المرور',
            'Fingerprints, Face, Pattern, PIN & Password',
          ))
            _samsungNavTile(
              icon: Icons.lock_rounded,
              iconBg: const Color(0xFF42A5F5),
              title: AppPrefs.tr('القفل والحماية', 'Lock and security'),
              subtitle: _lockTypeSubtitle(),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                    builder: (_) => const _SecurityLockSubPage()),
              ),
            ),
        ];

        final List<Widget> syncGeneralGroup = [
          if (_matchesSearch(
            'المزامنة والنسخ الاحتياطي وإعادة الضبط',
            'Sync, backup and reset',
            'مزامنة البيانات، النسخ الاحتياطي، وإعادة الضبط',
            'Cloud sync, backup & factory reset',
          ))
            _samsungNavTile(
              icon: Icons.sync_rounded,
              iconBg: const Color(0xFF00897B),
              title: AppPrefs.tr(
                'المزامنة والنسخ الاحتياطي وإعادة الضبط',
                'Sync, backup and reset',
              ),
              subtitle: '${AppPrefs.tr('آخر مزامنة:', 'Last sync:')} $_lastSync',
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => _SyncAndResetSubPage(
                    onSyncNow: () async {
                      widget.onSyncNow();
                      final now = DateTime.now();
                      final lbl =
                          '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
                      final prefs = await SharedPreferences.getInstance();
                      await prefs.setString('last_sync_label', lbl);
                      if (mounted) setState(() => _lastSync = lbl);
                    },
                  ),
                ),
              ),
            ),
          if (_matchesSearch(
            'الإدارة العامة واللغة',
            'General management and language',
            'اللغة، مجموعة العملي، وعرض المواد',
            'Language, practical group & layout',
          ))
            _samsungNavTile(
              icon: Icons.tune_rounded,
              iconBg: const Color(0xFF5C6BC0),
              title: AppPrefs.tr(
                'الإدارة العامة واللغة',
                'General management and language',
              ),
              subtitle: AppPrefs.tr(
                'اللغة، مجموعة العملي، وعرض المواد',
                'Language, practical group & layout',
              ),
              onTap: () async {
                await Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => const _GeneralManagementSubPage()),
                );
                _loadAccountInfo();
              },
            ),
        ];

        final List<Widget> updateAndAboutGroup = [
          if (_matchesSearch(
            'تحديث التطبيق',
            'Software update',
            'التحقق من وجود تحديثات وتثبيتها تلقائياً',
            'Check for updates and install automatically',
          ))
            _samsungNavTile(
              icon: Icons.system_update_rounded,
              iconBg: const Color(0xFF1E88E5),
              title: AppPrefs.tr('تحديث التطبيق', 'Software update'),
              subtitle: AppPrefs.tr(
                'التحقق من وجود تحديثات وتثبيتها مباشرة (v1.6.0)',
                'Check for updates and install directly (v1.6.0)',
              ),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const _AppUpdateSubPage()),
              ),
            ),
          if (_matchesSearch(
            'حول التطبيق',
            'About app',
            'معلومات الإصدار ودليل الاستخدام والتعليمات',
            'Version details & user guide',
          ))
            _samsungNavTile(
              icon: Icons.info_rounded,
              iconBg: const Color(0xFF00796B),
              title: AppPrefs.tr('حول التطبيق', 'About app'),
              subtitle: AppPrefs.tr(
                'معلومات الإصدار ودليل الاستخدام والتعليمات',
                'Version details & user guide',
              ),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const _AboutAppSubPage()),
              ),
            ),
        ];

        return Directionality(
          textDirection: AppPrefs.textDirection,
          child: AppWallpaperScaffold(
            child: Scaffold(
              backgroundColor: AppPrefs.hasActiveWallpaper
                  ? Colors.transparent
                  : (isDark
                      ? AppPrefs.darkScaffoldBg
                      : AppPrefs.pharmaScaffoldBg),
              appBar: AppBar(
                backgroundColor: Colors.transparent,
                elevation: 0,
                title: _isSearching
                    ? TextField(
                        controller: _searchCtrl,
                        autofocus: true,
                        onChanged: (v) =>
                            setState(() => _searchQuery = v.trim()),
                        decoration: InputDecoration(
                          hintText: AppPrefs.tr(
                            'ابحث في الإعدادات...',
                            'Search settings...',
                          ),
                          border: InputBorder.none,
                        ),
                      )
                    : Text(
                        AppPrefs.tr('إعدادات التطبيق', 'App Settings'),
                        style: const TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 20),
                      ),
                actions: [
                  IconButton(
                    tooltip: AppPrefs.tr('بحث في الإعدادات', 'Search settings'),
                    icon: Icon(
                      _isSearching ? Icons.close_rounded : Icons.search_rounded,
                      size: 22,
                    ),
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
                ],
              ),
              body: ListView(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 28),
                children: [
                  if (_searchQuery.isEmpty)
                    _samsungGroupCard(context, [
                      ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 10),
                        leading: CircleAvatar(
                          radius: 26,
                          backgroundColor:
                              AppPrefs.pharmaPrimary.withOpacity(0.15),
                          backgroundImage:
                              hasAvatar ? FileImage(File(_avatarPath)) : null,
                          child: hasAvatar
                              ? null
                              : Icon(
                                  _studentGender == 'female'
                                      ? Icons.face_3_rounded
                                      : Icons.face_rounded,
                                  color: AppPrefs.pharmaPrimary,
                                  size: 30,
                                ),
                        ),
                        title: Text(
                          _studentName,
                          style: const TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 15.5),
                        ),
                        subtitle: Text(
                          '${AppPrefs.tr('رقم القيد:', 'ID:')} $_studentId • ${_studentGender == 'female' ? AppPrefs.tr('شطر الطالبات', 'Female Section') : AppPrefs.tr('شطر الطلاب', 'Male Section')}',
                          style:
                              const TextStyle(fontSize: 12, color: Colors.grey),
                        ),
                        trailing: Icon(
                          AppPrefs.isEnglish
                              ? Icons.chevron_right_rounded
                              : Icons.chevron_left_rounded,
                          color: Colors.grey,
                        ),
                        onTap: () async {
                          await Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => _AccountInfoSubPage(
                                name: _studentName,
                                studentId: _studentId,
                                gender: _studentGender,
                                uniEmail: _uniEmail,
                                practicalGroup: _practicalGroup,
                                roleLabel: _roleLabel,
                                initialAvatarPath: _avatarPath,
                              ),
                            ),
                          );
                          _loadAccountInfo();
                        },
                      ),
                    ]),

                  _samsungGroupCard(context, notificationsGroup),
                  _samsungGroupCard(context, appearanceSecurityGroup),
                  _samsungGroupCard(context, syncGeneralGroup),
                  _samsungGroupCard(context, updateAndAboutGroup),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  String _lockTypeSubtitle() {
    final parts = <String>[];
    if (AppPrefs.appLockType == 'pin') {
      parts.add(AppPrefs.tr('رمز PIN', 'PIN'));
    } else if (AppPrefs.appLockType == 'password') {
      parts.add(AppPrefs.tr('كلمة مرور', 'Password'));
    } else if (AppPrefs.appLockType == 'pattern') {
      parts.add(AppPrefs.tr('نقش نمط', 'Pattern'));
    }
    if (AppPrefs.fingerprintEnabled) {
      parts.add(AppPrefs.tr('بصمة الإصبع', 'Fingerprints'));
    }
    if (AppPrefs.faceUnlockEnabled) {
      parts.add(AppPrefs.tr('بصمة الوجه', 'Face'));
    }
    if (parts.isEmpty) {
      return AppPrefs.tr('بدون قفل', 'None');
    }
    return parts.join(' • ');
  }
}

class _AccountInfoSubPage extends StatefulWidget {
  final String name;
  final String studentId;
  final String gender;
  final String uniEmail;
  final String practicalGroup;
  final String roleLabel;
  final String initialAvatarPath;

  const _AccountInfoSubPage({
    required this.name,
    required this.studentId,
    required this.gender,
    required this.uniEmail,
    required this.practicalGroup,
    required this.roleLabel,
    required this.initialAvatarPath,
  });

  @override
  State<_AccountInfoSubPage> createState() => _AccountInfoSubPageState();
}

class _AccountInfoSubPageState extends State<_AccountInfoSubPage> {
  late String _avatarPath;
  late String _currentUniEmail;
  late TextEditingController _emailCtrl;
  bool _savingEmail = false;

  @override
  void initState() {
    super.initState();
    _avatarPath = widget.initialAvatarPath;
    _currentUniEmail = widget.uniEmail.trim().isEmpty
        ? '${widget.studentId}@su.edu.ye'
        : widget.uniEmail.trim();
    _emailCtrl = TextEditingController(text: _currentUniEmail);
  }

  @override
  void dispose() {
    _emailCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickAndSaveProfilePhoto() async {
    final res = await FilePicker.platform.pickFiles(type: FileType.image);
    if (res != null && res.files.single.path != null) {
      final src = File(res.files.single.path!);
      final dir = await getApplicationDocumentsDirectory();
      final dest = File(
          '${dir.path}/student_avatar_${DateTime.now().millisecondsSinceEpoch}.jpg');
      await src.copy(dest.path);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('student_avatar_path', dest.path);
      if (mounted) {
        setState(() => _avatarPath = dest.path);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppPrefs.tr(
                '✅ تم تحديث صورتك الشخصية وحفظها بنجاح.',
                '✅ Profile photo updated and saved.',
              ),
            ),
            backgroundColor: Colors.green,
          ),
        );
      }
    }
  }

  Future<void> _linkOrUpdateUniEmail() async {
    String raw = _emailCtrl.text.trim();
    if (raw.isEmpty) return;
    if (!raw.contains('@')) {
      raw = '$raw@su.edu.ye';
    }
    setState(() => _savingEmail = true);
    try {
      await Supabase.instance.client
          .from('students')
          .update({'university_email': raw}).eq('student_id', widget.studentId);
    } catch (_) {}

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('university_email', raw);

    if (mounted) {
      setState(() {
        _currentUniEmail = raw;
        _emailCtrl.text = raw;
        _savingEmail = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            AppPrefs.tr(
              '✅ تم ربط وتحديث البريد الجامعي بنجاح.',
              '✅ University email linked and updated.',
            ),
          ),
          backgroundColor: Colors.green,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final hasAvatar = _avatarPath.isNotEmpty && File(_avatarPath).existsSync();

    return Directionality(
      textDirection: AppPrefs.textDirection,
      child: Scaffold(
        backgroundColor:
            isDark ? AppPrefs.darkScaffoldBg : AppPrefs.pharmaScaffoldBg,
        appBar: AppBar(
          title: Text(
            AppPrefs.tr('معلومات الحساب الجامعي', 'University Account Info'),
          ),
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(22)),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  children: [
                    Stack(
                      alignment: Alignment.bottomRight,
                      children: [
                        CircleAvatar(
                          radius: 44,
                          backgroundColor:
                              AppPrefs.pharmaPrimary.withOpacity(0.15),
                          backgroundImage:
                              hasAvatar ? FileImage(File(_avatarPath)) : null,
                          child: hasAvatar
                              ? null
                              : Icon(
                                  widget.gender == 'female'
                                      ? Icons.face_3_rounded
                                      : Icons.face_rounded,
                                  size: 48,
                                  color: AppPrefs.pharmaPrimary,
                                ),
                        ),
                        InkWell(
                          onTap: _pickAndSaveProfilePhoto,
                          borderRadius: BorderRadius.circular(20),
                          child: Container(
                            padding: const EdgeInsets.all(7),
                            decoration: BoxDecoration(
                              color: AppPrefs.pharmaPrimary,
                              shape: BoxShape.circle,
                              border: Border.all(color: Colors.white, width: 2),
                            ),
                            child: const Icon(Icons.camera_alt_rounded,
                                color: Colors.white, size: 16),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      widget.name,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          fontSize: 18, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      AppPrefs.tr(
                        'دفعة 39 صيدلة (صناع الدواء) — جامعة صنعاء',
                        'Batch 39 Pharmacy (Sonaa Al-Dawa) — Sanaa University',
                      ),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          color: AppPrefs.pharmaPrimary,
                          fontWeight: FontWeight.w600,
                          fontSize: 13),
                    ),
                    const SizedBox(height: 18),

                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: isDark
                            ? const Color(0xFF0F2926)
                            : const Color(0xFFE0F2F1).withOpacity(0.55),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: const Color(0xFF80CBC4),
                          width: 1.4,
                        ),
                      ),
                      child: Column(
                        children: [
                          _infoRow(
                            AppPrefs.tr('الاسم الكامل', 'Full Name'),
                            widget.name,
                          ),
                          const Divider(height: 14),
                          _infoRow(
                            AppPrefs.tr('رقم القيد الجامعي', 'Student ID'),
                            widget.studentId,
                          ),
                          const Divider(height: 14),
                          _infoRow(
                            AppPrefs.tr('الشطر الدراسي', 'Section'),
                            widget.gender == 'female'
                                ? AppPrefs.tr('شطر الطالبات', 'Female Section')
                                : AppPrefs.tr('شطر الطلاب', 'Male Section'),
                          ),
                          const Divider(height: 14),
                          _infoRow(
                            AppPrefs.tr('مجموعة العملي', 'Practical Group'),
                            AppPrefs.tr('مجموعة ${widget.practicalGroup}',
                                'Group ${widget.practicalGroup}'),
                          ),
                          const Divider(height: 14),
                          _infoRow(
                            AppPrefs.tr('الصفة', 'Role'),
                            widget.roleLabel,
                          ),
                          const Divider(height: 14),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                AppPrefs.tr(
                                    'البريد الجامعي', 'University Email'),
                                style: const TextStyle(
                                    color: Colors.grey, fontSize: 13),
                              ),
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Directionality(
                                    textDirection: TextDirection.ltr,
                                    child: Text(
                                      _currentUniEmail,
                                      style: const TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 13.5),
                                    ),
                                  ),
                                  const SizedBox(width: 5),
                                  const Icon(Icons.verified_rounded,
                                      color: Colors.teal, size: 17),
                                ],
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 18),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(
                        AppPrefs.tr(
                          'ربط أو تحديث البريد الجامعي:',
                          'Link or Update University Email:',
                        ),
                        style: const TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 13.5),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: Directionality(
                            textDirection: TextDirection.ltr,
                            child: TextField(
                              controller: _emailCtrl,
                              decoration: InputDecoration(
                                hintText: '27094070@su.edu.ye',
                                contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 14, vertical: 12),
                                border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(12)),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        SizedBox(
                          height: 48,
                          child: ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppPrefs.pharmaPrimary,
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12)),
                            ),
                            onPressed:
                                _savingEmail ? null : _linkOrUpdateUniEmail,
                            child: _savingEmail
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                        strokeWidth: 2, color: Colors.white),
                                  )
                                : Text(
                                    AppPrefs.tr('ربط', 'Link'),
                                    style: const TextStyle(
                                        fontWeight: FontWeight.bold),
                                  ),
                          ),
                        ),
                      ],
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

  Widget _infoRow(String label, String val) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: const TextStyle(color: Colors.grey, fontSize: 13)),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            val,
            textAlign: TextAlign.end,
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5),
          ),
        ),
      ],
    );
  }
}

class _NotificationsSubPage extends StatelessWidget {
  const _NotificationsSubPage();

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return ValueListenableBuilder<int>(
      valueListenable: AppPrefs.settingsNotifier,
      builder: (context, _, __) {
        return Directionality(
          textDirection: AppPrefs.textDirection,
          child: Scaffold(
            backgroundColor:
                isDark ? AppPrefs.darkScaffoldBg : AppPrefs.pharmaScaffoldBg,
            appBar:
                AppBar(title: Text(AppPrefs.tr('الإشعارات', 'Notifications'))),
            body: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Card(
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(20)),
                  child: Column(
                    children: [
                      SwitchListTile(
                        title: Text(
                          AppPrefs.tr('تفعيل جميع إشعارات التطبيق',
                              'Enable all app notifications'),
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        value: AppPrefs.notifyAll,
                        activeColor: AppPrefs.pharmaPrimary,
                        onChanged: (v) =>
                            AppPrefs.setTogglePref('notify_all', v),
                      ),
                      const Divider(height: 1),
                      ListTile(
                        leading: const Icon(Icons.music_note_rounded,
                            color: AppPrefs.pharmaPrimary),
                        title: Text(
                          AppPrefs.tr('نغمة الإشعارات الموحدة (تلقائية)',
                              'Unified App Notification Tone (Auto)'),
                          style: const TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 14),
                        ),
                        subtitle: Text(
                          AppPrefs.tr(
                            'تعمل تلقائياً مع كافة تنبيهات المحاضرات والتحضير والأذكار',
                            'Automatically rings for all lectures, attendance & dhikr alerts',
                          ),
                          style: const TextStyle(fontSize: 12),
                        ),
                        trailing: IconButton(
                          tooltip: AppPrefs.tr('تجربة النغمة', 'Test Tone'),
                          icon: const Icon(Icons.volume_up_rounded,
                              color: AppPrefs.pharmaPrimary),
                          onPressed: () {
                            NotificationService.instance
                                .playSelectedTonePreview('unified_default');
                          },
                        ),
                      ),
                      const Divider(height: 1),
                      SwitchListTile(
                        title: Text(
                          AppPrefs.tr('الاهتزاز مع الإشعارات والتحضير',
                              'Vibration with notifications & check-in'),
                        ),
                        value: AppPrefs.vibrationEnabled,
                        activeColor: AppPrefs.pharmaPrimary,
                        onChanged: (v) =>
                            AppPrefs.setTogglePref('vibration_enabled', v),
                      ),
                      const Divider(height: 1),
                      SwitchListTile(
                        title: Text(
                          AppPrefs.tr(
                              'إشعارات الدفعة والتكاليف والجدول والتحضير',
                              'Batch, assignments, schedule & attendance alerts'),
                        ),
                        value: AppPrefs.notifyAcademic,
                        activeColor: AppPrefs.pharmaPrimary,
                        onChanged: AppPrefs.notifyAll
                            ? (v) =>
                                AppPrefs.setTogglePref('notify_academic', v)
                            : null,
                      ),
                      const Divider(height: 1),
                      SwitchListTile(
                        title: Text(
                          AppPrefs.tr('إشعارات الرسائل الخاصة وردود الدعم',
                              'Private messages & support replies'),
                        ),
                        value: AppPrefs.notifyPrivate,
                        activeColor: AppPrefs.pharmaPrimary,
                        onChanged: AppPrefs.notifyAll
                            ? (v) => AppPrefs.setTogglePref('notify_private', v)
                            : null,
                      ),
                      const Divider(height: 1),
                      SwitchListTile(
                        title: Text(
                          AppPrefs.tr('كتم إشعارات دردشة الدفعة العامة',
                              'Mute public batch chat notifications'),
                        ),
                        value: AppPrefs.muteBatchChat,
                        activeColor: AppPrefs.pharmaPrimary,
                        onChanged: AppPrefs.notifyAll
                            ? (v) =>
                                AppPrefs.setTogglePref('mute_batch_chat', v)
                            : null,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                Card(
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(20)),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          AppPrefs.tr(
                            'تكرار تذكير الأذكار والأدعية الدراسية (إشعارات خلفية)',
                            'Periodic Dhikr Reminders (Background Notifications)',
                          ),
                          style: const TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 14.5),
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          children: [
                            _intervalChip(
                                context, 0, AppPrefs.tr('إيقاف', 'Off')),
                            _intervalChip(context, 15,
                                AppPrefs.tr('كل 15 دقيقة', 'Every 15m')),
                            _intervalChip(context, 30,
                                AppPrefs.tr('كل 30 دقيقة', 'Every 30m')),
                            _intervalChip(context, 60,
                                AppPrefs.tr('كل ساعة', 'Every 1h')),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _intervalChip(BuildContext context, int mins, String label) {
    final selected = AppPrefs.dhikrIntervalMinutes == mins;
    return ChoiceChip(
      label: Text(label,
          style: TextStyle(
              color: selected ? Colors.white : null,
              fontWeight: FontWeight.bold)),
      selected: selected,
      selectedColor: AppPrefs.pharmaPrimary,
      onSelected: (_) async {
        await AppPrefs.setDhikrInterval(mins);
        if (mins > 0) {
          NotificationService.instance
              .startPeriodicDhikrReminder(context: context);
        } else {
          NotificationService.instance.stopPeriodicDhikrReminder();
        }
      },
    );
  }
}

class _AppearanceAndFontsSubPage extends StatelessWidget {
  const _AppearanceAndFontsSubPage();

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return ValueListenableBuilder<int>(
      valueListenable: AppPrefs.settingsNotifier,
      builder: (context, _, __) {
        return Directionality(
          textDirection: AppPrefs.textDirection,
          child: Scaffold(
            backgroundColor:
                isDark ? AppPrefs.darkScaffoldBg : AppPrefs.pharmaScaffoldBg,
            appBar: AppBar(
                title: Text(
                    AppPrefs.tr('المظهر والخطوط', 'Appearance and fonts'))),
            body: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Card(
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(22)),
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Row(
                      children: [
                        Expanded(
                          child: _themeModeCard(
                            title: AppPrefs.tr('فاتح (صيدلاني)', 'Light'),
                            selected: !AppPrefs.isDark,
                            previewBg: const Color(0xFFF4F8F7),
                            previewCard: Colors.white,
                            onTap: () => AppPrefs.setThemePreset('light'),
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: _themeModeCard(
                            title: AppPrefs.tr('داكن (ليلي)', 'Dark'),
                            selected: AppPrefs.isDark,
                            previewBg: const Color(0xFF0F172A),
                            previewCard: const Color(0xFF1E293B),
                            onTap: () => AppPrefs.setThemePreset('dark'),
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
                  child: Column(
                    children: [
                      ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 6),
                        leading: const CircleAvatar(
                          backgroundColor: Color(0xFFE0F2F1),
                          child: Icon(Icons.wallpaper_rounded,
                              color: AppPrefs.pharmaPrimary),
                        ),
                        title: Text(
                            AppPrefs.tr('الخلفيات ودرجة التعتيم',
                                'Wallpapers & Dimming'),
                            style:
                                const TextStyle(fontWeight: FontWeight.bold)),
                        subtitle: Text(AppPrefs.tr(
                            'اختيار خلفية الدفعة أو من المعرض وضبط التعتيم',
                            'Choose batch or gallery wallpaper & dim level')),
                        trailing: Icon(AppPrefs.isEnglish
                            ? Icons.chevron_right_rounded
                            : Icons.chevron_left_rounded),
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                              builder: (_) => const _WallpapersSubPage()),
                        ),
                      ),
                      const Divider(height: 1, indent: 64),
                      ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 6),
                        leading: const CircleAvatar(
                          backgroundColor: Color(0xFFE0F2F1),
                          child: Icon(Icons.font_download_rounded,
                              color: AppPrefs.pharmaPrimary),
                        ),
                        title: Text(
                            AppPrefs.tr('نوع الخط وحجم النص',
                                'Font Style & Text Size'),
                            style:
                                const TextStyle(fontWeight: FontWeight.bold)),
                        subtitle: Text(
                            '${AppPrefs.tr('الخط الحالي:', 'Current font:')} ${AppPrefs.fontFamily}'),
                        trailing: Icon(AppPrefs.isEnglish
                            ? Icons.chevron_right_rounded
                            : Icons.chevron_left_rounded),
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                              builder: (_) => const _FontAndSizeSubPage()),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _themeModeCard({
    required String title,
    required bool selected,
    required Color previewBg,
    required Color previewCard,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Column(
        children: [
          Container(
            height: 105,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: previewBg,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: selected
                    ? AppPrefs.pharmaPrimary
                    : Colors.grey.withOpacity(0.35),
                width: selected ? 2.5 : 1,
              ),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  height: 22,
                  decoration: BoxDecoration(
                      color: previewCard,
                      borderRadius: BorderRadius.circular(6)),
                ),
                const SizedBox(height: 8),
                Container(
                  height: 22,
                  decoration: BoxDecoration(
                      color: previewCard,
                      borderRadius: BorderRadius.circular(6)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                selected
                    ? Icons.radio_button_checked_rounded
                    : Icons.radio_button_off_rounded,
                color: selected ? AppPrefs.pharmaPrimary : Colors.grey,
                size: 20,
              ),
              const SizedBox(width: 6),
              Text(title,
                  style: TextStyle(
                      fontWeight:
                          selected ? FontWeight.bold : FontWeight.normal)),
            ],
          ),
        ],
      ),
    );
  }
}

class _WallpapersSubPage extends StatelessWidget {
  const _WallpapersSubPage();

  Future<void> _pickGalleryWallpaper(BuildContext context) async {
    final res = await FilePicker.platform.pickFiles(type: FileType.image);
    if (res != null && res.files.single.path != null) {
      final src = File(res.files.single.path!);
      final dir = await getApplicationDocumentsDirectory();
      final dest = File(
          '${dir.path}/user_custom_wallpaper_${DateTime.now().millisecondsSinceEpoch}.jpg');
      await src.copy(dest.path);
      await AppPrefs.setWallpaper('gallery', dest.path);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return ValueListenableBuilder<int>(
      valueListenable: AppPrefs.settingsNotifier,
      builder: (context, _, __) {
        return Directionality(
          textDirection: AppPrefs.textDirection,
          child: AppWallpaperScaffold(
            child: Scaffold(
              backgroundColor: AppPrefs.hasActiveWallpaper
                  ? Colors.transparent
                  : (isDark
                      ? AppPrefs.darkScaffoldBg
                      : AppPrefs.pharmaScaffoldBg),
              appBar: AppBar(
                  title: Text(AppPrefs.tr(
                      'الخلفيات ودرجة التعتيم', 'Wallpapers & Dimming'))),
              body: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Card(
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(20)),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        children: [
                          Text(
                            '${AppPrefs.tr('درجة تعتيم الخلفية:', 'Wallpaper Dim:')} ${(AppPrefs.wallpaperDim * 100).round()}%',
                            style: const TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 15),
                          ),
                          const SizedBox(height: 6),
                          Slider(
                            value: AppPrefs.wallpaperDim,
                            min: 0.0,
                            max: 0.92,
                            activeColor: AppPrefs.pharmaPrimary,
                            onChanged: (v) => AppPrefs.setWallpaperDim(v),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Card(
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(20)),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppPrefs.pharmaPrimary,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(vertical: 12),
                            ),
                            icon: const Icon(Icons.photo_library_rounded),
                            label: Text(AppPrefs.tr(
                                'اختيار صورة خلفية من معرض الهاتف',
                                'Choose Wallpaper from Gallery')),
                            onPressed: () => _pickGalleryWallpaper(context),
                          ),
                          const SizedBox(height: 10),
                          OutlinedButton.icon(
                            icon: const Icon(Icons.restore_rounded),
                            label: Text(AppPrefs.tr(
                                'العودة للخلفية الصيدلانية الافتراضية',
                                'Reset to Default Background')),
                            onPressed: () => AppPrefs.setWallpaper('none', ''),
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
      },
    );
  }
}

class _FontAndSizeSubPage extends StatelessWidget {
  const _FontAndSizeSubPage();

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final builtInFonts = [
      {'key': 'system', 'label': AppPrefs.tr('تلقائي', 'System')},
      {'key': 'cairo', 'label': AppPrefs.tr('القاهرة', 'Cairo')},
      {'key': 'tajawal', 'label': AppPrefs.tr('تجوال', 'Tajawal')},
      {'key': 'amiri', 'label': AppPrefs.tr('النسخ (أميري)', 'Amiri')},
      {'key': 'ruqaa', 'label': AppPrefs.tr('الرقعة', 'Ruqaa')},
      {'key': 'almarai', 'label': AppPrefs.tr('المراعي', 'Almarai')},
    ];

    final sizes = [
      {'scale': 0.88, 'label': AppPrefs.tr('صغير', 'Small')},
      {'scale': 1.0, 'label': AppPrefs.tr('متوسط', 'Medium')},
      {'scale': 1.14, 'label': AppPrefs.tr('كبير', 'Large')},
      {'scale': 1.28, 'label': AppPrefs.tr('ضخم', 'XL')},
    ];

    return ValueListenableBuilder<int>(
      valueListenable: AppPrefs.settingsNotifier,
      builder: (context, _, __) {
        return Directionality(
          textDirection: AppPrefs.textDirection,
          child: Scaffold(
            backgroundColor:
                isDark ? AppPrefs.darkScaffoldBg : AppPrefs.pharmaScaffoldBg,
            appBar: AppBar(
                title: Text(
                    AppPrefs.tr('نوع الخط وحجم النص', 'Font & Text Size'))),
            body: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: AppPrefs.pharmaPrimary.withOpacity(0.12),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                        color: AppPrefs.pharmaPrimary.withOpacity(0.35)),
                  ),
                  child: Text(
                    AppPrefs.tr(
                      'معاينة النص: دفعة 39 صيدلة (صناع الدواء) - جامعة صنعاء',
                      'Preview: Batch 39 Pharmacy (Sonaa Al-Dawa) - Sanaa University',
                    ),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 15 * AppPrefs.fontScale,
                      fontWeight: FontWeight.bold,
                      color: isDark
                          ? Colors.tealAccent
                          : const Color(0xFF004D40),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Card(
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(20)),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      alignment: WrapAlignment.center,
                      children: builtInFonts.map((f) {
                        final selected = AppPrefs.fontFamily == f['key'];
                        return ChoiceChip(
                          label: Text(
                            f['label']!,
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              color: selected ? Colors.white : null,
                            ),
                          ),
                          selected: selected,
                          selectedColor: AppPrefs.pharmaPrimary,
                          onSelected: (_) => AppPrefs.setFontFamily(f['key']!),
                        );
                      }).toList(),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Card(
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(20)),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(AppPrefs.tr('حجم الخط:', 'Font Size:'),
                            style: const TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 14)),
                        const SizedBox(height: 12),
                        Container(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(25),
                            border: Border.all(
                                color: Colors.grey.withOpacity(0.4)),
                          ),
                          child: Row(
                            children: sizes.map((sz) {
                              final sc = sz['scale'] as double;
                              final selected =
                                  (AppPrefs.fontScale - sc).abs() < 0.04;
                              return Expanded(
                                child: GestureDetector(
                                  onTap: () => AppPrefs.setFontScale(sc),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                        vertical: 12),
                                    decoration: BoxDecoration(
                                      color: selected
                                          ? AppPrefs.pharmaPrimary
                                          : Colors.transparent,
                                      borderRadius: BorderRadius.circular(24),
                                    ),
                                    child: Text(
                                      sz['label'] as String,
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        color: selected ? Colors.white : null,
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            }).toList(),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// ----------------------------------------------------------------------------
/// واجهة «القفل والحماية» بنمط سامسونج OneUI (PIN / Password / Pattern + Face / Fingerprints)
/// ----------------------------------------------------------------------------
class _SecurityLockSubPage extends StatelessWidget {
  const _SecurityLockSubPage();

  void _showRedError(BuildContext context, String msg) {
    if (!context.mounted) return;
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

  Future<void> _configurePin(BuildContext context) async {
    final ctrl = TextEditingController();
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => Directionality(
        textDirection: AppPrefs.textDirection,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
              24, 24, 24, MediaQuery.of(ctx).viewInsets.bottom + 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(AppPrefs.tr('تعيين رمز PIN للتطبيق', 'Set App PIN'),
                  style: const TextStyle(
                      fontSize: 18, fontWeight: FontWeight.bold)),
              const SizedBox(height: 12),
              TextField(
                controller: ctrl,
                keyboardType: TextInputType.number,
                obscureText: true,
                autofocus: true,
                maxLength: 6,
                decoration: InputDecoration(
                  labelText: AppPrefs.tr(
                      'أدخل رمز PIN من 4 إلى 6 أرقام', 'Enter 4-6 digit PIN'),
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
                ),
                onPressed: () {
                  if (ctrl.text.trim().length >= 4) Navigator.pop(ctx, true);
                },
                child: Text(AppPrefs.tr('حفظ الرمز', 'Save PIN')),
              ),
            ],
          ),
        ),
      ),
    );
    if (ok == true) {
      await AppPrefs.setAppLockConfig(lockType: 'pin', pin: ctrl.text.trim());
    }
  }

  Future<void> _configurePassword(BuildContext context) async {
    final ctrl = TextEditingController();
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => Directionality(
        textDirection: AppPrefs.textDirection,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
              24, 24, 24, MediaQuery.of(ctx).viewInsets.bottom + 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                  AppPrefs.tr(
                      'تعيين كلمة مرور للتطبيق', 'Set App Password'),
                  style: const TextStyle(
                      fontSize: 18, fontWeight: FontWeight.bold)),
              const SizedBox(height: 12),
              TextField(
                controller: ctrl,
                obscureText: true,
                autofocus: true,
                decoration: InputDecoration(
                  labelText: AppPrefs.tr(
                      'اكتب كلمة المرور (4 أحرف على الأقل)',
                      'Enter password (min 4 chars)'),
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
                ),
                onPressed: () {
                  if (ctrl.text.trim().length >= 4) Navigator.pop(ctx, true);
                },
                child: Text(AppPrefs.tr('حفظ كلمة المرور', 'Save Password')),
              ),
            ],
          ),
        ),
      ),
    );
    if (ok == true) {
      await AppPrefs.setAppLockConfig(
          lockType: 'password', password: ctrl.text.trim());
    }
  }

  Future<void> _configurePattern(BuildContext context) async {
    String? errMsg;
    final patternStr = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => Directionality(
          textDirection: AppPrefs.textDirection,
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  AppPrefs.tr(
                      'ارسم نمطاً لفتح التطبيق', 'Draw an Unlock Pattern'),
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
                    if (code.split('-').length < 4) {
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
              ],
            ),
          ),
        ),
      ),
    );
    if (patternStr != null && patternStr.length >= 4) {
      await AppPrefs.setAppLockConfig(
          lockType: 'pattern', pattern: patternStr);
    }
  }

  Future<void> _toggleBiometric(
    BuildContext context, {
    required bool isFace,
    required bool enable,
  }) async {
    if (!enable) {
      await AppPrefs.setBiometricToggles(
        faceUnlock: isFace ? false : null,
        fingerprint: isFace ? null : false,
      );
      return;
    }

    final auth = LocalAuthentication();
    try {
      final canCheck = await auth.canCheckBiometrics;
      final isSupported = await auth.isDeviceSupported();
      final available = await auth.getAvailableBiometrics();

      if ((!canCheck && !isSupported) || available.isEmpty) {
        if (context.mounted) {
          _showRedError(
            context,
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
        return;
      }

      final didAuth = await auth.authenticate(
        localizedReason: isFace
            ? AppPrefs.tr('تحقق ببصمة الوجه لتفعيل الدخول السريع',
                'Verify Face recognition to enable quick unlock')
            : AppPrefs.tr('المس مستشعر البصمة لتفعيل قفل بصمة الإصبع',
                'Touch fingerprint sensor to enable fingerprint unlock'),
        options:
            const AuthenticationOptions(biometricOnly: true, stickyAuth: true),
      );
      if (didAuth) {
        await AppPrefs.setBiometricToggles(
          faceUnlock: isFace ? true : null,
          fingerprint: isFace ? null : true,
        );
      } else if (context.mounted) {
        _showRedError(
          context,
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
    } catch (_) {
      if (context.mounted) {
        _showRedError(
          context,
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
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? AppPrefs.darkCardBg : Colors.white;

    return ValueListenableBuilder<int>(
      valueListenable: AppPrefs.settingsNotifier,
      builder: (context, _, __) {
        return Directionality(
          textDirection: AppPrefs.textDirection,
          child: Scaffold(
            backgroundColor:
                isDark ? AppPrefs.darkScaffoldBg : AppPrefs.pharmaScaffoldBg,
            appBar: AppBar(
                title:
                    Text(AppPrefs.tr('القفل والحماية', 'Lock and security'))),
            body: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                // 1. أنواع القفل (PIN, Password, Pattern, None)
                Container(
                  decoration: BoxDecoration(
                    color: cardBg,
                    borderRadius: BorderRadius.circular(22),
                  ),
                  child: Column(
                    children: [
                      ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 20, vertical: 6),
                        title: Text(AppPrefs.tr('رمز PIN رقمي', 'PIN'),
                            style: const TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 15.5)),
                        subtitle: Text(
                          AppPrefs.tr(
                              'أمان متوسط إلى عالٍ', 'Medium-high security'),
                          style: TextStyle(
                            fontSize: 12.5,
                            color: AppPrefs.appLockType == 'pin'
                                ? AppPrefs.pharmaPrimary
                                : Colors.grey,
                          ),
                        ),
                        trailing: AppPrefs.appLockType == 'pin'
                            ? const Icon(Icons.check_circle_rounded,
                                color: AppPrefs.pharmaPrimary)
                            : null,
                        onTap: () => _configurePin(context),
                      ),
                      const Divider(height: 1, indent: 20, endIndent: 20),
                      ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 20, vertical: 6),
                        title: Text(AppPrefs.tr('كلمة مرور', 'Password'),
                            style: const TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 15.5)),
                        subtitle: Text(
                          AppPrefs.tr('أمان عالٍ', 'High security'),
                          style: TextStyle(
                            fontSize: 12.5,
                            color: AppPrefs.appLockType == 'password'
                                ? AppPrefs.pharmaPrimary
                                : Colors.grey,
                          ),
                        ),
                        trailing: AppPrefs.appLockType == 'password'
                            ? const Icon(Icons.check_circle_rounded,
                                color: AppPrefs.pharmaPrimary)
                            : null,
                        onTap: () => _configurePassword(context),
                      ),
                      const Divider(height: 1, indent: 20, endIndent: 20),
                      ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 20, vertical: 6),
                        title: Text(AppPrefs.tr('نقش نمط (Pattern)', 'Pattern'),
                            style: const TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 15.5)),
                        subtitle: Text(
                          AppPrefs.tr('أمان متوسط', 'Medium security'),
                          style: TextStyle(
                            fontSize: 12.5,
                            color: AppPrefs.appLockType == 'pattern'
                                ? AppPrefs.pharmaPrimary
                                : Colors.grey,
                          ),
                        ),
                        trailing: AppPrefs.appLockType == 'pattern'
                            ? const Icon(Icons.check_circle_rounded,
                                color: AppPrefs.pharmaPrimary)
                            : null,
                        onTap: () => _configurePattern(context),
                      ),
                      const Divider(height: 1, indent: 20, endIndent: 20),
                      ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 20, vertical: 6),
                        title: Text(AppPrefs.tr('بدون قفل', 'None'),
                            style: const TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 15.5)),
                        subtitle: Text(
                          AppPrefs.tr('الدخول المباشر بدون قفل', 'No security'),
                          style: TextStyle(
                            fontSize: 12.5,
                            color: AppPrefs.appLockType == 'none'
                                ? AppPrefs.pharmaPrimary
                                : Colors.grey,
                          ),
                        ),
                        trailing: AppPrefs.appLockType == 'none'
                            ? const Icon(Icons.check_circle_rounded,
                                color: AppPrefs.pharmaPrimary)
                            : null,
                        onTap: () =>
                            AppPrefs.setAppLockConfig(lockType: 'none'),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 20),
                Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  child: Text(
                    AppPrefs.tr('المصادقة الحيوية (Biometrics)', 'Biometrics'),
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.bold,
                      color: Colors.grey,
                    ),
                  ),
                ),

                // 2. المصادقة الحيوية (بصمة الوجه + بصمة الإصبع بمفاتيح تبديل مستقلة مثل سامسونج)
                Container(
                  decoration: BoxDecoration(
                    color: cardBg,
                    borderRadius: BorderRadius.circular(22),
                  ),
                  child: Column(
                    children: [
                      SwitchListTile(
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 18, vertical: 4),
                        secondary: const Icon(Icons.face_unlock_rounded,
                            color: AppPrefs.pharmaPrimary),
                        title: Text(
                          AppPrefs.tr('بصمة الوجه (Face)', 'Face'),
                          style: const TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 15),
                        ),
                        subtitle: Text(
                          AppPrefs.faceUnlockEnabled
                              ? AppPrefs.tr('مسجّل ومفعّل ✓', 'Registered')
                              : AppPrefs.tr('فتح القفل بالتعرف على الوجه',
                                  'Unlock with face recognition'),
                          style: TextStyle(
                            fontSize: 12,
                            color: AppPrefs.faceUnlockEnabled
                                ? AppPrefs.pharmaPrimary
                                : Colors.grey,
                            fontWeight: AppPrefs.faceUnlockEnabled
                                ? FontWeight.bold
                                : FontWeight.normal,
                          ),
                        ),
                        value: AppPrefs.faceUnlockEnabled,
                        activeColor: AppPrefs.pharmaPrimary,
                        onChanged: (v) =>
                            _toggleBiometric(context, isFace: true, enable: v),
                      ),
                      const Divider(height: 1, indent: 20, endIndent: 20),
                      SwitchListTile(
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 18, vertical: 4),
                        secondary: const Icon(Icons.fingerprint_rounded,
                            color: AppPrefs.pharmaPrimary),
                        title: Text(
                          AppPrefs.tr(
                              'بصمة الإصبع (Fingerprints)', 'Fingerprints'),
                          style: const TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 15),
                        ),
                        subtitle: Text(
                          AppPrefs.fingerprintEnabled
                              ? AppPrefs.tr('مسجّل ومفعّل ✓', 'Registered')
                              : AppPrefs.tr('فتح القفل ببصمة الإصبع',
                                  'Unlock with fingerprint'),
                          style: TextStyle(
                            fontSize: 12,
                            color: AppPrefs.fingerprintEnabled
                                ? AppPrefs.pharmaPrimary
                                : Colors.grey,
                            fontWeight: AppPrefs.fingerprintEnabled
                                ? FontWeight.bold
                                : FontWeight.normal,
                          ),
                        ),
                        value: AppPrefs.fingerprintEnabled,
                        activeColor: AppPrefs.pharmaPrimary,
                        onChanged: (v) =>
                            _toggleBiometric(context, isFace: false, enable: v),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _SyncAndResetSubPage extends StatefulWidget {
  final Future<void> Function() onSyncNow;
  const _SyncAndResetSubPage({required this.onSyncNow});

  @override
  State<_SyncAndResetSubPage> createState() => _SyncAndResetSubPageState();
}

class _SyncAndResetSubPageState extends State<_SyncAndResetSubPage> {
  double _usedMb = 0.0;

  @override
  void initState() {
    super.initState();
    _calcStorage();
  }

  Future<void> _calcStorage() async {
    final mb = await LocalStorageManager.instance.getUsedStorageInMB();
    if (mounted) setState(() => _usedMb = mb);
  }

  Future<void> _handleResetDefaults() async {
    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: AppPrefs.textDirection,
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                  AppPrefs.tr('إعادة ضبط الإعدادات الافتراضية',
                      'Reset Default Settings'),
                  style: const TextStyle(
                      fontSize: 18, fontWeight: FontWeight.bold)),
              const SizedBox(height: 10),
              Text(AppPrefs.tr(
                  'هل تريد إعادة جميع إعدادات المظهر والخطوط والإشعارات إلى وضعها الافتراضي؟ لن يتم حذف ملفاتك أو تسجيل خروجك.',
                  'Reset appearance, fonts and notification settings to defaults? Your files and login will remain intact.')),
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: Text(AppPrefs.tr('رفض', 'Cancel'))),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                            backgroundColor: AppPrefs.pharmaPrimary,
                            foregroundColor: Colors.white),
                        onPressed: () => Navigator.pop(ctx, true),
                        child: Text(AppPrefs.tr('موافق', 'Confirm'))),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (confirmed == true) {
      await AppPrefs.resetAllSettings();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text(AppPrefs.tr(
                  '✅ تمت إعادة ضبط الإعدادات الافتراضية بنجاح.',
                  '✅ Default settings restored.')),
              backgroundColor: Colors.green),
        );
      }
    }
  }

  Future<void> _handleFactoryReset() async {
    final step1 = await showModalBottomSheet<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: AppPrefs.textDirection,
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                  AppPrefs.tr('إعادة ضبط إعدادات المصنع', 'Factory Reset'),
                  style: const TextStyle(
                      fontSize: 18, fontWeight: FontWeight.bold)),
              const SizedBox(height: 10),
              Text(AppPrefs.tr(
                  'هل أنت متأكد من رغبتك في بدء عملية إعادة ضبط إعدادات المصنع للتطبيق؟',
                  'Are you sure you want to initiate a factory reset for the app?')),
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: Text(AppPrefs.tr('رفض', 'Cancel'))),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.redAccent,
                          foregroundColor: Colors.white),
                      onPressed: () => Navigator.pop(ctx, true),
                      child: Text(AppPrefs.tr('موافق', 'Proceed')),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (step1 != true || !mounted) return;

    final lockVerified = await AppLockSecurityGate.verify(context);
    if (!lockVerified || !mounted) return;

    final finalApprove = await showModalBottomSheet<bool>(
      context: context,
      isDismissible: false,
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
                  const Icon(Icons.warning_amber_rounded, color: Colors.red),
                  const SizedBox(width: 8),
                  Text(AppPrefs.tr('تحذير نهائي', 'Final Warning'),
                      style: const TextStyle(
                          fontSize: 18, fontWeight: FontWeight.bold)),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                AppPrefs.tr(
                  'سيتم مسح جميع البيانات الموجودة على التطبيق نهائياً بما في ذلك الملفات والمراجع المحفوظة وكذلك سجل حضورك بالكامل.\n\nهل توافق على المتابعة؟',
                  'All app data including saved files, references, and your attendance log will be permanently erased.\n\nDo you agree to continue?',
                ),
                style: const TextStyle(height: 1.5),
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: Text(AppPrefs.tr('رفض', 'Cancel'))),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.red,
                          foregroundColor: Colors.white),
                      onPressed: () => Navigator.pop(ctx, true),
                      child: Text(AppPrefs.tr('موافقة', 'Erase All')),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );

    if (finalApprove != true) return;

    await LocalStorageManager.instance.clearAllLocalMaterials();
    final prefs = await SharedPreferences.getInstance();
    await prefs.clear();
    await SystemNavigator.pop();
    exit(0);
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
            title: Text(AppPrefs.tr('المزامنة والنسخ الاحتياطي وإعادة الضبط',
                'Sync, backup and reset'))),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20)),
              child: Column(
                children: [
                  ListTile(
                    leading: const Icon(Icons.sync_rounded,
                        color: AppPrefs.pharmaPrimary),
                    title: Text(
                        AppPrefs.tr('مزامنة وتحديث البيانات الآن',
                            'Sync & Refresh Data Now'),
                        style: const TextStyle(fontWeight: FontWeight.bold)),
                    subtitle: Text(
                        '${AppPrefs.tr('المستوى النشط:', 'Active level:')} ${AppPrefs.activeLevelLabel}'),
                    trailing: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                          backgroundColor: AppPrefs.pharmaPrimary,
                          foregroundColor: Colors.white),
                      onPressed: () async {
                        await widget.onSyncNow();
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                                content: Text(AppPrefs.tr(
                                    'تمت المزامنة بنجاح ✓',
                                    'Synced successfully ✓')),
                                backgroundColor: Colors.green),
                          );
                        }
                      },
                      child: Text(AppPrefs.tr('مزامنة', 'Sync')),
                    ),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(Icons.folder_zip_rounded,
                        color: Colors.teal),
                    title: Text(AppPrefs.tr(
                        'مساحة الملفات المحفوظة أوفلاين',
                        'Offline Storage Used')),
                    subtitle: Text(
                        '${_usedMb.toStringAsFixed(2)} MB ${AppPrefs.tr('مستخدمة على الهاتف', 'used on device')}'),
                    trailing: TextButton(
                      onPressed: () async {
                        await LocalStorageManager.instance
                            .clearAllLocalMaterials();
                        await _calcStorage();
                      },
                      child: Text(AppPrefs.tr('تنظيف الكاش', 'Clear Cache'),
                          style: const TextStyle(color: Colors.redAccent)),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Card(
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20)),
              child: Column(
                children: [
                  ListTile(
                    leading: const Icon(Icons.upload_file_rounded,
                        color: AppPrefs.pharmaPrimary),
                    title: Text(
                        AppPrefs.tr('تصدير ومشاركة نسخة احتياطية (.json)',
                            'Export & Share Backup (.json)'),
                        style: const TextStyle(fontWeight: FontWeight.bold)),
                    onTap: () async {
                      final dir = await getTemporaryDirectory();
                      final f = File('${dir.path}/Sonaa_AlDawa_Backup.json');
                      await f.writeAsString(AppPrefs.exportBackupJson());
                      await Share.shareXFiles([XFile(f.path)],
                          text: AppPrefs.tr(
                              'نسخة احتياطية لإعدادات صناع الدواء',
                              'Sonaa Al-Dawa Settings Backup'));
                    },
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(Icons.download_for_offline_rounded,
                        color: Colors.blue),
                    title: Text(
                        AppPrefs.tr('استيراد نسخة احتياطية (.json)',
                            'Import Backup (.json)'),
                        style: const TextStyle(fontWeight: FontWeight.bold)),
                    onTap: () async {
                      final res = await FilePicker.platform.pickFiles(
                          type: FileType.custom, allowedExtensions: ['json']);
                      if (res != null && res.files.single.path != null) {
                        final raw =
                            await File(res.files.single.path!).readAsString();
                        final ok = await AppPrefs.importBackupJson(raw);
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(ok
                                  ? AppPrefs.tr('✅ تم استيراد الإعدادات بنجاح',
                                      '✅ Settings imported successfully')
                                  : AppPrefs.tr(
                                      '❌ ملف النسخة الاحتياطية غير صالح',
                                      '❌ Invalid backup file')),
                              backgroundColor: ok ? Colors.green : Colors.red,
                            ),
                          );
                        }
                      }
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Card(
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20)),
              child: Column(
                children: [
                  ListTile(
                    leading: const Icon(Icons.settings_backup_restore_rounded,
                        color: Colors.orange),
                    title: Text(
                        AppPrefs.tr('إعادة ضبط الإعدادات الافتراضية',
                            'Reset Default Settings'),
                        style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            color: Colors.orange)),
                    subtitle: Text(AppPrefs.tr(
                        'إرجاع الألوان والخطوط والتنبيهات للوضع الأصلي',
                        'Restore colors, fonts and alerts to defaults')),
                    onTap: _handleResetDefaults,
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(Icons.delete_forever_rounded,
                        color: Colors.red),
                    title: Text(
                        AppPrefs.tr(
                            'إعادة ضبط إعدادات المصنع', 'Factory Reset'),
                        style: const TextStyle(
                            fontWeight: FontWeight.bold, color: Colors.red)),
                    subtitle: Text(AppPrefs.tr(
                        'مسح شامل لكافة بيانات التطبيق والملفات المحلية',
                        'Full wipe of all app data and local files')),
                    onTap: _handleFactoryReset,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GeneralManagementSubPage extends StatefulWidget {
  const _GeneralManagementSubPage();

  @override
  State<_GeneralManagementSubPage> createState() =>
      _GeneralManagementSubPageState();
}

class _GeneralManagementSubPageState extends State<_GeneralManagementSubPage> {
  String _practicalGroup = 'A';

  @override
  void initState() {
    super.initState();
    _loadGroup();
  }

  Future<void> _loadGroup() async {
    final prefs = await SharedPreferences.getInstance();
    if (mounted) {
      setState(
          () => _practicalGroup = prefs.getString('practical_group') ?? 'A');
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return ValueListenableBuilder<int>(
      valueListenable: AppPrefs.settingsNotifier,
      builder: (context, _, __) {
        return Directionality(
          textDirection: AppPrefs.textDirection,
          child: Scaffold(
            backgroundColor:
                isDark ? AppPrefs.darkScaffoldBg : AppPrefs.pharmaScaffoldBg,
            appBar: AppBar(
                title: Text(AppPrefs.tr('الإدارة العامة واللغة',
                    'General management and language'))),
            body: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Card(
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(20)),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(AppPrefs.tr('لغة التطبيق', 'App Language'),
                            style: const TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 15)),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: ChoiceChip(
                                label: const Center(child: Text('العربية')),
                                selected: !AppPrefs.isEnglish,
                                selectedColor: AppPrefs.pharmaPrimary,
                                labelStyle: TextStyle(
                                    color: !AppPrefs.isEnglish
                                        ? Colors.white
                                        : null,
                                    fontWeight: FontWeight.bold),
                                onSelected: (_) => AppPrefs.setLang('ar'),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: ChoiceChip(
                                label: const Center(child: Text('English')),
                                selected: AppPrefs.isEnglish,
                                selectedColor: AppPrefs.pharmaPrimary,
                                labelStyle: TextStyle(
                                    color: AppPrefs.isEnglish
                                        ? Colors.white
                                        : null,
                                    fontWeight: FontWeight.bold),
                                onSelected: (_) => AppPrefs.setLang('en'),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Card(
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(20)),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                            AppPrefs.tr('مجموعة العملي الخاصة بك',
                                'Your Practical Group'),
                            style: const TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 15)),
                        const SizedBox(height: 12),
                        Row(
                          children: ['A', 'B', 'C', 'D'].map((g) {
                            final sel = _practicalGroup == g;
                            return Expanded(
                              child: Padding(
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 4),
                                child: ChoiceChip(
                                  label: Center(
                                      child: Text(
                                          AppPrefs.tr(
                                              'مجموعة $g', 'Group $g'),
                                          style: TextStyle(
                                              fontSize: 12,
                                              color: sel ? Colors.white : null,
                                              fontWeight: FontWeight.bold))),
                                  selected: sel,
                                  selectedColor: AppPrefs.pharmaPrimary,
                                  onSelected: (_) async {
                                    final prefs =
                                        await SharedPreferences.getInstance();
                                    await prefs.setString('practical_group', g);
                                    setState(() => _practicalGroup = g);
                                  },
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Card(
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(20)),
                  child: SwitchListTile(
                    title: Text(
                        AppPrefs.tr('عرض المواد الدراسية كشبكة (Grid)',
                            'Display Subjects as Grid'),
                        style: const TextStyle(fontWeight: FontWeight.bold)),
                    subtitle: Text(AppPrefs.tr(
                        'تبديل عرض المواد في الرئيسية بين القائمة والشبكة',
                        'Switch subjects layout between list and grid')),
                    value: AppPrefs.subjectsGrid,
                    activeColor: AppPrefs.pharmaPrimary,
                    onChanged: (v) => AppPrefs.setSubjectsGrid(v),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// ----------------------------------------------------------------------------
/// شاشة «تحديث التطبيق»:
/// تنزّل ملف الـ APK داخل التطبيق وتفتح مثبّت حزم أندرويد مباشرة عبر OpenFilex.open
/// لتحديث التطبيق فوراً فوق النسخة المثبتة دون مشاركة خارجية أو تعارض
/// ----------------------------------------------------------------------------
class _AppUpdateSubPage extends StatefulWidget {
  const _AppUpdateSubPage();

  @override
  State<_AppUpdateSubPage> createState() => _AppUpdateSubPageState();
}

class _AppUpdateSubPageState extends State<_AppUpdateSubPage> {
  static const String currentAppVersion = '1.6.0';
  String _latestVersion = currentAppVersion;
  String _apkDownloadUrl = '';
  String _releaseNotes = '';
  bool _checking = false;
  bool _downloading = false;
  double _downloadProgress = 0.0;

  @override
  void initState() {
    super.initState();
    _releaseNotes = AppPrefs.tr(
      'الإصدار المستقر لدفعة 39 صيدلة (صناع الدواء).',
      'Stable release for Batch 39 Pharmacy (Sonaa Al-Dawa).',
    );
    _checkForUpdates();
  }

  bool _isRemoteNewer(String current, String remote) {
    final c = current.split('.').map((e) => int.tryParse(e) ?? 0).toList();
    final r = remote.split('.').map((e) => int.tryParse(e) ?? 0).toList();
    for (int i = 0; i < 3; i++) {
      final cv = i < c.length ? c[i] : 0;
      final rv = i < r.length ? r[i] : 0;
      if (rv > cv) return true;
      if (rv < cv) return false;
    }
    return false;
  }

  Future<void> _checkForUpdates() async {
    setState(() => _checking = true);
    try {
      final rows = await Supabase.instance.client
          .from('app_settings')
          .select('key, value')
          .inFilter(
              'key', ['latest_version', 'apk_download_url', 'release_notes']);
      for (final r in rows) {
        final k = r['key']?.toString() ?? '';
        final v = r['value']?.toString() ?? '';
        if (k == 'latest_version' && v.isNotEmpty) _latestVersion = v;
        if (k == 'apk_download_url' && v.isNotEmpty) _apkDownloadUrl = v;
        if (k == 'release_notes' && v.isNotEmpty) _releaseNotes = v;
      }
    } catch (_) {}
    if (mounted) setState(() => _checking = false);
  }

  Future<void> _downloadAndInstallInApp() async {
    if (_apkDownloadUrl.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            AppPrefs.tr(
              'أنت تستخدم أحدث إصدار متاح حالياً ($currentAppVersion) ✓',
              'You are using the latest version ($currentAppVersion) ✓',
            ),
          ),
          backgroundColor: Colors.green,
        ),
      );
      return;
    }

    setState(() {
      _downloading = true;
      _downloadProgress = 0.02;
    });

    final client = HttpClient();
    try {
      final req = await client.getUrl(Uri.parse(_apkDownloadUrl));
      final resp = await req.close();
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        throw Exception('HTTP ${resp.statusCode}');
      }

      final dir = await getTemporaryDirectory();
      final apkFile = File('${dir.path}/Sonaa-AlDawa-v$_latestVersion.apk');
      final sink = apkFile.openWrite();
      final total = resp.contentLength;
      int received = 0;

      await for (final chunk in resp) {
        sink.add(chunk);
        received += chunk.length;
        if (mounted && total > 0) {
          setState(
              () => _downloadProgress = (received / total).clamp(0.02, 0.99));
        }
      }
      await sink.flush();
      await sink.close();

      if (mounted) {
        setState(() {
          _downloadProgress = 1.0;
          _downloading = false;
        });
      }

      // تشغيل مثبّت حزم أندرويد مباشرة فوق التطبيق الحالي
      final openRes = await OpenFilex.open(
        apkFile.path,
        type: 'application/vnd.android.package-archive',
      );
      if (openRes.type != ResultType.done && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppPrefs.tr(
                'يرجى منح إذن «تثبيت التطبيقات غير المعروفة» لصناع الدواء ثم المحاولة مجدداً.',
                'Please allow "Install unknown apps" permission and try again.',
              ),
            ),
            backgroundColor: Colors.orange,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _downloading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text(
                  '${AppPrefs.tr('تعذر تحميل التحديث داخل التطبيق:', 'Failed to download update:')} $e'),
              backgroundColor: Colors.red),
        );
      }
    } finally {
      client.close();
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final hasNewer = _isRemoteNewer(currentAppVersion, _latestVersion) &&
        _apkDownloadUrl.isNotEmpty;

    return Directionality(
      textDirection: AppPrefs.textDirection,
      child: Scaffold(
        backgroundColor:
            isDark ? AppPrefs.darkScaffoldBg : AppPrefs.pharmaScaffoldBg,
        appBar: AppBar(
          title: Text(AppPrefs.tr('تحديث التطبيق', 'Software update')),
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(22)),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          AppPrefs.tr(
                              'التحقق من وجود تحديثات', 'Check for Updates'),
                          style: const TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 16),
                        ),
                        if (_checking)
                          const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2))
                        else
                          Chip(
                            label: Text(
                              hasNewer
                                  ? AppPrefs.tr('يتوفر v$_latestVersion',
                                      'v$_latestVersion Available')
                                  : AppPrefs.tr('محدّث ✓', 'Up to date ✓'),
                              style: const TextStyle(
                                  fontSize: 11.5, fontWeight: FontWeight.bold),
                            ),
                            backgroundColor:
                                (hasNewer ? Colors.orange : Colors.green)
                                    .withOpacity(0.15),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '${AppPrefs.tr('الإصدار الحالي المثبّت:', 'Installed version:')} v$currentAppVersion',
                      style: const TextStyle(
                          fontWeight: FontWeight.w600, fontSize: 13),
                    ),
                    const SizedBox(height: 8),
                    Text(_releaseNotes,
                        style:
                            const TextStyle(fontSize: 13, color: Colors.grey)),
                    if (_downloading) ...[
                      const SizedBox(height: 14),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: LinearProgressIndicator(
                          value: _downloadProgress,
                          minHeight: 8,
                          color: AppPrefs.pharmaPrimary,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '${AppPrefs.tr('جاري تحميل التحديث داخل التطبيق:', 'Downloading update:')} ${(_downloadProgress * 100).round()}%',
                        style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            color: AppPrefs.pharmaPrimary,
                            fontSize: 12.5),
                      ),
                    ],
                    const SizedBox(height: 18),
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppPrefs.pharmaPrimary,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14)),
                        ),
                        icon: const Icon(Icons.system_update_rounded),
                        label: Text(
                          hasNewer
                              ? AppPrefs.tr(
                                  'تنزيل وتثبيت التحديث v$_latestVersion الآن',
                                  'Download & Install v$_latestVersion Now')
                              : AppPrefs.tr('التحقق من وجود تحديثات',
                                  'Check for Updates'),
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        onPressed: _downloading
                            ? null
                            : () {
                                if (hasNewer) {
                                  _downloadAndInstallInApp();
                                } else {
                                  _checkForUpdates();
                                }
                              },
                      ),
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

class _AboutAppSubPage extends StatelessWidget {
  const _AboutAppSubPage();

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Directionality(
      textDirection: AppPrefs.textDirection,
      child: Scaffold(
        backgroundColor:
            isDark ? AppPrefs.darkScaffoldBg : AppPrefs.pharmaScaffoldBg,
        appBar:
            AppBar(title: Text(AppPrefs.tr('حول التطبيق', 'About app'))),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(22)),
              child: Padding(
                padding: const EdgeInsets.all(22),
                child: Column(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: AppPrefs.pharmaPrimary.withOpacity(0.12),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.medication_liquid_rounded,
                          size: 52, color: AppPrefs.pharmaPrimary),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      AppPrefs.tr('صناع الدواء', 'Sonaa Al-Dawa'),
                      style: const TextStyle(
                          fontSize: 22, fontWeight: FontWeight.bold),
                    ),
                    Text(
                      AppPrefs.tr('دفعة 39 صيدلة — جامعة صنعاء',
                          'Batch 39 Pharmacy — Sanaa University'),
                      style: const TextStyle(
                          color: AppPrefs.pharmaPrimary,
                          fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '${AppPrefs.tr('الإصدار الحالي:', 'Version:')} v1.6.0',
                      style: const TextStyle(color: Colors.grey, fontSize: 13),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
            Card(
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(22)),
              child: ListTile(
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                title: Text(
                  AppPrefs.tr(
                      'دليل الاستخدام والتعليمات', 'User Guide & Instructions'),
                  style: const TextStyle(
                      fontWeight: FontWeight.bold, fontSize: 15.5),
                ),
                subtitle: Text(
                  AppPrefs.tr(
                    'شرح شامل لكافة واجهات وأدوات تطبيق صناع الدواء',
                    'Complete guide to all screens and tools of Sonaa Al-Dawa',
                  ),
                ),
                trailing: Icon(AppPrefs.isEnglish
                    ? Icons.chevron_right_rounded
                    : Icons.chevron_left_rounded),
                onTap: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                        builder: (_) => const _AppUserGuidePdfScreen()),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AppUserGuidePdfScreen extends StatefulWidget {
  const _AppUserGuidePdfScreen();

  @override
  State<_AppUserGuidePdfScreen> createState() => _AppUserGuidePdfScreenState();
}

class _AppUserGuidePdfScreenState extends State<_AppUserGuidePdfScreen> {
  File? _pdfFile;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadCloudOrLocalGuide();
  }

  Future<void> _loadCloudOrLocalGuide() async {
    final dir = await getApplicationDocumentsDirectory();
    final prefs = await SharedPreferences.getInstance();
    String remoteUrl = prefs.getString('cache_user_guide_pdf_url') ?? '';

    try {
      final row = await Supabase.instance.client
          .from('app_settings')
          .select('value')
          .eq('key', 'user_guide_pdf_url')
          .maybeSingle();
      final fetched = (row?['value'] ?? '').toString().trim();
      if (fetched.isNotEmpty) {
        remoteUrl = fetched;
        await prefs.setString('cache_user_guide_pdf_url', fetched);
      }
    } catch (_) {}

    if (remoteUrl.isNotEmpty) {
      final safeHash = remoteUrl.hashCode.abs();
      final cachedCloudFile =
          File('${dir.path}/Sonaa_AlDawa_Admin_Guide_$safeHash.pdf');
      if (cachedCloudFile.existsSync() && cachedCloudFile.lengthSync() > 100) {
        if (mounted) {
          setState(() {
            _pdfFile = cachedCloudFile;
            _loading = false;
          });
        }
        return;
      }

      final client = HttpClient();
      try {
        final req = await client.getUrl(Uri.parse(remoteUrl));
        final resp = await req.close();
        if (resp.statusCode >= 200 && resp.statusCode < 300) {
          final sink = cachedCloudFile.openWrite();
          await for (final chunk in resp) {
            sink.add(chunk);
          }
          await sink.flush();
          await sink.close();

          if (cachedCloudFile.existsSync() &&
              cachedCloudFile.lengthSync() > 100) {
            if (mounted) {
              setState(() {
                _pdfFile = cachedCloudFile;
                _loading = false;
              });
            }
            return;
          }
        }
      } catch (_) {
      } finally {
        client.close();
      }
    }

    final fallbackFile = File('${dir.path}/Sonaa_AlDawa_User_Guide_v1.6.pdf');
    if (!fallbackFile.existsSync()) {
      final bytes = _buildMinimalValidPdf();
      await fallbackFile.writeAsBytes(bytes);
    }
    if (mounted) {
      setState(() {
        _pdfFile = fallbackFile;
        _loading = false;
      });
    }
  }

  List<int> _buildMinimalValidPdf() {
    const contentStream = "BT\n"
        "/F1 18 Tf\n"
        "50 770 Td\n"
        "(Sonaa Al-Dawa v1.6.0 - Batch 39 Pharmacy User Guide) Tj\n"
        "/F1 12 Tf\n"
        "0 -30 Td\n"
        "(1. Main Screen & Materials: Browse all subjects, lectures, PDFs, DOCX, PPTX offline.) Tj\n"
        "0 -22 Td\n"
        "(2. Unified Offline Attendance: Use Bluetooth Radar, Dynamic 10s PIN, or QR Badge.) Tj\n"
        "0 -22 Td\n"
        "(3. Floating Edge Icons: Access Pharmacist Bag, Exam Night Bag, GPA, Directory & Support.) Tj\n"
        "0 -22 Td\n"
        "(4. Settings & Software Update: Customize Wallpapers, Fonts, App Lock & Direct Updates.) Tj\n"
        "0 -22 Td\n"
        "(5. Admin Portal: Section-isolated management for Male 3939, Female 3999 & VIP.) Tj\n"
        "ET\n";

    final objects = <String>[
      '1 0 obj << /Type /Catalog /Pages 2 0 R >> endobj\n',
      '2 0 obj << /Type /Pages /Kids [3 0 R] /Count 1 >> endobj\n',
      '3 0 obj << /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Contents 4 0 R /Resources << /Font << /F1 5 0 R >> >> >> endobj\n',
      '4 0 obj << /Length ${contentStream.length} >> stream\n$contentStream\nendstream endobj\n',
      '5 0 obj << /Type /Font /Subtype /Type1 /BaseFont /Helvetica >> endobj\n',
    ];

    final buf = StringBuffer('%PDF-1.4\n');
    final offsets = <int>[0];
    for (final obj in objects) {
      offsets.add(buf.length);
      buf.write(obj);
    }
    final xrefPos = buf.length;
    buf.write('xref\n0 ${objects.length + 1}\n');
    buf.write('0000000000 65535 f \n');
    for (int i = 1; i < offsets.length; i++) {
      buf.write('${offsets[i].toString().padLeft(10, '0')} 00000 n \n');
    }
    buf.write(
        'trailer << /Size ${objects.length + 1} /Root 1 0 R >>\nstartxref\n$xrefPos\n%%EOF');
    return utf8.encode(buf.toString());
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: AppPrefs.textDirection,
      child: Scaffold(
        appBar: AppBar(
          title: Text(AppPrefs.tr(
              'دليل الاستخدام والتعليمات', 'User Guide & Instructions')),
          actions: [
            IconButton(
              icon: const Icon(Icons.refresh_rounded),
              onPressed: () {
                setState(() => _loading = true);
                _loadCloudOrLocalGuide();
              },
            ),
          ],
        ),
        body: _loading || _pdfFile == null
            ? const Center(child: CircularProgressIndicator())
            : SfPdfViewer.file(_pdfFile!),
      ),
    );
  }
}
