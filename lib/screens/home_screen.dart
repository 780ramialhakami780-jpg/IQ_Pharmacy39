import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../app_prefs.dart';
import '../services/notification_service.dart';
import '../subject_screen.dart';
import '../gpa_screen.dart';
import '../directory_screen.dart';
import '../attendance_radar.dart';
import 'settings_screen.dart';
import 'materials_archive_viewer_screen.dart';

class AppLocalizer {
  static String localizeSubjectName(dynamic subject) {
    if (subject is Map) {
      return (subject['name'] ?? subject['title'] ?? 'مادة دراسية').toString();
    }
    return subject?.toString() ?? 'مادة دراسية';
  }
}

class AppLockGuard {
  static bool isPickingExternalFile = false;
}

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

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();

  int _selectedTabIndex = 0;
  int _selectedScheduleDayIndex = 0;
  bool _isSyncing = false;
  bool _isSideDockExpanded = false;

  String _studentId = '';
  String _studentName = '';
  String _studentGender = 'male';
  String _practicalGroup = 'A';
  bool _isAdmin = false;
  bool _isVipAdmin = false;

  String _searchQuery = '';
  String _headerLogoUrl = '';
  String _urgentBannerText = '';
  String _todayCalendarOccasion = '';

  List<Map<String, dynamic>> _subjects = [];
  List<Map<String, dynamic>> _announcements = [];
  List<Map<String, dynamic>> _schedules = [];
  List<Map<String, dynamic>> _assignments = [];
  List<Map<String, dynamic>> _myAttendance = [];
  List<Map<String, dynamic>> _chatMessages = [];
  List<Map<String, dynamic>> _referenceCards = [];

  final Set<String> _dismissedAnnouncementIds = {};
  final Map<String, int> _userVotes = {};
  final TextEditingController _chatCtrl = TextEditingController();
  final TextEditingController _assistantInquiryCtrl = TextEditingController();

  final List<String> _weekDays = const [
    'السبت',
    'الأحد',
    'الاثنين',
    'الثلاثاء',
    'الأربعاء',
    'الخميس',
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initHomeData();
    NotificationService.instance.startPeriodicDhikrReminder(context: context);
    NotificationService.instance.onDeepLinkTriggered = _handleDeepLink;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    NotificationService.instance.stopPeriodicDhikrReminder();
    _chatCtrl.dispose();
    _assistantInquiryCtrl.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _syncCloudDataSilently();
    }
  }

  bool _matchesGender(Map<String, dynamic> item) {
    final target = (item['target_gender'] ?? 'all').toString().trim().toLowerCase();
    if (target.isEmpty || target == 'all') return true;
    return target == _studentGender;
  }

  Future<void> _initHomeData() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _studentId = prefs.getString('student_id') ?? '';
      _studentName = prefs.getString('student_name') ?? 'طالب صناع الدواء';
      _studentGender = prefs.getString('student_gender') ?? 'male';
      _practicalGroup = prefs.getString('practical_group') ?? 'A';
      _isAdmin = prefs.getBool('is_admin') ?? false;
      _isVipAdmin = prefs.getBool('is_vip_admin') ?? false;
      _headerLogoUrl = prefs.getString('cache_header_logo_url') ?? '';
      _urgentBannerText = prefs.getString('cache_urgent_banner') ?? '';
      _todayCalendarOccasion = prefs.getString('cache_today_occasion') ?? '';
    });

    await _loadCachedCollections(prefs);
    await _syncCloudDataSilently();
  }

  Future<void> _loadCachedCollections(SharedPreferences prefs) async {
    List<Map<String, dynamic>> decodeList(String key) {
      try {
        final raw = prefs.getString(key);
        if (raw == null || raw.isEmpty) return [];
        final list = jsonDecode(raw) as List<dynamic>;
        return list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
      } catch (_) {
        return [];
      }
    }

    if (!mounted) return;
    setState(() {
      _subjects = decodeList('cache_subjects_$_studentGender');
      _announcements = decodeList('cache_announcements_$_studentGender');
      _schedules = decodeList('cache_schedules_$_studentGender');
      _assignments = decodeList('cache_assignments_$_studentGender');
      _myAttendance = decodeList('cache_my_attendance');
      _chatMessages = decodeList('cache_chat_$_studentGender');
      _referenceCards = decodeList('cache_ref_cards_$_studentGender');
    });
  }

  void _handleDeepLink(Map<String, dynamic> payload) {
    final target = payload['resolved_target']?.toString() ?? '';
    if (target == 'admin_radar_screen') {
      widget.onOpenAdminRadar();
    } else if (target == 'student_fast_attendance_sheet') {
      widget.onOpenUnifiedAttendance();
    }
  }

  Future<void> _syncCloudDataSilently() async {
    if (_isSyncing) return;
    setState(() => _isSyncing = true);

    try {
      final client = Supabase.instance.client;
      final prefs = await SharedPreferences.getInstance();

      // 1. جلب إعدادات التطبيق الديناميكية من VIP (الشعار، الشريط العاجل، مناسبات التقويم، النغمات، الخلفيات، الخطوط)
      try {
        final settingsRows = await client
            .from('app_settings')
            .select('key, value')
            .timeout(const Duration(seconds: 8));
        final Map<String, String> settingsMap = {
          for (final r in settingsRows)
            (r['key'] ?? '').toString(): (r['value'] ?? '').toString()
        };

        final logo = settingsMap['header_logo_url'] ?? '';
        final urgent = settingsMap['urgent_banner'] ?? '';
        await prefs.setString('cache_header_logo_url', logo);
        await prefs.setString('cache_urgent_banner', urgent);

        // مناسبات التقويم الميلادي
        String matchedOccasion = '';
        final rawCal = settingsMap['calendar_events'] ?? '[]';
        try {
          final calList = jsonDecode(rawCal) as List<dynamic>;
          final now = DateTime.now();
          final today1 = '${now.day.toString().padLeft(2, '0')}-${now.month.toString().padLeft(2, '0')}-${now.year}';
          final today2 = '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
          for (final ev in calList) {
            if (ev is Map) {
              final d = (ev['date'] ?? '').toString().trim();
              if (d == today1 || d == today2) {
                matchedOccasion = (ev['title'] ?? '').toString().trim();
                break;
              }
            }
          }
        } catch (_) {}
        await prefs.setString('cache_today_occasion', matchedOccasion);

        // تحديث الأصول السحابية (الخطوط، الخلفيات، النغمات، المستوى النشط)
        List<Map<String, dynamic>> parseList(String raw) {
          try {
            return (jsonDecode(raw) as List)
                .map((e) => Map<String, dynamic>.from(e as Map))
                .toList();
          } catch (_) {
            return [];
          }
        }

        await AppPrefs.updateCloudAssets(
          fonts: parseList(settingsMap['custom_fonts'] ?? '[]'),
          wallpapers: parseList(settingsMap['custom_wallpapers'] ?? '[]'),
          ringtones: parseList(settingsMap['custom_ringtones'] ?? '[]'),
          activeLevel: settingsMap['active_level_label'],
        );

        final dhikrRaw = settingsMap['custom_dhikr_list'] ?? '';
        if (dhikrRaw.isNotEmpty) {
          final dList = parseList(dhikrRaw)
              .map((e) => (e['text'] ?? '').toString())
              .where((t) => t.isNotEmpty)
              .toList();
          if (dList.isNotEmpty) NotificationService.customDhikrList = dList;
        }

        if (mounted) {
          setState(() {
            _headerLogoUrl = logo;
            _urgentBannerText = urgent;
            _todayCalendarOccasion = matchedOccasion;
          });
        }
      } catch (_) {}

      // 2. جلب المواد، الإعلانات، الجدول، التكاليف، البطاقات المرجعية، والدردشة
      try {
        final subRows = await client.from('subjects').select().order('id');
        final filtered = subRows
            .map((e) => Map<String, dynamic>.from(e))
            .where(_matchesGender)
            .toList();
        await prefs.setString('cache_subjects_$_studentGender', jsonEncode(filtered));
        if (mounted) setState(() => _subjects = filtered);
      } catch (_) {}

      try {
        final annRows = await client.from('announcements').select().order('id', ascending: false);
        final filtered = annRows
            .map((e) => Map<String, dynamic>.from(e))
            .where(_matchesGender)
            .toList();
        await prefs.setString('cache_announcements_$_studentGender', jsonEncode(filtered));
        if (mounted) setState(() => _announcements = filtered);
      } catch (_) {}

      try {
        final schRows = await client.from('schedules').select().order('id');
        final filtered = schRows
            .map((e) => Map<String, dynamic>.from(e))
            .where(_matchesGender)
            .toList();
        await prefs.setString('cache_schedules_$_studentGender', jsonEncode(filtered));
        await NotificationService.instance.syncScheduleOfflineAlarms(filtered);
        if (mounted) setState(() => _schedules = filtered);
      } catch (_) {}

      try {
        final assRows = await client.from('assignments').select().order('id', ascending: false);
        final filtered = assRows
            .map((e) => Map<String, dynamic>.from(e))
            .where(_matchesGender)
            .toList();
        await prefs.setString('cache_assignments_$_studentGender', jsonEncode(filtered));
        if (mounted) setState(() => _assignments = filtered);
      } catch (_) {}

      try {
        final refRows = await client.from('reference_cards').select().order('id', ascending: false);
        final filtered = refRows
            .map((e) => Map<String, dynamic>.from(e))
            .where(_matchesGender)
            .toList();
        await prefs.setString('cache_ref_cards_$_studentGender', jsonEncode(filtered));
        if (mounted) setState(() => _referenceCards = filtered);
      } catch (_) {}

      try {
        final chatRows = await client
            .from('public_messages')
            .select()
            .order('id', ascending: false)
            .limit(40);
        final filtered = chatRows
            .map((e) => Map<String, dynamic>.from(e))
            .where(_matchesGender)
            .toList()
            .reversed
            .toList();
        await prefs.setString('cache_chat_$_studentGender', jsonEncode(filtered));
        if (mounted) setState(() => _chatMessages = filtered);
      } catch (_) {}

      await _loadCachedCollections(prefs);
    } finally {
      if (mounted) setState(() => _isSyncing = false);
    }
  }

  String _greetingText() {
    final hour = DateTime.now().hour;
    if (hour < 12) return AppPrefs.tr('صباح الخير', 'Good morning');
    return AppPrefs.tr('مساء الخير', 'Good evening');
  }

  String _arabicDateBadge() {
    if (_todayCalendarOccasion.isNotEmpty) {
      return '🎉 $_todayCalendarOccasion';
    }
    const days = ['الإثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت', 'الأحد'];
    const months = [
      'يناير', 'فبراير', 'مارس', 'أبريل', 'مايو', 'يونيو',
      'يوليو', 'أغسطس', 'سبتمبر', 'أكتوبر', 'نوفمبر', 'ديسمبر'
    ];
    final now = DateTime.now();
    return '${days[now.weekday - 1]}، ${now.day} ${months[now.month - 1]}';
  }

  Future<bool> _onWillPopExit() async {
    final shouldExit = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: const Row(
            children: [
              Icon(Icons.exit_to_app_rounded, color: Colors.red),
              SizedBox(width: 8),
              Text('تأكيد الخروج'),
            ],
          ),
          content: const Text(
            'هل تريد إغلاق تطبيق صناع الدواء الآن؟ سيتم حفظ كافة بياناتك المحلية بأمان.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('البقاء'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.red,
                foregroundColor: Colors.white,
              ),
              child: const Text('خروج نهائي'),
            ),
          ],
        ),
      ),
    );

    if (shouldExit == true) {
      NotificationService.instance.stopPeriodicDhikrReminder();
      await SystemNavigator.pop();
      exit(0);
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? AppPrefs.darkCardBg : Colors.white;
    const primary = AppPrefs.pharmaPrimary;

    return ValueListenableBuilder<int>(
      valueListenable: AppPrefs.settingsNotifier,
      builder: (context, _, __) {
        return PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) async {
            if (didPop) return;
            await _onWillPopExit();
          },
          child: Directionality(
            textDirection: TextDirection.rtl,
            child: AppWallpaperScaffold(
              child: Scaffold(
                key: _scaffoldKey,
                backgroundColor: AppPrefs.hasActiveWallpaper
                    ? Colors.transparent
                    : (isDark ? AppPrefs.darkScaffoldBg : AppPrefs.pharmaScaffoldBg),
                // القائمة الجانبية المختصرة: بدون بطاقة الطالب وبدون مبدّل اللغة، وتبدأ مباشرة بـ "إعدادات التطبيق"
                drawer: _buildCleanNavigationDrawer(cardBg, primary),
                body: SafeArea(
                  child: Stack(
                    children: [
                      Column(
                        children: [
                          _buildPharmaTopHeader(cardBg, primary),
                          if (_isSyncing)
                            const LinearProgressIndicator(minHeight: 2.5, color: primary),
                          if (_urgentBannerText.isNotEmpty)
                            Container(
                              width: double.infinity,
                              margin: const EdgeInsets.fromLTRB(16, 6, 16, 2),
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                              decoration: BoxDecoration(
                                color: Colors.red.shade700,
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: Row(
                                children: [
                                  const Icon(Icons.campaign_rounded, color: Colors.white, size: 20),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      _urgentBannerText,
                                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12.5),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          Expanded(
                            child: _buildSelectedTabContent(cardBg, primary, isDark),
                          ),
                        ],
                      ),

                      // الشريط الجانبي العائم (نموذج مقبض اليوتيوب) للأدوات الخمس
                      _buildYouTubeStyleFloatingEdgeDock(cardBg, primary, isDark),
                    ],
                  ),
                ),
                bottomNavigationBar: NavigationBar(
                  selectedIndex: _selectedTabIndex,
                  backgroundColor: isDark ? AppPrefs.darkCardBg : Colors.white,
                  indicatorColor: primary.withOpacity(0.16),
                  onDestinationSelected: (idx) => setState(() => _selectedTabIndex = idx),
                  destinations: [
                    NavigationDestination(
                      icon: const Icon(Icons.home_outlined),
                      selectedIcon: const Icon(Icons.home_rounded, color: primary),
                      label: AppPrefs.tr('الرئيسية', 'Home'),
                    ),
                    NavigationDestination(
                      icon: const Icon(Icons.calendar_month_outlined),
                      selectedIcon: const Icon(Icons.calendar_month_rounded, color: primary),
                      label: AppPrefs.tr('الجدول', 'Schedule'),
                    ),
                    NavigationDestination(
                      icon: const Icon(Icons.push_pin_outlined),
                      selectedIcon: const Icon(Icons.push_pin_rounded, color: primary),
                      label: AppPrefs.tr('التكاليف', 'Tasks'),
                    ),
                    NavigationDestination(
                      icon: const Icon(Icons.chat_bubble_outline_rounded),
                      selectedIcon: const Icon(Icons.chat_bubble_rounded, color: primary),
                      label: AppPrefs.tr('الدردشة', 'Chat'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  /// الترويسة الصيدلانية المطابقة لتصميم v1.4.0
  Widget _buildPharmaTopHeader(Color cardBg, Color primary) {
    final firstName = _studentName.split(' ').first;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
      child: Column(
        children: [
          Row(
            children: [
              // التحية واسم الطالب يميناً
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _greetingText(),
                      style: TextStyle(fontSize: 12.5, color: primary, fontWeight: FontWeight.w600),
                    ),
                    Text(
                      firstName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
                    ),
                  ],
                ),
              ),
              // شعار الترويسة في المنتصف
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: primary.withOpacity(0.12),
                  shape: BoxShape.circle,
                ),
                child: _headerLogoUrl.isNotEmpty
                    ? ClipOval(
                        child: Image.network(
                          _headerLogoUrl,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => Icon(Icons.medication_liquid_rounded, color: primary, size: 26),
                        ),
                      )
                    : Icon(Icons.medication_liquid_rounded, color: primary, size: 26),
              ),
              // شارة التاريخ أو المناسبة يساراً
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: cardBg,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: primary.withOpacity(0.2)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.calendar_today_rounded, size: 13, color: primary),
                        const SizedBox(width: 5),
                        Flexible(
                          child: Text(
                            _arabicDateBadge(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          // صف الأزرار الدائرية السريعة (رادار التحضير، التحديث، لوحة الإدارة للمشرفين، الإشعارات، القائمة)
          Row(
            children: [
              _circleActionBtn(
                cardBg: cardBg,
                icon: Icons.radar_rounded,
                color: primary,
                tooltip: 'أداة التحضير الموحدة',
                onTap: widget.onOpenUnifiedAttendance,
              ),
              const SizedBox(width: 8),
              _circleActionBtn(
                cardBg: cardBg,
                icon: Icons.sync_rounded,
                color: primary,
                tooltip: 'مزامنة البيانات',
                onTap: _syncCloudDataSilently,
              ),
              if (_isAdmin || _isVipAdmin) ...[
                const SizedBox(width: 8),
                _circleActionBtn(
                  cardBg: cardBg,
                  icon: Icons.admin_panel_settings_rounded,
                  color: Colors.amber.shade800,
                  tooltip: 'بوابة الإدارة',
                  onTap: widget.onOpenAdminPanel,
                ),
              ],
              const Spacer(),
              _circleActionBtn(
                cardBg: cardBg,
                icon: Icons.notifications_none_rounded,
                color: primary,
                tooltip: 'الإشعارات',
                onTap: () => _showNotificationsSheet(cardBg, primary),
              ),
              const SizedBox(width: 8),
              _circleActionBtn(
                cardBg: cardBg,
                icon: Icons.settings_rounded,
                color: primary,
                tooltip: 'إعدادات التطبيق',
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => SettingsScreen(onSyncNow: _syncCloudDataSilently),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _circleActionBtn({
    required Color cardBg,
    required IconData icon,
    required Color color,
    required String tooltip,
    required VoidCallback onTap,
  }) {
    return Material(
      color: cardBg,
      shape: const CircleBorder(),
      elevation: 1,
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: Tooltip(
          message: tooltip,
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Icon(icon, color: color, size: 21),
          ),
        ),
      ),
    );
  }

  /// القائمة الجانبية المختصرة: بدون بطاقة الطالب وبدون مبدّل اللغة، تبدأ بـ "إعدادات التطبيق"
  Widget _buildCleanNavigationDrawer(Color cardBg, Color primary) {
    return Drawer(
      backgroundColor: cardBg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.horizontal(left: Radius.circular(26)),
      ),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 8),
              // الخيار الأول والمباشر: إعدادات التطبيق
              Container(
                decoration: BoxDecoration(
                  color: primary.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: primary.withOpacity(0.25)),
                ),
                child: ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  leading: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: primary,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(Icons.settings_rounded, color: Colors.white),
                  ),
                  title: Text(
                    AppPrefs.tr('إعدادات التطبيق', 'App Settings'),
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                  ),
                  subtitle: Text(
                    AppPrefs.tr('المظهر، الخطوط، الأصوات، القفل، والتحديث', 'Theme, fonts, sounds, lock & update'),
                    style: const TextStyle(fontSize: 11.5),
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () {
                    Navigator.pop(context);
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => SettingsScreen(onSyncNow: _syncCloudDataSilently),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 14),
              ListTile(
                leading: Icon(Icons.inventory_2_rounded, color: primary),
                title: const Text('أرشيف المستويات الدراسية', style: TextStyle(fontWeight: FontWeight.bold)),
                subtitle: const Text('تصفح وحفظ أرشيف المواد أوفلاين'),
                onTap: () {
                  Navigator.pop(context);
                  _showLevelArchiveSheet(cardBg, primary);
                },
              ),
              const Spacer(),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.exit_to_app_rounded, color: Colors.redAccent),
                title: const Text('إغلاق التطبيق', style: TextStyle(color: Colors.redAccent, fontWeight: FontWeight.bold)),
                onTap: () {
                  Navigator.pop(context);
                  _onWillPopExit();
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// الشريط الجانبي العائم (نموذج مقبض اليوتيوب) للأدوات الخمس
  Widget _buildYouTubeStyleFloatingEdgeDock(Color cardBg, Color primary, bool isDark) {
    final tools = [
      {
        'icon': Icons.medical_services_rounded,
        'color': const Color(0xFF00897B),
        'title': 'حقيبة صيدلي صناع الدواء',
        'onTap': () => _openPharmacistBagSheet(cardBg, primary),
      },
      {
        'icon': Icons.auto_stories_rounded,
        'color': const Color(0xFFF59E0B),
        'title': 'حقيبة المراجعة ليلة الامتحان',
        'onTap': () => _openExamNightBagSheet(cardBg, primary),
      },
      {
        'icon': Icons.calculate_rounded,
        'color': const Color(0xFF1E88E5),
        'title': 'حاسبة المعدل التراكمي (GPA)',
        'onTap': () => Navigator.push(context, MaterialPageRoute(builder: (_) => const GpaScreen())),
      },
      {
        'icon': Icons.contact_phone_rounded,
        'color': const Color(0xFF8E24AA),
        'title': 'دليل الطلاب والروابط المهمة',
        'onTap': () => Navigator.push(context, MaterialPageRoute(builder: (_) => const DirectoryScreen())),
      },
      {
        'icon': Icons.support_agent_rounded,
        'color': const Color(0xFF43A047),
        'title': 'الدعم والأجهزة',
        'onTap': () => _openSupportAndDevicesSheet(cardBg, primary),
      },
    ];

    return Positioned(
      left: 0,
      top: MediaQuery.of(context).size.height * 0.24,
      child: GestureDetector(
        onHorizontalDragEnd: (details) {
          if ((details.primaryVelocity ?? 0) > 120) {
            setState(() => _isSideDockExpanded = true);
          } else if ((details.primaryVelocity ?? 0) < -120) {
            setState(() => _isSideDockExpanded = false);
          }
        },
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            // مقبض الحافة الشبيه بمقبض اليوتيوب
            GestureDetector(
              onTap: () => setState(() => _isSideDockExpanded = !_isSideDockExpanded),
              child: Container(
                width: 24,
                height: 64,
                decoration: BoxDecoration(
                  color: (isDark ? const Color(0xFF1E293B) : Colors.white).withOpacity(0.92),
                  borderRadius: const BorderRadius.horizontal(right: Radius.circular(14)),
                  boxShadow: [
                    BoxShadow(color: Colors.black.withOpacity(0.15), blurRadius: 8),
                  ],
                  border: Border.all(color: primary.withOpacity(0.3)),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      _isSideDockExpanded ? Icons.chevron_left_rounded : Icons.chevron_right_rounded,
                      color: primary,
                      size: 20,
                    ),
                    const SizedBox(height: 2),
                    Container(
                      width: 4,
                      height: 4,
                      decoration: BoxDecoration(color: primary.withOpacity(0.6), shape: BoxShape.circle),
                    ),
                  ],
                ),
              ),
            ),

            // الشريط المنبثق للأدوات الخمس
            AnimatedContainer(
              duration: const Duration(milliseconds: 240),
              curve: Curves.easeOutCubic,
              width: _isSideDockExpanded ? 235 : 0,
              clipBehavior: Clip.hardEdge,
              decoration: BoxDecoration(
                color: cardBg.withOpacity(0.97),
                borderRadius: const BorderRadius.horizontal(right: Radius.circular(20)),
                boxShadow: _isSideDockExpanded
                    ? [BoxShadow(color: Colors.black.withOpacity(0.18), blurRadius: 14, offset: const Offset(2, 4))]
                    : [],
                border: _isSideDockExpanded ? Border.all(color: primary.withOpacity(0.25)) : null,
              ),
              child: _isSideDockExpanded
                  ? Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: tools.map((t) {
                          return InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: () {
                              setState(() => _isSideDockExpanded = false);
                              (t['onTap'] as VoidCallback)();
                            },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                              child: Row(
                                children: [
                                  Container(
                                    width: 34,
                                    height: 34,
                                    decoration: BoxDecoration(
                                      color: (t['color'] as Color).withOpacity(0.15),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Icon(t['icon'] as IconData, color: t['color'] as Color, size: 19),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      t['title'] as String,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSelectedTabContent(Color cardBg, Color primary, bool isDark) {
    switch (_selectedTabIndex) {
      case 0:
        return _buildMainDashboardTab(cardBg, primary, isDark);
      case 1:
        return _buildScheduleTab(cardBg, primary);
      case 2:
        return _buildAssignmentsTab(cardBg, primary);
      case 3:
      default:
        return _buildChatAndAssistantTab(cardBg, primary);
    }
  }

  /// التبويب الأول: الرئيسية (بحث + بطاقة التصويت/الإعلان + الجدول وسجل حضوري + المواد الدراسية)
  Widget _buildMainDashboardTab(Color cardBg, Color primary, bool isDark) {
    final orderedSubjects = AppPrefs.applySubjectOrder(_subjects);
    final filteredSubjects = orderedSubjects.where((s) {
      if (_searchQuery.isEmpty) return true;
      final name = AppLocalizer.localizeSubjectName(s).toLowerCase();
      return name.contains(_searchQuery.toLowerCase());
    }).toList();

    final activeAnnouncements = _announcements.where((a) {
      final id = (a['id'] ?? a['title']).toString();
      return !_dismissedAnnouncementIds.contains(id);
    }).toList();

    return RefreshIndicator(
      onRefresh: _syncCloudDataSilently,
      color: primary,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          // شريط البحث
          Container(
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: BorderRadius.circular(18),
              boxShadow: [
                BoxShadow(color: Colors.black.withOpacity(0.03), blurRadius: 8, offset: const Offset(0, 2)),
              ],
            ),
            child: TextField(
              onChanged: (v) => setState(() => _searchQuery = v.trim()),
              decoration: InputDecoration(
                hintText: AppPrefs.tr('بحث في المواد والمحاضرات...', 'Search subjects...'),
                prefixIcon: const Icon(Icons.search_rounded, color: Colors.grey),
                border: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              ),
            ),
          ),

          // بطاقة التصويت / الإعلان التفاعلي
          if (AppPrefs.showAnnouncements && activeAnnouncements.isNotEmpty) ...[
            const SizedBox(height: 14),
            _buildPollOrAnnouncementCard(activeAnnouncements.first, primary),
          ],

          // البطاقتان المزدوجتان (الجدول + سجل حضوري)
          if (AppPrefs.showQuickCards) ...[
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: _quickSummaryCard(
                    cardBg: cardBg,
                    icon: Icons.event_note_rounded,
                    iconColor: primary,
                    title: '${AppPrefs.tr('الجدول', 'Schedule')} (${_schedules.length})',
                    subtitle: AppPrefs.tr('المحاضرات والقاعات', 'Lectures & halls'),
                    onTap: () => setState(() => _selectedTabIndex = 1),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _quickSummaryCard(
                    cardBg: cardBg,
                    icon: Icons.fact_check_rounded,
                    iconColor: Colors.green.shade600,
                    title: '${AppPrefs.tr('سجل حضوري', 'My Attendance')} (${_myAttendance.length})',
                    subtitle: AppPrefs.tr('اضغط لعرض التفاصيل', 'Tap for details'),
                    onTap: () => _showMyAttendanceDetailsSheet(cardBg, primary),
                  ),
                ),
              ],
            ),
          ],

          const SizedBox(height: 18),
          // رأس قسم المواد الدراسية + زر التبديل بين القائمة والشبكة
          Row(
            children: [
              Text(
                AppPrefs.tr('المواد الدراسية', 'Academic Subjects'),
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
              ),
              const Spacer(),
              IconButton(
                tooltip: AppPrefs.tr('أرشيف المستويات الدراسية', 'Levels Archive'),
                icon: Icon(Icons.inventory_2_rounded, color: primary),
                onPressed: () => _showLevelArchiveSheet(cardBg, primary),
              ),
              IconButton(
                tooltip: AppPrefs.tr('تبديل طريقة العرض', 'Toggle Layout'),
                icon: Icon(
                  AppPrefs.subjectsGrid ? Icons.view_list_rounded : Icons.grid_view_rounded,
                  color: primary,
                ),
                onPressed: () => AppPrefs.setSubjectsGrid(!AppPrefs.subjectsGrid),
              ),
            ],
          ),
          const SizedBox(height: 8),

          if (filteredSubjects.isEmpty)
            Container(
              padding: const EdgeInsets.all(28),
              decoration: BoxDecoration(
                color: cardBg,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Column(
                children: [
                  Icon(Icons.menu_book_rounded, size: 46, color: primary.withOpacity(0.5)),
                  const SizedBox(height: 10),
                  const Text(
                    'لا توجد مواد دراسية مضافة لهذا الشطر حالياً.\nاضغط على زر التحديث بالأعلى للمزامنة.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.grey, height: 1.5),
                  ),
                ],
              ),
            )
          else if (AppPrefs.subjectsGrid)
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                crossAxisSpacing: 12,
                mainAxisSpacing: 12,
                childAspectRatio: 1.25,
              ),
              itemCount: filteredSubjects.length,
              itemBuilder: (_, idx) => _buildSubjectCard(filteredSubjects[idx], cardBg, primary, isGrid: true),
            )
          else
            ...filteredSubjects.map((sub) => _buildSubjectCard(sub, cardBg, primary, isGrid: false)),
        ],
      ),
    );
  }

  Widget _buildPollOrAnnouncementCard(Map<String, dynamic> ann, Color primary) {
    final annId = (ann['id'] ?? ann['title']).toString();
    final title = (ann['title'] ?? 'إعلان الدفعة').toString();
    final body = (ann['description'] ?? ann['body'] ?? '').toString();
    final rawOpts = (ann['poll_options'] ?? '').toString().trim();
    final options = rawOpts.isNotEmpty
        ? rawOpts.split('\n').map((e) => e.trim()).where((e) => e.isNotEmpty).toList()
        : <String>[];

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: [Color(0xFF0A2E2A), Color(0xFF0F4C45)],
        ),
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(color: primary.withOpacity(0.22), blurRadius: 12, offset: const Offset(0, 4)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: Colors.tealAccent.withOpacity(0.18),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(Icons.poll_rounded, color: Colors.tealAccent, size: 18),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15),
                ),
              ),
              InkWell(
                onTap: () => setState(() => _dismissedAnnouncementIds.add(annId)),
                child: const CircleAvatar(
                  radius: 14,
                  backgroundColor: Colors.black26,
                  child: Icon(Icons.close_rounded, color: Colors.white70, size: 16),
                ),
              ),
            ],
          ),
          if (body.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(body, style: const TextStyle(color: Colors.white70, fontSize: 13)),
          ],
          if (options.isNotEmpty) ...[
            const SizedBox(height: 12),
            ...List.generate(options.length, (i) {
              final chosen = _userVotes[annId] == i;
              return GestureDetector(
                onTap: () => setState(() => _userVotes[annId] = i),
                child: Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: chosen ? Colors.tealAccent.withOpacity(0.22) : Colors.white.withOpacity(0.08),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: chosen ? Colors.tealAccent : Colors.white24,
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        chosen ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
                        color: chosen ? Colors.tealAccent : Colors.white70,
                        size: 18,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          options[i],
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
                        ),
                      ),
                      if (chosen)
                        const Text('تم التصويت ✓', style: TextStyle(color: Colors.tealAccent, fontSize: 11, fontWeight: FontWeight.bold)),
                    ],
                  ),
                ),
              );
            }),
          ],
        ],
      ),
    );
  }

  Widget _quickSummaryCard({
    required Color cardBg,
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(20),
          boxShadow: [
            BoxShadow(color: Colors.black.withOpacity(0.03), blurRadius: 8, offset: const Offset(0, 2)),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: iconColor.withOpacity(0.14),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: iconColor, size: 22),
            ),
            const SizedBox(height: 12),
            Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14.5)),
            const SizedBox(height: 2),
            Text(subtitle, style: const TextStyle(fontSize: 11.5, color: Colors.grey)),
          ],
        ),
      ),
    );
  }

  Widget _buildSubjectCard(Map<String, dynamic> sub, Color cardBg, Color primary, {required bool isGrid}) {
    final name = AppLocalizer.localizeSubjectName(sub);
    final desc = (sub['description'] ?? 'ابدأ الآن').toString();
    final vis = AppPrefs.subjectVisuals(name);

    return Card(
      color: cardBg,
      margin: isGrid ? EdgeInsets.zero : const EdgeInsets.only(bottom: 10),
      elevation: 0.8,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => SubjectScreen(subject: sub, defaultColor: vis.color),
            ),
          );
        },
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: isGrid
              ? Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: vis.color.withOpacity(0.12),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Icon(vis.icon, color: vis.color, size: 26),
                    ),
                    const SizedBox(height: 8),
                    Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                    Text(desc, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: Colors.grey)),
                  ],
                )
              : Row(
                  children: [
                    Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: vis.color.withOpacity(0.12),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Icon(vis.icon, color: vis.color, size: 24),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(name, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15.5)),
                          const SizedBox(height: 2),
                          Text(desc, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: Colors.grey)),
                        ],
                      ),
                    ),
                    const Icon(Icons.chevron_right_rounded, color: Colors.grey),
                  ],
                ),
        ),
      ),
    );
  }

  /// التبويب الثاني: الجدول الأسبوعي (مع تمييز مجموعة العملي الخاصة بالطالب)
  Widget _buildScheduleTab(Color cardBg, Color primary) {
    final currentDay = _weekDays[_selectedScheduleDayIndex];
    final dayLectures = _schedules.where((s) {
      final d = (s['day_name'] ?? s['day'] ?? '').toString().trim();
      return d == currentDay;
    }).toList();

    return Column(
      children: [
        SizedBox(
          height: 46,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: _weekDays.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (_, idx) {
              final sel = _selectedScheduleDayIndex == idx;
              return ChoiceChip(
                label: Text(
                  _weekDays[idx],
                  style: TextStyle(fontWeight: FontWeight.bold, color: sel ? Colors.white : null),
                ),
                selected: sel,
                selectedColor: primary,
                onSelected: (_) => setState(() => _selectedScheduleDayIndex = idx),
              );
            },
          ),
        ),
        const SizedBox(height: 10),
        Expanded(
          child: dayLectures.isEmpty
              ? Center(
                  child: Text(
                    'لا توجد محاضرات مجدولة ليوم $currentDay',
                    style: const TextStyle(color: Colors.grey, fontSize: 14),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount: dayLectures.length,
                  itemBuilder: (_, i) {
                    final lec = dayLectures[i];
                    final slot = (lec['slot_label'] ?? lec['group_code'] ?? '').toString();
                    final isMyGroup = slot.contains(_practicalGroup);
                    return Card(
                      color: cardBg,
                      margin: const EdgeInsets.only(bottom: 10),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(18),
                        side: isMyGroup ? BorderSide(color: primary, width: 1.5) : BorderSide.none,
                      ),
                      child: ListTile(
                        leading: CircleAvatar(
                          backgroundColor: primary.withOpacity(0.14),
                          child: Icon(Icons.schedule_rounded, color: primary),
                        ),
                        title: Text(
                          (lec['subject_name'] ?? 'محاضرة').toString(),
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        subtitle: Text(
                          '${lec['time_range'] ?? ''} • القاعة: ${lec['hall'] ?? '---'} • د. ${lec['doctor_name'] ?? '---'}',
                          style: const TextStyle(fontSize: 12),
                        ),
                        trailing: slot.isNotEmpty
                            ? Chip(
                                label: Text(slot, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                                backgroundColor: primary.withOpacity(0.12),
                              )
                            : null,
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  /// التبويب الثالث: التكاليف والواجبات
  Widget _buildAssignmentsTab(Color cardBg, Color primary) {
    if (_assignments.isEmpty) {
      return const Center(
        child: Text('لا توجد تكاليف أو واجبات نشطة حالياً ✓', style: TextStyle(color: Colors.grey, fontSize: 14.5)),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: _assignments.length,
      itemBuilder: (_, idx) {
        final item = _assignments[idx];
        return Card(
          color: cardBg,
          margin: const EdgeInsets.only(bottom: 12),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Chip(
                      label: Text((item['subject_name'] ?? 'مادة').toString(), style: TextStyle(color: primary, fontWeight: FontWeight.bold, fontSize: 11.5)),
                      backgroundColor: primary.withOpacity(0.12),
                    ),
                    Text('التسليم: ${item['due_date'] ?? '---'}', style: const TextStyle(fontSize: 12, color: Colors.redAccent, fontWeight: FontWeight.bold)),
                  ],
                ),
                const SizedBox(height: 8),
                Text((item['title'] ?? '').toString(), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15.5)),
                const SizedBox(height: 4),
                Text((item['details'] ?? '').toString(), style: const TextStyle(fontSize: 13, color: Colors.grey)),
              ],
            ),
          ),
        );
      },
    );
  }

  /// التبويب الرابع: دردشة الدفعة والمساعد الذكي
  Widget _buildChatAndAssistantTab(Color cardBg, Color primary) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: primary,
                side: BorderSide(color: primary),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              icon: const Icon(Icons.support_agent_rounded),
              label: const Text('إرسال استفسار خاص للمساعد الذكي وإدارة الشطر', style: TextStyle(fontWeight: FontWeight.bold)),
              onPressed: () => _openSupportAndDevicesSheet(cardBg, primary),
            ),
          ),
        ),
        Expanded(
          child: _chatMessages.isEmpty
              ? const Center(child: Text('ابدأ النقاش مع زملائك في دفعة 39 (صناع الدواء)', style: TextStyle(color: Colors.grey)))
              : ListView.builder(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  itemCount: _chatMessages.length,
                  itemBuilder: (_, idx) {
                    final msg = _chatMessages[idx];
                    final isMe = (msg['student_id'] ?? '').toString() == _studentId;
                    return Align(
                      alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        decoration: BoxDecoration(
                          color: isMe ? primary : cardBg,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (!isMe)
                              Text(
                                (msg['sender_name'] ?? 'طالب').toString(),
                                style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: primary),
                              ),
                            Text(
                              (msg['message_text'] ?? '').toString(),
                              style: TextStyle(color: isMe ? Colors.white : null, fontSize: 13.5),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
        Container(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
          color: cardBg,
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _chatCtrl,
                  decoration: InputDecoration(
                    hintText: 'اكتب رسالة لدردشة الشطر...',
                    filled: true,
                    fillColor: primary.withOpacity(0.06),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              CircleAvatar(
                backgroundColor: primary,
                child: IconButton(
                  icon: const Icon(Icons.send_rounded, color: Colors.white, size: 19),
                  onPressed: () async {
                    final text = _chatCtrl.text.trim();
                    if (text.isEmpty) return;
                    _chatCtrl.clear();
                    setState(() {
                      _chatMessages.add({
                        'student_id': _studentId,
                        'sender_name': _studentName,
                        'message_text': text,
                        'target_gender': _studentGender,
                      });
                    });
                    try {
                      await Supabase.instance.client.from('public_messages').insert({
                        'student_id': _studentId,
                        'sender_name': _studentName,
                        'message_text': text,
                        'target_gender': _studentGender,
                      });
                    } catch (_) {}
                  },
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// --------------------------------------------------------------------------
  /// النوافذ المنبثقة للأدوات الخمس في الشريط العائم وسجل الحضور
  /// --------------------------------------------------------------------------
  void _showMyAttendanceDetailsSheet(Color cardBg, Color primary) {
    showModalBottomSheet(
      context: context,
      backgroundColor: cardBg,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => Directionality(
        textDirection: TextDirection.rtl,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('سجل حضوري الموثّق (${_myAttendance.length})', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: primary)),
              const SizedBox(height: 12),
              if (_myAttendance.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Text('لم يتم تسجيل حضور في أي محاضرة بعد.'),
                )
              else
                SizedBox(
                  height: 280,
                  child: ListView.builder(
                    itemCount: _myAttendance.length,
                    itemBuilder: (_, i) {
                      final r = _myAttendance[i];
                      return ListTile(
                        leading: const Icon(Icons.verified_rounded, color: Colors.green),
                        title: Text((r['session_code'] ?? '').toString(), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                        subtitle: Text('بواسطة: ${r['recorded_by'] ?? 'المندوب'}'),
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _openPharmacistBagSheet(Color cardBg, Color primary) {
    final weightCtrl = TextEditingController();
    final dosePerKgCtrl = TextEditingController();
    double calculatedDose = 0;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: cardBg,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => Directionality(
          textDirection: TextDirection.rtl,
          child: Padding(
            padding: EdgeInsets.fromLTRB(20, 20, 20, MediaQuery.of(ctx).viewInsets.bottom + 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(Icons.medical_services_rounded, color: primary, size: 26),
                    const SizedBox(width: 10),
                    const Text('حقيبة صيدلي صناع الدواء (الحاسبات السريرية)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15.5)),
                  ],
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: weightCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'وزن المريض (كجم - kg)', border: OutlineInputBorder()),
                  onChanged: (_) {
                    final w = double.tryParse(weightCtrl.text) ?? 0;
                    final d = double.tryParse(dosePerKgCtrl.text) ?? 0;
                    setSheet(() => calculatedDose = w * d);
                  },
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: dosePerKgCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'الجرعة القياسية (mg/kg)', border: OutlineInputBorder()),
                  onChanged: (_) {
                    final w = double.tryParse(weightCtrl.text) ?? 0;
                    final d = double.tryParse(dosePerKgCtrl.text) ?? 0;
                    setSheet(() => calculatedDose = w * d);
                  },
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(color: primary.withOpacity(0.12), borderRadius: BorderRadius.circular(14)),
                  child: Text(
                    'الجرعة المحسوبة: ${calculatedDose.toStringAsFixed(2)} mg',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: primary),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _openExamNightBagSheet(Color cardBg, Color primary) {
    showModalBottomSheet(
      context: context,
      backgroundColor: cardBg,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => Directionality(
        textDirection: TextDirection.rtl,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.auto_stories_rounded, color: Colors.amber, size: 26),
                  const SizedBox(width: 10),
                  Text('حقيبة المراجعة ليلة الامتحان (${_referenceCards.length})', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                ],
              ),
              const SizedBox(height: 12),
              if (_referenceCards.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(20),
                  child: Text('لا توجد بطاقات مرجع سريع مضافة حالياً. ستعمل البطاقات هنا أوفلاين 100% بمجرد إضافتها.'),
                )
              else
                SizedBox(
                  height: 300,
                  child: ListView.builder(
                    itemCount: _referenceCards.length,
                    itemBuilder: (_, i) {
                      final card = _referenceCards[i];
                      return Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        child: ListTile(
                          title: Text((card['title'] ?? '').toString(), style: const TextStyle(fontWeight: FontWeight.bold)),
                          subtitle: Text((card['content'] ?? '').toString()),
                        ),
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _openSupportAndDevicesSheet(Color cardBg, Color primary) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: cardBg,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: Padding(
          padding: EdgeInsets.fromLTRB(20, 20, 20, MediaQuery.of(ctx).viewInsets.bottom + 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(Icons.support_agent_rounded, color: primary, size: 26),
                  const SizedBox(width: 10),
                  const Text('الدعم والمساعد الذكي للدفعة', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _assistantInquiryCtrl,
                maxLines: 3,
                decoration: const InputDecoration(
                  hintText: 'اكتب استفسارك أو طلبك وسيرد عليك مشرفو الشطر أو الإدارة...',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(backgroundColor: primary, foregroundColor: Colors.white),
                icon: const Icon(Icons.send_rounded),
                label: const Text('إرسال الاستفسار'),
                onPressed: () async {
                  final q = _assistantInquiryCtrl.text.trim();
                  if (q.isEmpty) return;
                  _assistantInquiryCtrl.clear();
                  Navigator.pop(ctx);
                  try {
                    await Supabase.instance.client.from('assistant_inquiries').insert({
                      'student_id': _studentId,
                      'student_name': _studentName,
                      'gender': _studentGender,
                      'question_text': q,
                      'status': 'pending',
                    });
                  } catch (_) {}
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('✅ تم إرسال استفسارك إلى الإدارة بنجاح.'), backgroundColor: Colors.green),
                    );
                  }
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showNotificationsSheet(Color cardBg, Color primary) {
    showModalBottomSheet(
      context: context,
      backgroundColor: cardBg,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => Directionality(
        textDirection: TextDirection.rtl,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('إشعارات الدفعة (${_announcements.length})', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: primary)),
              const SizedBox(height: 12),
              if (_announcements.isEmpty)
                const Padding(padding: EdgeInsets.all(20), child: Text('لا توجد إشعارات جديدة.'))
              else
                SizedBox(
                  height: 240,
                  child: ListView.builder(
                    itemCount: _announcements.length,
                    itemBuilder: (_, i) {
                      final a = _announcements[i];
                      return ListTile(
                        leading: Icon(Icons.notifications_active_rounded, color: primary),
                        title: Text((a['title'] ?? '').toString(), style: const TextStyle(fontWeight: FontWeight.bold)),
                        subtitle: Text((a['description'] ?? a['body'] ?? '').toString()),
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _showLevelArchiveSheet(Color cardBg, Color primary) {
    showModalBottomSheet(
      context: context,
      backgroundColor: cardBg,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('أرشفة المستوى الدراسي (${AppPrefs.activeLevelLabel})', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: primary)),
              const SizedBox(height: 10),
              const Text('احفظ نسخة كاملة من مواد المستوى الحالي لتبقى متاحة أوفلاين في جميع الأعوام القادمة.'),
              const SizedBox(height: 14),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(backgroundColor: primary, foregroundColor: Colors.white),
                icon: const Icon(Icons.archive_rounded),
                label: const Text('حفظ وأرشفة المستوى الحالي الآن'),
                onPressed: () async {
                  await LevelArchiveManager.exportFullLevelArchive(
                    levelNumber: 1,
                    subjects: _subjects,
                    materialsBySubject: {},
                    questionsBySubject: {},
                    referencesBySubject: {},
                  );
                  if (ctx.mounted) Navigator.pop(ctx);
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('✅ تم حفظ أرشيف المستوى على هاتفك بنجاح.'), backgroundColor: Colors.green),
                    );
                  }
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}
