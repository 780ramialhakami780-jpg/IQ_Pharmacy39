import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:local_auth/local_auth.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:syncfusion_flutter_pdfviewer/pdfviewer.dart';
import '../app_prefs.dart';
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
  String _lastSync = 'الآن';

  @override
  void initState() {
    super.initState();
    _loadAccountInfo();
  }

  Future<void> _loadAccountInfo() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _studentName = prefs.getString('student_name') ?? 'طالب صناع الدواء';
      _studentId = prefs.getString('student_id') ?? '---';
      _studentGender = prefs.getString('student_gender') ?? 'male';
      _uniEmail = prefs.getString('university_email') ?? '';
      _practicalGroup = prefs.getString('practical_group') ?? 'A';
      _lastSync = prefs.getString('last_sync_label') ?? 'متزامن';
    });
  }

  Widget _samsungGroupCard(BuildContext context, List<Widget> children) {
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
      trailing: const Icon(Icons.chevron_right_rounded, color: Colors.grey),
      onTap: onTap,
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return ValueListenableBuilder<int>(
      valueListenable: AppPrefs.settingsNotifier,
      builder: (context, _, __) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: AppWallpaperScaffold(
            child: Scaffold(
              backgroundColor: AppPrefs.hasActiveWallpaper
                  ? Colors.transparent
                  : (isDark ? AppPrefs.darkScaffoldBg : AppPrefs.pharmaScaffoldBg),
              appBar: AppBar(
                backgroundColor: Colors.transparent,
                elevation: 0,
                title: Text(
                  AppPrefs.tr('إعدادات التطبيق', 'App Settings'),
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 20),
                ),
              ),
              body: ListView(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 28),
                children: [
                  _samsungGroupCard(context, [
                    ListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                      leading: CircleAvatar(
                        radius: 26,
                        backgroundColor: AppPrefs.pharmaPrimary.withOpacity(0.15),
                        child: Icon(
                          _studentGender == 'female' ? Icons.face_3_rounded : Icons.face_rounded,
                          color: AppPrefs.pharmaPrimary,
                          size: 30,
                        ),
                      ),
                      title: Text(
                        _studentName,
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15.5),
                      ),
                      subtitle: Text(
                        'رقم القيد: $_studentId • ${_studentGender == 'female' ? 'شطر الطالبات' : 'شطر الطلاب'}',
                        style: const TextStyle(fontSize: 12, color: Colors.grey),
                      ),
                      trailing: const Icon(Icons.chevron_right_rounded, color: Colors.grey),
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => _AccountInfoSubPage(
                              name: _studentName,
                              studentId: _studentId,
                              gender: _studentGender,
                              uniEmail: _uniEmail,
                              practicalGroup: _practicalGroup,
                            ),
                          ),
                        );
                      },
                    ),
                  ]),

                  _samsungGroupCard(context, [
                    _samsungNavTile(
                      icon: Icons.volume_up_rounded,
                      iconBg: const Color(0xFF7E57C2),
                      title: AppPrefs.tr('الأصوات والاهتزاز', 'Sounds and vibration'),
                      subtitle: AppPrefs.notificationSoundName,
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => const _SoundsSubPage()),
                      ),
                    ),
                    _samsungNavTile(
                      icon: Icons.notifications_active_rounded,
                      iconBg: const Color(0xFFEF5350),
                      title: AppPrefs.tr('الإشعارات', 'Notifications'),
                      subtitle: AppPrefs.tr('إشعارات الدفعة، التكاليف، والأذكار', 'Batch, assignments & reminders'),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => const _NotificationsSubPage()),
                      ),
                    ),
                  ]),

                  _samsungGroupCard(context, [
                    _samsungNavTile(
                      icon: Icons.palette_rounded,
                      iconBg: const Color(0xFF26A69A),
                      title: AppPrefs.tr('المظهر والخطوط', 'Appearance and fonts'),
                      subtitle: AppPrefs.tr('الوضع الفاتح والداكن، الخلفيات، ونوع الخط', 'Theme, wallpapers, font & size'),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => const _AppearanceAndFontsSubPage()),
                      ),
                    ),
                    _samsungNavTile(
                      icon: Icons.lock_rounded,
                      iconBg: const Color(0xFF42A5F5),
                      title: AppPrefs.tr('القفل والحماية', 'Lock and security'),
                      subtitle: _lockTypeSubtitle(),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => const _SecurityLockSubPage()),
                      ),
                    ),
                  ]),

                  _samsungGroupCard(context, [
                    _samsungNavTile(
                      icon: Icons.sync_rounded,
                      iconBg: const Color(0xFF00897B),
                      title: AppPrefs.tr('المزامنة والنسخ الاحتياطي وإعادة الضبط', 'Sync, backup and reset'),
                      subtitle: '${AppPrefs.tr('آخر مزامنة:', 'Last sync:')} $_lastSync',
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => _SyncAndResetSubPage(
                            onSyncNow: () async {
                              widget.onSyncNow();
                              final now = DateTime.now();
                              final lbl = '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
                              final prefs = await SharedPreferences.getInstance();
                              await prefs.setString('last_sync_label', lbl);
                              if (mounted) setState(() => _lastSync = lbl);
                            },
                          ),
                        ),
                      ),
                    ),
                    _samsungNavTile(
                      icon: Icons.tune_rounded,
                      iconBg: const Color(0xFF5C6BC0),
                      title: AppPrefs.tr('الإدارة العامة واللغة', 'General management and language'),
                      subtitle: AppPrefs.tr('اللغة، مجموعة العملي، وعرض المواد', 'Language, practical group & layout'),
                      onTap: () async {
                        await Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => const _GeneralManagementSubPage()),
                        );
                        _loadAccountInfo();
                      },
                    ),
                  ]),

                  _samsungGroupCard(context, [
                    _samsungNavTile(
                      icon: Icons.info_rounded,
                      iconBg: const Color(0xFF00796B),
                      title: AppPrefs.tr('حول التطبيق', 'About app'),
                      subtitle: AppPrefs.tr('التحديث الداخلي، دليل الاستخدام PDF، والإصدار', 'In-app update, PDF guide & version'),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => const _AboutAppSubPage()),
                      ),
                    ),
                  ]),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  String _lockTypeSubtitle() {
    switch (AppPrefs.appLockType) {
      case 'biometric':
        return AppPrefs.tr('مفعل: البصمة / التعرف الحيوي', 'Enabled: Biometric');
      case 'pin':
        return AppPrefs.tr('مفعل: رمز PIN رقمي', 'Enabled: Numeric PIN');
      case 'pattern':
        return AppPrefs.tr('مفعل: نقش نمط (Pattern)', 'Enabled: Pattern');
      case 'password':
        return AppPrefs.tr('مفعل: كلمة مرور', 'Enabled: Password');
      default:
        return AppPrefs.tr('غير مفعل (بدون قفل)', 'Disabled');
    }
  }
}

class _AccountInfoSubPage extends StatelessWidget {
  final String name;
  final String studentId;
  final String gender;
  final String uniEmail;
  final String practicalGroup;

  const _AccountInfoSubPage({
    required this.name,
    required this.studentId,
    required this.gender,
    required this.uniEmail,
    required this.practicalGroup,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: isDark ? AppPrefs.darkScaffoldBg : AppPrefs.pharmaScaffoldBg,
        appBar: AppBar(title: const Text('معلومات الحساب الجامعي')),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  children: [
                    CircleAvatar(
                      radius: 38,
                      backgroundColor: AppPrefs.pharmaPrimary.withOpacity(0.15),
                      child: Icon(
                        gender == 'female' ? Icons.face_3_rounded : Icons.face_rounded,
                        size: 42,
                        color: AppPrefs.pharmaPrimary,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(name, textAlign: TextAlign.center, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 4),
                    const Text('دفعة 39 صيدلة (صناع الدواء) — جامعة صنعاء', style: TextStyle(color: AppPrefs.pharmaPrimary, fontWeight: FontWeight.w600)),
                    const Divider(height: 28),
                    _infoRow('رقم القيد الجامعي', studentId),
                    _infoRow('الشطر', gender == 'female' ? 'شطر الطالبات' : 'شطر الطلاب'),
                    _infoRow('مجموعة العملي', 'مجموعة $practicalGroup'),
                    _infoRow('البريد الجامعي', uniEmail.isEmpty ? '$studentId@su.edu.ye' : uniEmail),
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
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: const TextStyle(color: Colors.grey, fontSize: 13.5)),
          Text(val, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
        ],
      ),
    );
  }
}

class _SoundsSubPage extends StatefulWidget {
  const _SoundsSubPage();

  @override
  State<_SoundsSubPage> createState() => _SoundsSubPageState();
}

class _SoundsSubPageState extends State<_SoundsSubPage> {
  final List<Map<String, String>> _builtInTones = const [
    {'key': 'default', 'name': 'نغمة النظام الافتراضية', 'desc': 'نغمة إشعارات الهاتف الأساسية'},
    {'key': 'calm_chime', 'name': 'رنين صيدلاني هادئ (Calm Chime)', 'desc': 'نغمة ناعمة للتكاليف والجدول'},
    {'key': 'urgent_pulse', 'name': 'تنبيه عاجل (Urgent Pulse)', 'desc': 'نغمة واضحة لإعلانات الدفعة العاجلة'},
    {'key': 'radar_ping', 'name': 'نبضة التحضير (Radar Ping)', 'desc': 'صوت خفيف لتأكيد تسجيل الحضور'},
    {'key': 'silent', 'name': 'صامت (اهتزاز فقط)', 'desc': 'كتم الصوت والاكتفاء بالاهتزاز'},
  ];

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return ValueListenableBuilder<int>(
      valueListenable: AppPrefs.settingsNotifier,
      builder: (context, _, __) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            backgroundColor: isDark ? AppPrefs.darkScaffoldBg : AppPrefs.pharmaScaffoldBg,
            appBar: AppBar(title: const Text('الأصوات والاهتزاز')),
            body: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Card(
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                  child: SwitchListTile(
                    title: const Text('الاهتزاز مع الإشعارات والتحضير', style: TextStyle(fontWeight: FontWeight.bold)),
                    subtitle: const Text('اهتزاز خفيف عند تأكيد حضورك بالرادار أو وصول تنبيه'),
                    value: AppPrefs.vibrationEnabled,
                    activeColor: AppPrefs.pharmaPrimary,
                    onChanged: (v) => AppPrefs.setTogglePref('vibration_enabled', v),
                  ),
                ),
                const SizedBox(height: 12),
                Card(
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                  child: Column(
                    children: [
                      ..._builtInTones.map((tone) {
                        final selected = AppPrefs.notificationSound == tone['key'];
                        return RadioListTile<String>(
                          value: tone['key']!,
                          groupValue: AppPrefs.notificationSound,
                          activeColor: AppPrefs.pharmaPrimary,
                          title: Text(tone['name']!, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                          subtitle: Text(tone['desc']!, style: const TextStyle(fontSize: 12)),
                          secondary: IconButton(
                            icon: Icon(Icons.play_circle_outline_rounded, color: selected ? AppPrefs.pharmaPrimary : Colors.grey),
                            onPressed: () => NotificationService.instance.playSelectedTonePreview(tone['key']!),
                          ),
                          onChanged: (v) async {
                            if (v != null) {
                              await AppPrefs.setNotificationSound(v, tone['name']!);
                              await NotificationService.instance.playSelectedTonePreview(v);
                            }
                          },
                        );
                      }),
                      if (AppPrefs.customCloudRingtones.isNotEmpty) ...[
                        const Divider(),
                        ...AppPrefs.customCloudRingtones.map((rt) {
                          final key = 'cloud_${rt['id'] ?? rt['name']}';
                          final name = (rt['name'] ?? 'نغمة الدفعة').toString();
                          return RadioListTile<String>(
                            value: key,
                            groupValue: AppPrefs.notificationSound,
                            activeColor: AppPrefs.pharmaPrimary,
                            title: Text('$name (معتمدة من الإدارة)', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                            secondary: IconButton(
                              icon: const Icon(Icons.play_circle_outline_rounded, color: AppPrefs.pharmaPrimary),
                              onPressed: () => NotificationService.instance.playSelectedTonePreview(key),
                            ),
                            onChanged: (v) async {
                              if (v != null) {
                                await AppPrefs.setNotificationSound(v, name);
                                await NotificationService.instance.playSelectedTonePreview(v);
                              }
                            },
                          );
                        }),
                      ],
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

class _NotificationsSubPage extends StatelessWidget {
  const _NotificationsSubPage();

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return ValueListenableBuilder<int>(
      valueListenable: AppPrefs.settingsNotifier,
      builder: (context, _, __) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            backgroundColor: isDark ? AppPrefs.darkScaffoldBg : AppPrefs.pharmaScaffoldBg,
            appBar: AppBar(title: const Text('الإشعارات')),
            body: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Card(
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                  child: Column(
                    children: [
                      SwitchListTile(
                        title: const Text('تفعيل جميع إشعارات التطبيق', style: TextStyle(fontWeight: FontWeight.bold)),
                        value: AppPrefs.notifyAll,
                        activeColor: AppPrefs.pharmaPrimary,
                        onChanged: (v) => AppPrefs.setTogglePref('notify_all', v),
                      ),
                      const Divider(height: 1),
                      SwitchListTile(
                        title: const Text('إشعارات الدفعة والتكاليف والجدول والتحضير'),
                        value: AppPrefs.notifyAcademic,
                        activeColor: AppPrefs.pharmaPrimary,
                        onChanged: AppPrefs.notifyAll ? (v) => AppPrefs.setTogglePref('notify_academic', v) : null,
                      ),
                      const Divider(height: 1),
                      SwitchListTile(
                        title: const Text('إشعارات الرسائل الخاصة وردود الدعم'),
                        value: AppPrefs.notifyPrivate,
                        activeColor: AppPrefs.pharmaPrimary,
                        onChanged: AppPrefs.notifyAll ? (v) => AppPrefs.setTogglePref('notify_private', v) : null,
                      ),
                      const Divider(height: 1),
                      SwitchListTile(
                        title: const Text('كتم إشعارات دردشة الدفعة العامة'),
                        value: AppPrefs.muteBatchChat,
                        activeColor: AppPrefs.pharmaPrimary,
                        onChanged: AppPrefs.notifyAll ? (v) => AppPrefs.setTogglePref('mute_batch_chat', v) : null,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                Card(
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('تكرار تذكير الأذكار والأدعية الدراسية', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14.5)),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          children: [
                            _intervalChip(context, 0, 'إيقاف'),
                            _intervalChip(context, 15, 'كل 15 دقيقة'),
                            _intervalChip(context, 30, 'كل 30 دقيقة'),
                            _intervalChip(context, 60, 'كل ساعة'),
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
      label: Text(label, style: TextStyle(color: selected ? Colors.white : null, fontWeight: FontWeight.bold)),
      selected: selected,
      selectedColor: AppPrefs.pharmaPrimary,
      onSelected: (_) async {
        await AppPrefs.setDhikrInterval(mins);
        if (mins > 0) {
          NotificationService.instance.startPeriodicDhikrReminder(context: context);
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
          textDirection: TextDirection.rtl,
          child: Scaffold(
            backgroundColor: isDark ? AppPrefs.darkScaffoldBg : AppPrefs.pharmaScaffoldBg,
            appBar: AppBar(title: const Text('المظهر والخطوط')),
            body: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Card(
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Row(
                      children: [
                        Expanded(
                          child: _themeModeCard(
                            title: 'فاتح (صيدلاني)',
                            selected: !AppPrefs.isDark,
                            previewBg: const Color(0xFFF4F8F7),
                            previewCard: Colors.white,
                            onTap: () => AppPrefs.setThemePreset('light'),
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: _themeModeCard(
                            title: 'داكن (ليلي)',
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
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
                  child: Column(
                    children: [
                      ListTile(
                        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                        leading: const CircleAvatar(
                          backgroundColor: Color(0xFFE0F2F1),
                          child: Icon(Icons.wallpaper_rounded, color: AppPrefs.pharmaPrimary),
                        ),
                        title: const Text('الخلفيات ودرجة التعتيم', style: TextStyle(fontWeight: FontWeight.bold)),
                        subtitle: const Text('اختيار خلفية الدفعة أو من المعرض وضبط التعتيم'),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => const _WallpapersSubPage()),
                        ),
                      ),
                      const Divider(height: 1, indent: 64),
                      ListTile(
                        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                        leading: const CircleAvatar(
                          backgroundColor: Color(0xFFE0F2F1),
                          child: Icon(Icons.font_download_rounded, color: AppPrefs.pharmaPrimary),
                        ),
                        title: const Text('نوع الخط وحجم النص', style: TextStyle(fontWeight: FontWeight.bold)),
                        subtitle: Text('الخط الحالي: ${AppPrefs.fontFamily}'),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => const _FontAndSizeSubPage()),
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
                color: selected ? AppPrefs.pharmaPrimary : Colors.grey.withOpacity(0.35),
                width: selected ? 2.5 : 1,
              ),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  height: 22,
                  decoration: BoxDecoration(color: previewCard, borderRadius: BorderRadius.circular(6)),
                ),
                const SizedBox(height: 8),
                Container(
                  height: 22,
                  decoration: BoxDecoration(color: previewCard, borderRadius: BorderRadius.circular(6)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                selected ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
                color: selected ? AppPrefs.pharmaPrimary : Colors.grey,
                size: 20,
              ),
              const SizedBox(width: 6),
              Text(title, style: TextStyle(fontWeight: selected ? FontWeight.bold : FontWeight.normal)),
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
      final dest = File('${dir.path}/user_custom_wallpaper_${DateTime.now().millisecondsSinceEpoch}.jpg');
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
          textDirection: TextDirection.rtl,
          child: AppWallpaperScaffold(
            child: Scaffold(
              backgroundColor: AppPrefs.hasActiveWallpaper
                  ? Colors.transparent
                  : (isDark ? AppPrefs.darkScaffoldBg : AppPrefs.pharmaScaffoldBg),
              appBar: AppBar(title: const Text('الخلفيات ودرجة التعتيم')),
              body: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Card(
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        children: [
                          Text(
                            'درجة تعتيم الخلفية: ${(AppPrefs.wallpaperDim * 100).round()}%',
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                          ),
                          const SizedBox(height: 6),
                          Slider(
                            value: AppPrefs.wallpaperDim,
                            min: 0.0,
                            max: 0.92,
                            activeColor: AppPrefs.pharmaPrimary,
                            onChanged: (v) => AppPrefs.setWallpaperDim(v),
                          ),
                          const Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text('واضحة تماماً (0%)', style: TextStyle(fontSize: 11, color: Colors.grey)),
                              Text('تعتيم عالٍ (92%)', style: TextStyle(fontSize: 11, color: Colors.grey)),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Card(
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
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
                            label: const Text('اختيار صورة خلفية من معرض الهاتف'),
                            onPressed: () => _pickGalleryWallpaper(context),
                          ),
                          const SizedBox(height: 10),
                          OutlinedButton.icon(
                            icon: const Icon(Icons.restore_rounded),
                            label: const Text('العودة للخلفية الصيدلانية الافتراضية'),
                            onPressed: () => AppPrefs.setWallpaper('none', ''),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (AppPrefs.customCloudWallpapers.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    Card(
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('خلفيات الدفعة المعتمدة', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14.5)),
                            const SizedBox(height: 12),
                            GridView.builder(
                              shrinkWrap: true,
                              physics: const NeverScrollableScrollPhysics(),
                              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: 2,
                                crossAxisSpacing: 10,
                                mainAxisSpacing: 10,
                                childAspectRatio: 0.85,
                              ),
                              itemCount: AppPrefs.customCloudWallpapers.length,
                              itemBuilder: (_, idx) {
                                final wp = AppPrefs.customCloudWallpapers[idx];
                                final url = (wp['url'] ?? '').toString();
                                final selected = AppPrefs.wallpaperType == 'cloud' && AppPrefs.wallpaperValue == url;
                                return GestureDetector(
                                  onTap: () => AppPrefs.setWallpaper('cloud', url),
                                  child: Container(
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(14),
                                      border: Border.all(
                                        color: selected ? AppPrefs.pharmaPrimary : Colors.grey.withOpacity(0.3),
                                        width: selected ? 3 : 1,
                                      ),
                                    ),
                                    child: ClipRRect(
                                      borderRadius: BorderRadius.circular(12),
                                      child: Stack(
                                        fit: StackFit.expand,
                                        children: [
                                          Image.network(url, fit: BoxFit.cover),
                                          if (selected)
                                            const Align(
                                              alignment: Alignment.topRight,
                                              child: Padding(
                                                padding: EdgeInsets.all(6),
                                                child: CircleAvatar(
                                                  radius: 14,
                                                  backgroundColor: AppPrefs.pharmaPrimary,
                                                  child: Icon(Icons.check, color: Colors.white, size: 16),
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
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
      {'key': 'system', 'label': 'تلقائي'},
      {'key': 'cairo', 'label': 'القاهرة'},
      {'key': 'tajawal', 'label': 'تجوال'},
      {'key': 'amiri', 'label': 'النسخ (أميري)'},
      {'key': 'ruqaa', 'label': 'الرقعة'},
      {'key': 'almarai', 'label': 'المراعي'},
    ];

    final sizes = [
      {'scale': 0.88, 'label': 'صغير'},
      {'scale': 1.0, 'label': 'متوسط'},
      {'scale': 1.14, 'label': 'كبير'},
      {'scale': 1.28, 'label': 'ضخم'},
    ];

    return ValueListenableBuilder<int>(
      valueListenable: AppPrefs.settingsNotifier,
      builder: (context, _, __) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            backgroundColor: isDark ? AppPrefs.darkScaffoldBg : AppPrefs.pharmaScaffoldBg,
            appBar: AppBar(title: const Text('نوع الخط وحجم النص')),
            body: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: AppPrefs.pharmaPrimary.withOpacity(0.12),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: AppPrefs.pharmaPrimary.withOpacity(0.35)),
                  ),
                  child: Text(
                    'معاينة النص: دفعة 39 صيدلة (صناع الدواء) - جامعة صنعاء',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 15 * AppPrefs.fontScale,
                      fontWeight: FontWeight.bold,
                      color: isDark ? Colors.tealAccent : const Color(0xFF004D40),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Card(
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      alignment: WrapAlignment.center,
                      children: [
                        ...builtInFonts.map((f) {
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
                        }),
                        ...AppPrefs.customCloudFonts.map((cf) {
                          final key = 'custom_${cf['id'] ?? cf['name']}';
                          final label = (cf['name'] ?? 'خط مخصص').toString();
                          final selected = AppPrefs.fontFamily == key;
                          return ChoiceChip(
                            label: Text(
                              label,
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                color: selected ? Colors.white : null,
                              ),
                            ),
                            selected: selected,
                            selectedColor: AppPrefs.pharmaPrimary,
                            onSelected: (_) => AppPrefs.setFontFamily(key),
                          );
                        }),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Card(
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('حجم الخط:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                        const SizedBox(height: 12),
                        Container(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(25),
                            border: Border.all(color: Colors.grey.withOpacity(0.4)),
                          ),
                          child: Row(
                            children: sizes.map((sz) {
                              final sc = sz['scale'] as double;
                              final selected = (AppPrefs.fontScale - sc).abs() < 0.04;
                              return Expanded(
                                child: GestureDetector(
                                  onTap: () => AppPrefs.setFontScale(sc),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(vertical: 12),
                                    decoration: BoxDecoration(
                                      color: selected ? AppPrefs.pharmaPrimary : Colors.transparent,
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

class _SecurityLockSubPage extends StatelessWidget {
  const _SecurityLockSubPage();

  Future<void> _configurePin(BuildContext context) async {
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('تعيين رمز PIN للتطبيق'),
          content: TextField(
            controller: ctrl,
            keyboardType: TextInputType.number,
            obscureText: true,
            maxLength: 6,
            decoration: const InputDecoration(labelText: 'أدخل رمز PIN من 4 إلى 6 أرقام'),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
            ElevatedButton(
              onPressed: () {
                if (ctrl.text.trim().length >= 4) Navigator.pop(ctx, true);
              },
              child: const Text('حفظ الرمز'),
            ),
          ],
        ),
      ),
    );
    if (ok == true) {
      await AppPrefs.setAppLockConfig(lockType: 'pin', pin: ctrl.text.trim());
    }
  }

  Future<void> _configurePassword(BuildContext context) async {
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('تعيين كلمة مرور للتطبيق'),
          content: TextField(
            controller: ctrl,
            obscureText: true,
            decoration: const InputDecoration(labelText: 'اكتب كلمة المرور (4 أحرف على الأقل)'),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
            ElevatedButton(
              onPressed: () {
                if (ctrl.text.trim().length >= 4) Navigator.pop(ctx, true);
              },
              child: const Text('حفظ كلمة المرور'),
            ),
          ],
        ),
      ),
    );
    if (ok == true) {
      await AppPrefs.setAppLockConfig(lockType: 'password', password: ctrl.text.trim());
    }
  }

  Future<void> _configurePattern(BuildContext context) async {
    final patternStr = await showDialog<String>(
      context: context,
      builder: (ctx) => const _PatternSetupDialog(),
    );
    if (patternStr != null && patternStr.length >= 4) {
      await AppPrefs.setAppLockConfig(lockType: 'pattern', pattern: patternStr);
    }
  }

  Future<void> _configureBiometric(BuildContext context) async {
    final auth = LocalAuthentication();
    try {
      final canCheck = await auth.canCheckBiometrics || await auth.isDeviceSupported();
      if (!canCheck) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('هاتفك لا يدعم المصادقة الحيوية حالياً.'), backgroundColor: Colors.orange),
          );
        }
        return;
      }
      final didAuth = await auth.authenticate(
        localizedReason: 'تأكيد البصمة لتفعيل قفل تطبيق صناع الدواء',
        options: const AuthenticationOptions(biometricOnly: false, stickyAuth: true),
      );
      if (didAuth) {
        await AppPrefs.setAppLockConfig(lockType: 'biometric');
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return ValueListenableBuilder<int>(
      valueListenable: AppPrefs.settingsNotifier,
      builder: (context, _, __) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            backgroundColor: isDark ? AppPrefs.darkScaffoldBg : AppPrefs.pharmaScaffoldBg,
            appBar: AppBar(title: const Text('القفل والحماية')),
            body: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Card(
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                  child: Column(
                    children: [
                      RadioListTile<String>(
                        value: 'none',
                        groupValue: AppPrefs.appLockType,
                        activeColor: AppPrefs.pharmaPrimary,
                        title: const Text('بدون قفل', style: TextStyle(fontWeight: FontWeight.bold)),
                        subtitle: const Text('الدخول المباشر للتطبيق دون طلب رمز'),
                        onChanged: (_) => AppPrefs.setAppLockConfig(lockType: 'none'),
                      ),
                      const Divider(height: 1),
                      RadioListTile<String>(
                        value: 'biometric',
                        groupValue: AppPrefs.appLockType,
                        activeColor: AppPrefs.pharmaPrimary,
                        title: const Text('البصمة / التعرف الحيوي (Biometric)', style: TextStyle(fontWeight: FontWeight.bold)),
                        subtitle: const Text('فتح التطبيق ببصمة الإصبع أو الوجه'),
                        onChanged: (_) => _configureBiometric(context),
                      ),
                      const Divider(height: 1),
                      RadioListTile<String>(
                        value: 'pin',
                        groupValue: AppPrefs.appLockType,
                        activeColor: AppPrefs.pharmaPrimary,
                        title: const Text('رمز رقمي (PIN)', style: TextStyle(fontWeight: FontWeight.bold)),
                        subtitle: const Text('قفل التطبيق برمز مكون من 4 إلى 6 أرقام'),
                        onChanged: (_) => _configurePin(context),
                      ),
                      const Divider(height: 1),
                      RadioListTile<String>(
                        value: 'pattern',
                        groupValue: AppPrefs.appLockType,
                        activeColor: AppPrefs.pharmaPrimary,
                        title: const Text('نقش نمط (Pattern)', style: TextStyle(fontWeight: FontWeight.bold)),
                        subtitle: const Text('رسم نمط اتصال بين النقاط لفتح التطبيق'),
                        onChanged: (_) => _configurePattern(context),
                      ),
                      const Divider(height: 1),
                      RadioListTile<String>(
                        value: 'password',
                        groupValue: AppPrefs.appLockType,
                        activeColor: AppPrefs.pharmaPrimary,
                        title: const Text('كلمة مرور (Password)', style: TextStyle(fontWeight: FontWeight.bold)),
                        subtitle: const Text('حماية التطبيق بكلمة مرور نصية مخصصة'),
                        onChanged: (_) => _configurePassword(context),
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

class _PatternSetupDialog extends StatefulWidget {
  const _PatternSetupDialog();

  @override
  State<_PatternSetupDialog> createState() => _PatternSetupDialogState();
}

class _PatternSetupDialogState extends State<_PatternSetupDialog> {
  final List<int> _selectedNodes = [];

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        title: const Text('تعيين نقش النمط (اختر 4 نقاط على الأقل)'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              _selectedNodes.isEmpty
                  ? 'اضغط على النقاط بالترتيب لتكوين النمط'
                  : 'التسلسل المختار: ${_selectedNodes.map((e) => e + 1).join(' → ')}',
              style: const TextStyle(fontSize: 12.5, color: AppPrefs.pharmaPrimary, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 14),
            SizedBox(
              width: 210,
              height: 210,
              child: GridView.builder(
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  mainAxisSpacing: 16,
                  crossAxisSpacing: 16,
                ),
                itemCount: 9,
                itemBuilder: (_, i) {
                  final active = _selectedNodes.contains(i);
                  return GestureDetector(
                    onTap: () {
                      if (!active) {
                        setState(() => _selectedNodes.add(i));
                      }
                    },
                    child: CircleAvatar(
                      backgroundColor: active ? AppPrefs.pharmaPrimary : Colors.grey.withOpacity(0.22),
                      child: Text(
                        '${i + 1}',
                        style: TextStyle(
                          color: active ? Colors.white : Colors.black87,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => setState(() => _selectedNodes.clear()),
            child: const Text('مسح'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('إلغاء'),
          ),
          ElevatedButton(
            onPressed: _selectedNodes.length >= 4
                ? () => Navigator.pop(context, _selectedNodes.join('-'))
                : null,
            child: const Text('اعتماد النمط'),
          ),
        ],
      ),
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
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('إعادة ضبط الإعدادات الافتراضية'),
          content: const Text('هل تريد إعادة جميع إعدادات المظهر والخطوط والإشعارات إلى وضعها الافتراضي؟ لن يتم حذف ملفاتك أو تسجيل خروجك.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('رفض')),
            ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('موافق')),
          ],
        ),
      ),
    );
    if (confirmed == true) {
      await AppPrefs.resetAllSettings();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('✅ تمت إعادة ضبط الإعدادات الافتراضية بنجاح.'), backgroundColor: Colors.green),
        );
      }
    }
  }

  Future<void> _handleFactoryReset() async {
    final step1 = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('إعادة ضبط إعدادات المصنع'),
          content: const Text('هل أنت متأكد من رغبتك في بدء عملية إعادة ضبط إعدادات المصنع للتطبيق؟'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('رفض')),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent, foregroundColor: Colors.white),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('موافق'),
            ),
          ],
        ),
      ),
    );
    if (step1 != true || !mounted) return;

    final lockVerified = await AppLockVerifier.verifyUserLock(context);
    if (!lockVerified || !mounted) return;

    final finalApprove = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.warning_amber_rounded, color: Colors.red),
              SizedBox(width: 8),
              Text('تحذير نهائي'),
            ],
          ),
          content: const Text(
            'سيتم مسح جميع البيانات الموجودة على التطبيق نهائياً بما في ذلك الملفات والمراجع المحفوظة وكذلك سجل حضورك بالكامل.\n\nهل توافق على المتابعة؟',
            style: TextStyle(height: 1.5),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('رفض')),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: Colors.red, foregroundColor: Colors.white),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('موافقة'),
            ),
          ],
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
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: isDark ? AppPrefs.darkScaffoldBg : AppPrefs.pharmaScaffoldBg,
        appBar: AppBar(title: const Text('المزامنة والنسخ الاحتياطي وإعادة الضبط')),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              child: Column(
                children: [
                  ListTile(
                    leading: const Icon(Icons.sync_rounded, color: AppPrefs.pharmaPrimary),
                    title: const Text('مزامنة وتحديث البيانات الآن', style: TextStyle(fontWeight: FontWeight.bold)),
                    subtitle: Text('المستوى النشط: ${AppPrefs.activeLevelLabel}'),
                    trailing: ElevatedButton(
                      style: ElevatedButton.styleFrom(backgroundColor: AppPrefs.pharmaPrimary, foregroundColor: Colors.white),
                      onPressed: () async {
                        await widget.onSyncNow();
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('تمت المزامنة بنجاح ✓'), backgroundColor: Colors.green),
                          );
                        }
                      },
                      child: const Text('مزامنة'),
                    ),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(Icons.folder_zip_rounded, color: Colors.teal),
                    title: const Text('مساحة الملفات المحفوظة أوفلاين'),
                    subtitle: Text('${_usedMb.toStringAsFixed(2)} MB مستخدمة على الهاتف'),
                    trailing: TextButton(
                      onPressed: () async {
                        await LocalStorageManager.instance.clearAllLocalMaterials();
                        await _calcStorage();
                      },
                      child: const Text('تنظيف الكاش', style: TextStyle(color: Colors.redAccent)),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Card(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              child: Column(
                children: [
                  ListTile(
                    leading: const Icon(Icons.upload_file_rounded, color: AppPrefs.pharmaPrimary),
                    title: const Text('تصدير ومشاركة نسخة احتياطية (.json)', style: TextStyle(fontWeight: FontWeight.bold)),
                    onTap: () async {
                      final dir = await getTemporaryDirectory();
                      final f = File('${dir.path}/Sonaa_AlDawa_Backup.json');
                      await f.writeAsString(AppPrefs.exportBackupJson());
                      await Share.shareXFiles([XFile(f.path)], text: 'نسخة احتياطية لإعدادات صناع الدواء');
                    },
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(Icons.download_for_offline_rounded, color: Colors.blue),
                    title: const Text('استيراد نسخة احتياطية (.json)', style: TextStyle(fontWeight: FontWeight.bold)),
                    onTap: () async {
                      final res = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: ['json']);
                      if (res != null && res.files.single.path != null) {
                        final raw = await File(res.files.single.path!).readAsString();
                        final ok = await AppPrefs.importBackupJson(raw);
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(ok ? '✅ تم استيراد الإعدادات بنجاح' : '❌ ملف النسخة الاحتياطية غير صالح'),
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
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              child: Column(
                children: [
                  ListTile(
                    leading: const Icon(Icons.settings_backup_restore_rounded, color: Colors.orange),
                    title: const Text('إعادة ضبط الإعدادات الافتراضية', style: TextStyle(fontWeight: FontWeight.bold, color: Colors.orange)),
                    subtitle: const Text('إرجاع الألوان والخطوط والتنبيهات للوضع الأصلي'),
                    onTap: _handleResetDefaults,
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(Icons.delete_forever_rounded, color: Colors.red),
                    title: const Text('إعادة ضبط إعدادات المصنع', style: TextStyle(fontWeight: FontWeight.bold, color: Colors.red)),
                    subtitle: const Text('مسح شامل لكافة بيانات التطبيق والملفات المحلية'),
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
  State<_GeneralManagementSubPage> createState() => _GeneralManagementSubPageState();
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
      setState(() => _practicalGroup = prefs.getString('practical_group') ?? 'A');
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return ValueListenableBuilder<int>(
      valueListenable: AppPrefs.settingsNotifier,
      builder: (context, _, __) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            backgroundColor: isDark ? AppPrefs.darkScaffoldBg : AppPrefs.pharmaScaffoldBg,
            appBar: AppBar(title: const Text('الإدارة العامة واللغة')),
            body: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Card(
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('لغة التطبيق', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: ChoiceChip(
                                label: const Center(child: Text('العربية')),
                                selected: !AppPrefs.isEnglish,
                                selectedColor: AppPrefs.pharmaPrimary,
                                labelStyle: TextStyle(color: !AppPrefs.isEnglish ? Colors.white : null, fontWeight: FontWeight.bold),
                                onSelected: (_) => AppPrefs.setLang('ar'),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: ChoiceChip(
                                label: const Center(child: Text('English')),
                                selected: AppPrefs.isEnglish,
                                selectedColor: AppPrefs.pharmaPrimary,
                                labelStyle: TextStyle(color: AppPrefs.isEnglish ? Colors.white : null, fontWeight: FontWeight.bold),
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
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('مجموعة العملي الخاصة بك', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                        const SizedBox(height: 12),
                        Row(
                          children: ['A', 'B', 'C', 'D'].map((g) {
                            final sel = _practicalGroup == g;
                            return Expanded(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 4),
                                child: ChoiceChip(
                                  label: Center(child: Text('مجموعة $g', style: TextStyle(fontSize: 12, color: sel ? Colors.white : null, fontWeight: FontWeight.bold))),
                                  selected: sel,
                                  selectedColor: AppPrefs.pharmaPrimary,
                                  onSelected: (_) async {
                                    final prefs = await SharedPreferences.getInstance();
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
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                  child: SwitchListTile(
                    title: const Text('عرض المواد الدراسية كشبكة (Grid)', style: TextStyle(fontWeight: FontWeight.bold)),
                    subtitle: const Text('تبديل عرض المواد في الرئيسية بين القائمة والشبكة'),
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

class _AboutAppSubPage extends StatefulWidget {
  const _AboutAppSubPage();

  @override
  State<_AboutAppSubPage> createState() => _AboutAppSubPageState();
}

class _AboutAppSubPageState extends State<_AboutAppSubPage> {
  static const String currentAppVersion = '1.5.0';
  String _latestVersion = currentAppVersion;
  String _apkDownloadUrl = '';
  String _releaseNotes = 'الإصدار المستقر لدفعة 39 صيدلة (صناع الدواء).';
  bool _checking = false;
  bool _downloading = false;
  double _downloadProgress = 0.0;

  @override
  void initState() {
    super.initState();
    _checkForUpdates();
  }

  Future<void> _checkForUpdates() async {
    setState(() => _checking = true);
    try {
      final rows = await Supabase.instance.client
          .from('app_settings')
          .select('key, value')
          .inFilter('key', ['latest_version', 'apk_download_url', 'release_notes']);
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
        const SnackBar(content: Text('أنت تستخدم أحدث إصدار متاح حالياً ($currentAppVersion) ✓'), backgroundColor: Colors.green),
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
          setState(() => _downloadProgress = (received / total).clamp(0.02, 0.99));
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

      await Share.shareXFiles([XFile(apkFile.path)], text: 'تثبيت تحديث صناع الدواء v$_latestVersion');
    } catch (e) {
      if (mounted) {
        setState(() => _downloading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تعذر تحميل التحديث داخل التطبيق: $e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      client.close();
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final hasNewer = _latestVersion != currentAppVersion && _apkDownloadUrl.isNotEmpty;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: isDark ? AppPrefs.darkScaffoldBg : AppPrefs.pharmaScaffoldBg,
        appBar: AppBar(title: const Text('حول التطبيق')),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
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
                      child: const Icon(Icons.medication_liquid_rounded, size: 52, color: AppPrefs.pharmaPrimary),
                    ),
                    const SizedBox(height: 12),
                    const Text('صناع الدواء', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
                    const Text('دفعة 39 صيدلة — جامعة صنعاء', style: TextStyle(color: AppPrefs.pharmaPrimary, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 6),
                    Text('الإصدار الحالي: v$currentAppVersion', style: const TextStyle(color: Colors.grey, fontSize: 13)),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
            Card(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('تحديث التطبيق الداخلي', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15.5)),
                        if (_checking)
                          const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        else
                          Chip(
                            label: Text(hasNewer ? 'يتوفر v$_latestVersion' : 'محدّث ✓', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
                            backgroundColor: (hasNewer ? Colors.orange : Colors.green).withOpacity(0.15),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(_releaseNotes, style: const TextStyle(fontSize: 13, color: Colors.grey)),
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
                        'جاري تحميل التحديث داخل التطبيق: ${(_downloadProgress * 100).round()}%',
                        style: const TextStyle(fontWeight: FontWeight.bold, color: AppPrefs.pharmaPrimary, fontSize: 12.5),
                      ),
                    ],
                    const SizedBox(height: 14),
                    SizedBox(
                      width: double.infinity,
                      height: 46,
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppPrefs.pharmaPrimary,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                        icon: const Icon(Icons.system_update_rounded),
                        label: Text(
                          hasNewer ? 'تحميل وتثبيت التحديث v$_latestVersion الآن' : 'التحقق من وجود تحديثات',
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
            const SizedBox(height: 14),
            Card(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
              child: ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
                leading: const CircleAvatar(
                  backgroundColor: Color(0xFFFFEBEE),
                  child: Icon(Icons.picture_as_pdf_rounded, color: Colors.redAccent),
                ),
                title: const Text('دليل الاستخدام والتعليمات (PDF)', style: TextStyle(fontWeight: FontWeight.bold)),
                subtitle: const Text('شرح مصوّر لكافة واجهات وأدوات تطبيق صناع الدواء'),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const _AppUserGuidePdfScreen()),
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

  @override
  void initState() {
    super.initState();
    _prepareIllustratedPdfGuide();
  }

  Future<void> _prepareIllustratedPdfGuide() async {
    final dir = await getApplicationDocumentsDirectory();
    final file = File('${dir.path}/Sonaa_AlDawa_User_Guide_v1.5.pdf');
    if (!file.existsSync()) {
      final bytes = _buildMinimalValidPdf();
      await file.writeAsBytes(bytes);
    }
    if (mounted) setState(() => _pdfFile = file);
  }

  List<int> _buildMinimalValidPdf() {
    const contentStream =
        "BT\n"
        "/F1 18 Tf\n"
        "50 770 Td\n"
        "(Sonaa Al-Dawa - Batch 39 Pharmacy User Guide) Tj\n"
        "/F1 12 Tf\n"
        "0 -30 Td\n"
        "(1. Main Screen & Materials: Browse all subjects, lectures, PDFs, DOCX, PPTX offline.) Tj\n"
        "0 -22 Td\n"
        "(2. Unified Offline Attendance: Use Bluetooth Radar, Dynamic 10s PIN, or QR Badge.) Tj\n"
        "0 -22 Td\n"
        "(3. Floating Side Dock: Access Pharmacist Bag, Exam Night Bag, GPA Calculator & Directory.) Tj\n"
        "0 -22 Td\n"
        "(4. Samsung-Style Settings: Customize Sounds, Wallpapers, Fonts, App Lock & Backups.) Tj\n"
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
    buf.write('trailer << /Size ${objects.length + 1} /Root 1 0 R >>\nstartxref\n$xrefPos\n%%EOF');
    return utf8.encode(buf.toString());
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('دليل الاستخدام والتعليمات (PDF)')),
        body: _pdfFile == null
            ? const Center(child: CircularProgressIndicator())
            : SfPdfViewer.file(_pdfFile!),
      ),
    );
  }
}

class AppLockVerifier {
  static Future<bool> verifyUserLock(BuildContext context) async {
    final type = AppPrefs.appLockType;
    if (type == 'none') return true;

    if (type == 'biometric') {
      final auth = LocalAuthentication();
      try {
        return await auth.authenticate(
          localizedReason: 'يرجى التحقق من هويتك للمتابعة',
          options: const AuthenticationOptions(biometricOnly: false, stickyAuth: true),
        );
      } catch (_) {
        return false;
      }
    }

    if (type == 'pattern') {
      final entered = await showDialog<String>(
        context: context,
        barrierDismissible: false,
        builder: (_) => const _PatternSetupDialog(),
      );
      return entered == AppPrefs.appPattern;
    }

    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text(type == 'pin' ? 'أدخل رمز PIN الخاص بالتطبيق' : 'أدخل كلمة مرور التطبيق'),
          content: TextField(
            controller: ctrl,
            obscureText: true,
            keyboardType: type == 'pin' ? TextInputType.number : TextInputType.text,
            decoration: const InputDecoration(labelText: 'رمز التحقق'),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
            ElevatedButton(
              onPressed: () {
                final expected = type == 'pin' ? AppPrefs.appPin : AppPrefs.appPassword;
                if (ctrl.text.trim() == expected) {
                  Navigator.pop(ctx, true);
                } else {
                  ScaffoldMessenger.of(ctx).showSnackBar(
                    const SnackBar(content: Text('❌ الرمز غير صحيح'), backgroundColor: Colors.red),
                  );
                }
              },
              child: const Text('متابعة'),
            ),
          ],
        ),
      ),
    );
    return ok == true;
  }
}
