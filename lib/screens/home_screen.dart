import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../app_prefs.dart';
import '../services/notification_service.dart';
import '../subject_screen.dart';
import '../gpa_screen.dart';
import '../directory_screen.dart';
import 'settings_screen.dart';

class HomeScreen extends StatefulWidget {
  final VoidCallback onOpenAdminPanel;
  final VoidCallback onOpenUnifiedAttendance;
  final VoidCallback onOpenAdminRadar;

  const HomeScreen({
    super.key,
    required this.onOpenAdminPanel,
    required this.onOpenUnifiedAttendance,
    required this.onOpenAdminRadar,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  String _studentName = 'طالب صناع الدواء';
  String _studentId = '';
  String _studentGender = 'male';
  bool _isAdmin = false;
  bool _isVipAdmin = false;

  List<Map<String, dynamic>> _subjects = [];
  List<Map<String, dynamic>> _announcements = [];
  List<Map<String, dynamic>> _schedules = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _initDashboard();
  }

  Future<void> _initDashboard() async {
    final prefs = await SharedPreferences.getInstance();
    _studentName = prefs.getString('student_name') ?? 'طالب صناع الدواء';
    _studentId = prefs.getString('student_id') ?? '';
    _studentGender = prefs.getString('student_gender') ?? 'male';
    _isAdmin = prefs.getBool('is_admin') ?? false;
    _isVipAdmin = prefs.getBool('is_vip_admin') ?? false;

    // تحميل الكاش المحلي فوراً (أوفلاين 100%)
    try {
      final rawSub = prefs.getString('cache_subjects');
      if (rawSub != null && rawSub.isNotEmpty) {
        _subjects = List<Map<String, dynamic>>.from(
          (jsonDecode(rawSub) as List)
              .map((e) => Map<String, dynamic>.from(e as Map)),
        );
      }
      final rawAnn = prefs.getString('cache_announcements');
      if (rawAnn != null && rawAnn.isNotEmpty) {
        _announcements = List<Map<String, dynamic>>.from(
          (jsonDecode(rawAnn) as List)
              .map((e) => Map<String, dynamic>.from(e as Map)),
        );
      }
      final rawSch = prefs.getString('cache_schedules');
      if (rawSch != null && rawSch.isNotEmpty) {
        _schedules = List<Map<String, dynamic>>.from(
          (jsonDecode(rawSch) as List)
              .map((e) => Map<String, dynamic>.from(e as Map)),
        );
      }
    } catch (_) {}

    if (mounted) setState(() => _loading = false);

    // تشغيل تذكيرات الأذكار وجدولة منبهات المحاضرات في الخلفية بدون أي شريط عائم أو شاشة إذن
    NotificationService.instance.startPeriodicDhikrReminder();
    if (_schedules.isNotEmpty) {
      NotificationService.instance.syncScheduleOfflineAlarms(_schedules);
    }

    await _syncCloudData();
  }

  Future<void> _syncCloudData() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final client = Supabase.instance.client;

      final subRows = await client.from('subjects').select().order('id');
      _subjects = subRows.map((e) => Map<String, dynamic>.from(e)).toList();
      await prefs.setString('cache_subjects', jsonEncode(_subjects));

      final annRows = await client
          .from('announcements')
          .select()
          .order('id', ascending: false)
          .limit(15);
      _announcements = annRows
          .map((e) => Map<String, dynamic>.from(e))
          .where((a) {
        final scope = (a['target_gender'] ?? 'all').toString();
        return scope == 'all' || scope == _studentGender || _isVipAdmin;
      }).toList();
      await prefs.setString('cache_announcements', jsonEncode(_announcements));

      final schRows = await client.from('schedules').select().order('id');
      _schedules = schRows.map((e) => Map<String, dynamic>.from(e)).toList();
      await prefs.setString('cache_schedules', jsonEncode(_schedules));
      await NotificationService.instance.syncScheduleOfflineAlarms(_schedules);

      if (mounted) setState(() {});
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: AppPrefs.settingsNotifier,
      builder: (context, _, __) {
        final isDark = Theme.of(context).brightness == Brightness.dark;
        final cardBg = isDark ? AppPrefs.darkCardBg : Colors.white;
        const primary = AppPrefs.pharmaPrimary;
        final orderedSubjects = AppPrefs.applySubjectOrder(_subjects);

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
                title: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      AppPrefs.tr('صناع الدواء • دفعة 39',
                          'Sonaa Al-Dawa • Batch 39'),
                      style: const TextStyle(
                          fontWeight: FontWeight.bold, fontSize: 18),
                    ),
                    Text(
                      _studentName,
                      style: const TextStyle(
                          fontSize: 12,
                          color: primary,
                          fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
                actions: [
                  if (_isAdmin || _isVipAdmin)
                    IconButton(
                      tooltip: AppPrefs.tr('لوحة الإدارة', 'Admin Panel'),
                      icon: const Icon(Icons.admin_panel_settings_rounded,
                          color: primary),
                      onPressed: widget.onOpenAdminPanel,
                    ),
                  IconButton(
                    tooltip: AppPrefs.tr('الإعدادات', 'Settings'),
                    icon: const Icon(Icons.settings_rounded),
                    onPressed: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) =>
                              SettingsScreen(onSyncNow: _syncCloudData),
                        ),
                      );
                    },
                  ),
                ],
              ),
              body: RefreshIndicator(
                onRefresh: _syncCloudData,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                  children: [
                    // بطاقة الترحيب والمستوى الدراسي
                    Container(
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [Color(0xFF00695C), Color(0xFF00897B)],
                        ),
                        borderRadius: BorderRadius.circular(22),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  AppPrefs.tr(
                                      'أهلاً بك في منصة صناع الدواء',
                                      'Welcome to Sonaa Al-Dawa'),
                                  style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 16),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  AppPrefs.activeLevelLabel,
                                  style: const TextStyle(
                                      color: Colors.white70, fontSize: 12.5),
                                ),
                              ],
                            ),
                          ),
                          const Icon(Icons.medication_liquid_rounded,
                              color: Colors.white, size: 42),
                        ],
                      ),
                    ),

                    // الإعلانات والتصويت
                    if (AppPrefs.showAnnouncements &&
                        _announcements.isNotEmpty) ...[
                      const SizedBox(height: 14),
                      SizedBox(
                        height: 112,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: _announcements.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(width: 10),
                          itemBuilder: (_, i) {
                            final ann = _announcements[i];
                            return Container(
                              width: 270,
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: cardBg,
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(
                                    color: primary.withOpacity(0.25)),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Row(
                                    children: [
                                      const Icon(Icons.campaign_rounded,
                                          color: primary, size: 18),
                                      const SizedBox(width: 6),
                                      Expanded(
                                        child: Text(
                                          (ann['title'] ?? '').toString(),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                              fontWeight: FontWeight.bold,
                                              fontSize: 13.5),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    (ann['description'] ?? ann['body'] ?? '')
                                        .toString(),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                        fontSize: 12, color: Colors.grey),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                      ),
                    ],

                    // الأدوات السريعة
                    if (AppPrefs.showQuickCards) ...[
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Expanded(
                            child: _quickActionCard(
                              cardBg: cardBg,
                              icon: Icons.radar_rounded,
                              color: primary,
                              title: AppPrefs.tr(
                                  'التحضير السريع', 'Fast Check-in'),
                              onTap: widget.onOpenUnifiedAttendance,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _quickActionCard(
                              cardBg: cardBg,
                              icon: Icons.calculate_rounded,
                              color: Colors.purple,
                              title:
                                  AppPrefs.tr('حاسبة المعدل', 'GPA Calc'),
                              onTap: () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                    builder: (_) => const GpaScreen()),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _quickActionCard(
                              cardBg: cardBg,
                              icon: Icons.contacts_rounded,
                              color: Colors.blue,
                              title: AppPrefs.tr('دليل الدفعة', 'Directory'),
                              onTap: () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                    builder: (_) => const DirectoryScreen()),
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (_isAdmin || _isVipAdmin) ...[
                        const SizedBox(height: 10),
                        SizedBox(
                          width: double.infinity,
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: primary,
                              foregroundColor: Colors.white,
                              padding:
                                  const EdgeInsets.symmetric(vertical: 12),
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14)),
                            ),
                            icon: const Icon(Icons.radar_rounded),
                            label: Text(
                              AppPrefs.tr('فتح وتشغيل رادار التحضير (للمشرفين)',
                                  'Open Attendance Radar (Admins)'),
                              style:
                                  const TextStyle(fontWeight: FontWeight.bold),
                            ),
                            onPressed: widget.onOpenAdminRadar,
                          ),
                        ),
                      ],
                    ],

                    const SizedBox(height: 18),
                    Text(
                      AppPrefs.tr('المقررات والمواد الدراسية',
                          'Academic Courses & Subjects'),
                      style: const TextStyle(
                          fontSize: 16.5, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 10),

                    if (_loading)
                      const Center(
                          child: Padding(
                        padding: EdgeInsets.all(24),
                        child: CircularProgressIndicator(),
                      ))
                    else if (orderedSubjects.isEmpty)
                      Card(
                        color: cardBg,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(18)),
                        child: Padding(
                          padding: const EdgeInsets.all(20),
                          child: Text(
                            AppPrefs.tr(
                                'اسحب للأسفل لمزامنة المواد الدراسية من السحابة.',
                                'Pull down to sync subjects from cloud.'),
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: Colors.grey),
                          ),
                        ),
                      )
                    else if (AppPrefs.subjectsGrid)
                      GridView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: orderedSubjects.length,
                        gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 2,
                          mainAxisSpacing: 10,
                          crossAxisSpacing: 10,
                          childAspectRatio: 1.25,
                        ),
                        itemBuilder: (_, idx) {
                          final sub = orderedSubjects[idx];
                          final name =
                              (sub['name'] ?? sub['title'] ?? '').toString();
                          final vis = AppPrefs.subjectVisuals(name);
                          return InkWell(
                            borderRadius: BorderRadius.circular(20),
                            onTap: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => SubjectScreen(
                                    subject: sub, defaultColor: vis.color),
                              ),
                            ),
                            child: Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: cardBg,
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  CircleAvatar(
                                    radius: 22,
                                    backgroundColor:
                                        vis.color.withOpacity(0.15),
                                    child: Icon(vis.icon, color: vis.color),
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    name,
                                    maxLines: 2,
                                    textAlign: TextAlign.center,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 13.5),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      )
                    else
                      ...orderedSubjects.map((sub) {
                        final name =
                            (sub['name'] ?? sub['title'] ?? '').toString();
                        final doc = (sub['doctor_name'] ?? '').toString();
                        final vis = AppPrefs.subjectVisuals(name);
                        return Card(
                          color: cardBg,
                          margin: const EdgeInsets.only(bottom: 10),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(18)),
                          child: ListTile(
                            contentPadding: const EdgeInsets.symmetric(
                                horizontal: 16, vertical: 6),
                            leading: CircleAvatar(
                              backgroundColor: vis.color.withOpacity(0.15),
                              child: Icon(vis.icon, color: vis.color),
                            ),
                            title: Text(name,
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold, fontSize: 15)),
                            subtitle: doc.isNotEmpty
                                ? Text(doc,
                                    style: const TextStyle(
                                        fontSize: 12, color: Colors.grey))
                                : null,
                            trailing: Icon(
                              AppPrefs.isEnglish
                                  ? Icons.chevron_right_rounded
                                  : Icons.chevron_left_rounded,
                              color: Colors.grey,
                            ),
                            onTap: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => SubjectScreen(
                                    subject: sub, defaultColor: vis.color),
                              ),
                            ),
                          ),
                        );
                      }),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _quickActionCard({
    required Color cardBg,
    required IconData icon,
    required Color color,
    required String title,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Column(
          children: [
            CircleAvatar(
              radius: 20,
              backgroundColor: color.withOpacity(0.15),
              child: Icon(icon, color: color, size: 22),
            ),
            const SizedBox(height: 8),
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style:
                  const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5),
            ),
          ],
        ),
      ),
    );
  }
}
