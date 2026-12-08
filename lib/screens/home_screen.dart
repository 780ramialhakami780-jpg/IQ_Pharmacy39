import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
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
      return (subject['name'] ??
              subject['title'] ??
              AppPrefs.tr('مادة دراسية', 'Academic Subject'))
          .toString();
    }
    return subject?.toString() ??
        AppPrefs.tr('مادة دراسية', 'Academic Subject');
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

  List<String> get _weekDays => [
        AppPrefs.tr('السبت', 'Saturday'),
        AppPrefs.tr('الأحد', 'Sunday'),
        AppPrefs.tr('الاثنين', 'Monday'),
        AppPrefs.tr('الثلاثاء', 'Tuesday'),
        AppPrefs.tr('الأربعاء', 'Wednesday'),
        AppPrefs.tr('الخميس', 'Thursday'),
      ];

  static const List<String> _arabicWeekDaysRaw = [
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
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _syncCloudDataSilently();
    }
  }

  bool _matchesGender(Map<String, dynamic> item) {
    final target =
        (item['target_gender'] ?? 'all').toString().trim().toLowerCase();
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
    await NotificationService.instance.syncScheduleOfflineAlarms(_schedules);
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

        String matchedOccasion = '';
        final rawCal = settingsMap['calendar_events'] ?? '[]';
        try {
          final calList = jsonDecode(rawCal) as List<dynamic>;
          final now = DateTime.now();
          final today1 =
              '${now.day.toString().padLeft(2, '0')}-${now.month.toString().padLeft(2, '0')}-${now.year}';
          final today2 =
              '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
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

      try {
        final subRows = await client.from('subjects').select().order('id');
        final filtered = subRows
            .map((e) => Map<String, dynamic>.from(e))
            .where(_matchesGender)
            .toList();
        await prefs.setString(
            'cache_subjects_$_studentGender', jsonEncode(filtered));
        if (mounted) setState(() => _subjects = filtered);
      } catch (_) {}

      try {
        final annRows = await client
            .from('announcements')
            .select()
            .order('id', ascending: false);
        final filtered = annRows
            .map((e) => Map<String, dynamic>.from(e))
            .where(_matchesGender)
            .toList();
        await prefs.setString(
            'cache_announcements_$_studentGender', jsonEncode(filtered));
        if (mounted) setState(() => _announcements = filtered);
      } catch (_) {}

      try {
        final schRows = await client.from('schedules').select().order('id');
        final filtered = schRows
            .map((e) => Map<String, dynamic>.from(e))
            .where(_matchesGender)
            .toList();
        await prefs.setString(
            'cache_schedules_$_studentGender', jsonEncode(filtered));
        if (mounted) setState(() => _schedules = filtered);
        await NotificationService.instance.syncScheduleOfflineAlarms(filtered);
      } catch (_) {}

      try {
        final assRows = await client
            .from('assignments')
            .select()
            .order('id', ascending: false);
        final filtered = assRows
            .map((e) => Map<String, dynamic>.from(e))
            .where(_matchesGender)
            .toList();
        await prefs.setString(
            'cache_assignments_$_studentGender', jsonEncode(filtered));
        if (mounted) setState(() => _assignments = filtered);
      } catch (_) {}

      try {
        final refRows = await client
            .from('reference_cards')
            .select()
            .order('id', ascending: false);
        final filtered = refRows
            .map((e) => Map<String, dynamic>.from(e))
            .where(_matchesGender)
            .toList();
        await prefs.setString(
            'cache_ref_cards_$_studentGender', jsonEncode(filtered));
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
        await prefs.setString(
            'cache_chat_$_studentGender', jsonEncode(filtered));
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

  String _dateBadge() {
    if (_todayCalendarOccasion.isNotEmpty) {
      return '🎉 $_todayCalendarOccasion';
    }
    final days = AppPrefs.isEnglish
        ? ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun']
        : [
            'الإثنين',
            'الثلاثاء',
            'الأربعاء',
            'الخميس',
            'الجمعة',
            'السبت',
            'الأحد'
          ];
    final months = AppPrefs.isEnglish
        ? [
            'Jan',
            'Feb',
            'Mar',
            'Apr',
            'May',
            'Jun',
            'Jul',
            'Aug',
            'Sep',
            'Oct',
            'Nov',
            'Dec'
          ]
        : [
            'يناير',
            'فبراير',
            'مارس',
            'أبريل',
            'مايو',
            'يونيو',
            'يوليو',
            'أغسطس',
            'سبتمبر',
            'أكتوبر',
            'نوفمبر',
            'ديسمبر'
          ];
    final now = DateTime.now();
    return '${days[now.weekday - 1]}، ${now.day} ${months[now.month - 1]}';
  }

  Future<bool> _onWillPopExit() async {
    final shouldExit = await showModalBottomSheet<bool>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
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
                  const Icon(Icons.exit_to_app_rounded, color: Colors.red),
                  const SizedBox(width: 8),
                  Text(AppPrefs.tr('تأكيد الخروج', 'Confirm Exit'),
                      style: const TextStyle(
                          fontSize: 18, fontWeight: FontWeight.bold)),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                AppPrefs.tr(
                  'هل تريد إغلاق تطبيق صناع الدواء الآن؟ سيتم حفظ كافة بياناتك المحلية بأمان.',
                  'Do you want to close Sonaa Al-Dawa now? All your offline data is safely saved.',
                ),
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14)),
                      ),
                      child: Text(AppPrefs.tr('البقاء', 'Stay')),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.red,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14)),
                      ),
                      child: Text(AppPrefs.tr('خروج نهائي', 'Exit App')),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );

    if (shouldExit == true) {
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
            textDirection: AppPrefs.textDirection,
            child: AppWallpaperScaffold(
              child: Scaffold(
                backgroundColor: AppPrefs.hasActiveWallpaper
                    ? Colors.transparent
                    : (isDark
                        ? AppPrefs.darkScaffoldBg
                        : AppPrefs.pharmaScaffoldBg),
                body: SafeArea(
                  child: Stack(
                    children: [
                      Column(
                        children: [
                          _buildPharmaTopHeader(cardBg, primary),
                          if (_isSyncing)
                            const LinearProgressIndicator(
                                minHeight: 2.5, color: primary),
                          if (_urgentBannerText.isNotEmpty)
                            Container(
                              width: double.infinity,
                              margin: const EdgeInsets.fromLTRB(16, 6, 16, 2),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 14, vertical: 10),
                              decoration: BoxDecoration(
                                color: Colors.red.shade700,
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: Row(
                                children: [
                                  const Icon(Icons.campaign_rounded,
                                      color: Colors.white, size: 20),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      _urgentBannerText,
                                      style: const TextStyle(
                                          color: Colors.white,
                                          fontWeight: FontWeight.bold,
                                          fontSize: 12.5),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          Expanded(
                            child: _buildSelectedTabContent(
                                cardBg, primary, isDark),
                          ),
                        ],
                      ),
                      _buildPhoneEdgeIconsFloatingDock(
                          cardBg, primary, isDark),
                    ],
                  ),
                ),
                bottomNavigationBar: NavigationBarTheme(
                  data: NavigationBarThemeData(
                    height: 62,
                    labelTextStyle: WidgetStateProperty.all(
                      const TextStyle(
                          fontSize: 11.5, fontWeight: FontWeight.bold),
                    ),
                  ),
                  child: NavigationBar(
                    selectedIndex: _selectedTabIndex,
                    backgroundColor: isDark ? AppPrefs.darkCardBg : Colors.white,
                    indicatorColor: primary.withOpacity(0.16),
                    onDestinationSelected: (idx) =>
                        setState(() => _selectedTabIndex = idx),
                    destinations: [
                      NavigationDestination(
                        icon: const Icon(Icons.home_outlined, size: 22),
                        selectedIcon: const Icon(Icons.home_rounded,
                            color: primary, size: 23),
                        label: AppPrefs.tr('الرئيسية', 'Home'),
                      ),
                      NavigationDestination(
                        icon:
                            const Icon(Icons.calendar_month_outlined, size: 22),
                        selectedIcon: const Icon(Icons.calendar_month_rounded,
                            color: primary, size: 23),
                        label: AppPrefs.tr('الجدول', 'Schedule'),
                      ),
                      NavigationDestination(
                        icon: const Icon(Icons.push_pin_outlined, size: 22),
                        selectedIcon: const Icon(Icons.push_pin_rounded,
                            color: primary, size: 23),
                        label: AppPrefs.tr('التكاليف', 'Tasks'),
                      ),
                      NavigationDestination(
                        icon: const Icon(Icons.chat_bubble_outline_rounded,
                            size: 22),
                        selectedIcon: const Icon(Icons.chat_bubble_rounded,
                            color: primary, size: 23),
                        label: AppPrefs.tr('الدردشة', 'Chat'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildPharmaTopHeader(Color cardBg, Color primary) {
    final firstName = _studentName.split(' ').first;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _greetingText(),
                      style: TextStyle(
                          fontSize: 12.5,
                          color: primary,
                          fontWeight: FontWeight.w600),
                    ),
                    Text(
                      firstName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 20, fontWeight: FontWeight.w900),
                    ),
                  ],
                ),
              ),
              SizedBox(
                height: 46,
                width: 56,
                child: _headerLogoUrl.isNotEmpty
                    ? Image.network(
                        _headerLogoUrl,
                        fit: BoxFit.contain,
                        errorBuilder: (_, __, ___) => Icon(
                          Icons.medication_liquid_rounded,
                          color: primary,
                          size: 34,
                        ),
                      )
                    : Image.asset(
                        'icon.png',
                        fit: BoxFit.contain,
                        errorBuilder: (_, __, ___) => Icon(
                          Icons.medication_liquid_rounded,
                          color: primary,
                          size: 34,
                        ),
                      ),
              ),
              Expanded(
                child: Align(
                  alignment: AppPrefs.isEnglish
                      ? Alignment.centerRight
                      : Alignment.centerLeft,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: cardBg,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: primary.withOpacity(0.2)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.calendar_today_rounded,
                            size: 13, color: primary),
                        const SizedBox(width: 5),
                        Flexible(
                          child: Text(
                            _dateBadge(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 11, fontWeight: FontWeight.bold),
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
          Row(
            children: [
              _circleActionBtn(
                cardBg: cardBg,
                icon: Icons.radar_rounded,
                color: primary,
                tooltip: AppPrefs.tr('أداة التحضير الموحدة', 'Attendance Radar'),
                onTap: widget.onOpenUnifiedAttendance,
              ),
              const SizedBox(width: 8),
              _circleActionBtn(
                cardBg: cardBg,
                icon: Icons.sync_rounded,
                color: primary,
                tooltip: AppPrefs.tr('مزامنة البيانات', 'Sync Data'),
                onTap: _syncCloudDataSilently,
              ),
              if (_isAdmin || _isVipAdmin) ...[
                const SizedBox(width: 8),
                _circleActionBtn(
                  cardBg: cardBg,
                  icon: Icons.admin_panel_settings_rounded,
                  color: Colors.amber.shade800,
                  tooltip: AppPrefs.tr('بوابة الإدارة', 'Admin Panel'),
                  onTap: widget.onOpenAdminPanel,
                ),
              ],
              const Spacer(),
              _circleActionBtn(
                cardBg: cardBg,
                icon: Icons.notifications_none_rounded,
                color: primary,
                tooltip: AppPrefs.tr('الإشعارات', 'Notifications'),
                onTap: () => _showNotificationsSheet(cardBg, primary),
              ),
              const SizedBox(width: 8),
              _circleActionBtn(
                cardBg: cardBg,
                icon: Icons.settings_rounded,
                color: primary,
                tooltip: AppPrefs.tr('إعدادات التطبيق', 'App Settings'),
                onTap: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) =>
                          SettingsScreen(onSyncNow: _syncCloudDataSilently),
                    ),
                  );
                },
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

  Widget _buildPhoneEdgeIconsFloatingDock(
      Color cardBg, Color primary, bool isDark) {
    final tools = [
      {
        'icon': Icons.medical_services_rounded,
        'color': const Color(0xFF00897B),
        'tooltip': AppPrefs.tr('حقيبة صيدلي صناع الدواء', 'Pharmacist Bag'),
        'onTap': () => _openPharmacistBagSheet(cardBg, primary),
      },
      {
        'icon': Icons.auto_stories_rounded,
        'color': const Color(0xFFF59E0B),
        'tooltip': AppPrefs.tr('حقيبة المراجعة ليلة الامتحان', 'Exam Night Bag'),
        'onTap': () => _openExamNightBagSheet(cardBg, primary),
      },
      {
        'icon': Icons.calculate_rounded,
        'color': const Color(0xFF1E88E5),
        'tooltip': AppPrefs.tr('حاسبة المعدل التراكمي', 'GPA Calculator'),
        'onTap': () => Navigator.push(
            context, MaterialPageRoute(builder: (_) => const GpaScreen())),
      },
      {
        'icon': Icons.contact_phone_rounded,
        'color': const Color(0xFF8E24AA),
        'tooltip': AppPrefs.tr('دليل الطلاب والروابط', 'Students Directory'),
        'onTap': () => Navigator.push(context,
            MaterialPageRoute(builder: (_) => const DirectoryScreen())),
      },
      {
        'icon': Icons.support_agent_rounded,
        'color': const Color(0xFF43A047),
        'tooltip': AppPrefs.tr('الدعم والأجهزة', 'Support & Devices'),
        'onTap': () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => SupportAndDevicesScreen(
                  studentId: _studentId,
                  studentName: _studentName,
                  studentGender: _studentGender,
                  isAdmin: _isAdmin || _isVipAdmin,
                ),
              ),
            ),
      },
    ];

    return Positioned(
      left: AppPrefs.isEnglish ? null : 0,
      right: AppPrefs.isEnglish ? 0 : null,
      top: MediaQuery.of(context).size.height * 0.24,
      child: GestureDetector(
        onHorizontalDragEnd: (details) {
          final v = details.primaryVelocity ?? 0;
          if (!AppPrefs.isEnglish) {
            if (v > 100) setState(() => _isSideDockExpanded = true);
            if (v < -100) setState(() => _isSideDockExpanded = false);
          } else {
            if (v < -100) setState(() => _isSideDockExpanded = true);
            if (v > 100) setState(() => _isSideDockExpanded = false);
          }
        },
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!AppPrefs.isEnglish) _edgeHandlePill(isDark, primary),
            AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              width: _isSideDockExpanded ? 56 : 0,
              clipBehavior: Clip.hardEdge,
              decoration: BoxDecoration(
                color: cardBg.withOpacity(0.96),
                borderRadius: BorderRadius.horizontal(
                  right: AppPrefs.isEnglish
                      ? Radius.zero
                      : const Radius.circular(20),
                  left: AppPrefs.isEnglish
                      ? const Radius.circular(20)
                      : Radius.zero,
                ),
                boxShadow: _isSideDockExpanded
                    ? [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.16),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        )
                      ]
                    : [],
                border: _isSideDockExpanded
                    ? Border.all(color: primary.withOpacity(0.25))
                    : null,
              ),
              child: _isSideDockExpanded
                  ? Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: tools.map((t) {
                          final color = t['color'] as Color;
                          return Padding(
                            padding: const EdgeInsets.symmetric(vertical: 5),
                            child: Tooltip(
                              message: t['tooltip'] as String,
                              child: InkWell(
                                borderRadius: BorderRadius.circular(14),
                                onTap: () {
                                  setState(() => _isSideDockExpanded = false);
                                  (t['onTap'] as VoidCallback)();
                                },
                                child: Container(
                                  width: 40,
                                  height: 40,
                                  decoration: BoxDecoration(
                                    color: color.withOpacity(0.14),
                                    borderRadius: BorderRadius.circular(13),
                                  ),
                                  child: Icon(
                                    t['icon'] as IconData,
                                    color: color,
                                    size: 21,
                                  ),
                                ),
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
            if (AppPrefs.isEnglish) _edgeHandlePill(isDark, primary),
          ],
        ),
      ),
    );
  }

  Widget _edgeHandlePill(bool isDark, Color primary) {
    return GestureDetector(
      onTap: () => setState(() => _isSideDockExpanded = !_isSideDockExpanded),
      child: Container(
        width: 22,
        height: 62,
        decoration: BoxDecoration(
          color: (isDark ? const Color(0xFF1E293B) : Colors.white)
              .withOpacity(0.92),
          borderRadius: BorderRadius.horizontal(
            right:
                AppPrefs.isEnglish ? Radius.zero : const Radius.circular(14),
            left: AppPrefs.isEnglish ? const Radius.circular(14) : Radius.zero,
          ),
          boxShadow: [
            BoxShadow(color: Colors.black.withOpacity(0.14), blurRadius: 8),
          ],
          border: Border.all(color: primary.withOpacity(0.3)),
        ),
        child: Center(
          child: Container(
            width: 4,
            height: 26,
            decoration: BoxDecoration(
              color: primary.withOpacity(0.75),
              borderRadius: BorderRadius.circular(8),
            ),
          ),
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

  Widget _buildMainDashboardTab(Color cardBg, Color primary, bool isDark) {
    final orderedSubjects = AppPrefs.applySubjectOrder(_subjects);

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
          if (AppPrefs.showAnnouncements && activeAnnouncements.isNotEmpty) ...[
            _buildPollOrAnnouncementCard(activeAnnouncements.first, primary),
            const SizedBox(height: 14),
          ],

          if (AppPrefs.showQuickCards) ...[
            Row(
              children: [
                Expanded(
                  child: _quickSummaryCard(
                    cardBg: cardBg,
                    icon: Icons.event_note_rounded,
                    iconColor: primary,
                    title:
                        '${AppPrefs.tr('الجدول', 'Schedule')} (${_schedules.length})',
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
                    title:
                        '${AppPrefs.tr('سجل حضوري', 'My Attendance')} (${_myAttendance.length})',
                    subtitle: AppPrefs.tr('اضغط لعرض التفاصيل', 'Tap for details'),
                    onTap: () => _showMyAttendanceDetailsSheet(cardBg, primary),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
          ],

          Row(
            children: [
              Expanded(
                child: Text(
                  AppPrefs.tr('المواد الدراسية', 'Academic Subjects'),
                  style: const TextStyle(
                      fontSize: 18, fontWeight: FontWeight.w900),
                ),
              ),
              IconButton(
                tooltip: AppPrefs.tr(
                    'أرشيف المستويات الدراسية', 'Academic Levels Archive'),
                icon: Icon(Icons.inventory_2_rounded, color: primary),
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => LevelsArchiveScreen(
                        currentSubjects: _subjects,
                      ),
                    ),
                  );
                },
              ),
              IconButton(
                tooltip: AppPrefs.tr('تبديل طريقة العرض', 'Toggle View Mode'),
                icon: Icon(
                  AppPrefs.subjectsGrid
                      ? Icons.view_list_rounded
                      : Icons.grid_view_rounded,
                  color: primary,
                ),
                onPressed: () =>
                    AppPrefs.setSubjectsGrid(!AppPrefs.subjectsGrid),
              ),
            ],
          ),
          const SizedBox(height: 8),

          if (orderedSubjects.isEmpty)
            Container(
              padding: const EdgeInsets.all(28),
              decoration: BoxDecoration(
                color: cardBg,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Column(
                children: [
                  Icon(Icons.local_pharmacy_rounded,
                      size: 46, color: primary.withOpacity(0.5)),
                  const SizedBox(height: 10),
                  Text(
                    AppPrefs.tr(
                      'لا توجد مواد دراسية مضافة لهذا الشطر حالياً.\nاضغط على زر التحديث بالأعلى للمزامنة.',
                      'No subjects found for this section yet.\nTap the sync button above to refresh.',
                    ),
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.grey, height: 1.5),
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
              itemCount: orderedSubjects.length,
              itemBuilder: (_, idx) => _buildSubjectCard(
                  orderedSubjects[idx], cardBg, primary,
                  isGrid: true),
            )
          else
            ...orderedSubjects.map((sub) =>
                _buildSubjectCard(sub, cardBg, primary, isGrid: false)),
        ],
      ),
    );
  }

  Widget _buildPollOrAnnouncementCard(Map<String, dynamic> ann, Color primary) {
    final annId = (ann['id'] ?? ann['title']).toString();
    final title = (ann['title'] ?? 'إعلان الدفعة').toString();
    final body = (ann['description'] ?? ann['body'] ?? '').toString();
    final rawOpts = (ann['poll_options'] ?? '').toString().trim();

    List<String> options = [];
    if (rawOpts.isNotEmpty) {
      if (rawOpts.startsWith('[')) {
        try {
          final decoded = jsonDecode(rawOpts) as List<dynamic>;
          options = decoded
              .map((e) => e.toString().trim())
              .where((e) => e.isNotEmpty)
              .toList();
        } catch (_) {
          options = rawOpts
              .replaceAll('[', '')
              .replaceAll(']', '')
              .replaceAll('"', '')
              .split(',')
              .map((e) => e.trim())
              .where((e) => e.isNotEmpty)
              .toList();
        }
      } else {
        options = rawOpts
            .split('\n')
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList();
      }
    }

    final int? chosenIdx = _userVotes[annId];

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
          BoxShadow(
              color: primary.withOpacity(0.22),
              blurRadius: 12,
              offset: const Offset(0, 4)),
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
                child: const Icon(Icons.poll_rounded,
                    color: Colors.tealAccent, size: 18),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 15),
                ),
              ),
              InkWell(
                onTap: () =>
                    setState(() => _dismissedAnnouncementIds.add(annId)),
                child: const CircleAvatar(
                  radius: 14,
                  backgroundColor: Colors.black26,
                  child: Icon(Icons.close_rounded,
                      color: Colors.white70, size: 16),
                ),
              ),
            ],
          ),
          if (body.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(body,
                style: const TextStyle(color: Colors.white70, fontSize: 13)),
          ],
          if (options.isNotEmpty) ...[
            const SizedBox(height: 12),
            ...List.generate(options.length, (i) {
              final chosen = chosenIdx == i;
              final int percent = chosenIdx == null
                  ? 0
                  : chosen
                      ? (options.length == 1 ? 100 : 65)
                      : (35 ~/ (options.length - 1));
              return GestureDetector(
                onTap: () => setState(() => _userVotes[annId] = i),
                child: Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: chosen
                        ? Colors.tealAccent.withOpacity(0.24)
                        : Colors.white.withOpacity(0.08),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: chosen ? Colors.tealAccent : Colors.white24,
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        chosen
                            ? Icons.radio_button_checked_rounded
                            : Icons.radio_button_off_rounded,
                        color: chosen ? Colors.tealAccent : Colors.white70,
                        size: 18,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          options[i],
                          style: const TextStyle(
                              color: Colors.white, fontWeight: FontWeight.w600),
                        ),
                      ),
                      if (chosenIdx != null)
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: chosen
                                ? Colors.tealAccent.withOpacity(0.25)
                                : Colors.white12,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            '$percent%',
                            style: TextStyle(
                              color:
                                  chosen ? Colors.tealAccent : Colors.white70,
                              fontSize: 11.5,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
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
            BoxShadow(
                color: Colors.black.withOpacity(0.03),
                blurRadius: 8,
                offset: const Offset(0, 2)),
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
            Text(title,
                style: const TextStyle(
                    fontWeight: FontWeight.bold, fontSize: 14.5)),
            const SizedBox(height: 2),
            Text(subtitle,
                style: const TextStyle(fontSize: 11.5, color: Colors.grey)),
          ],
        ),
      ),
    );
  }

  Widget _buildSubjectCard(Map<String, dynamic> sub, Color cardBg, Color primary,
      {required bool isGrid}) {
    final name = AppLocalizer.localizeSubjectName(sub);
    final desc =
        (sub['description'] ?? AppPrefs.tr('ابدأ الآن', 'Start now')).toString();
    final visuals = AppPrefs.subjectVisuals(name);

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
              builder: (_) =>
                  SubjectScreen(subject: sub, defaultColor: visuals.color),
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
                        color: visuals.color.withOpacity(0.14),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Icon(visuals.icon, color: visuals.color, size: 26),
                    ),
                    const SizedBox(height: 8),
                    Text(name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 14)),
                    Text(desc,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style:
                            const TextStyle(fontSize: 11, color: Colors.grey)),
                  ],
                )
              : Row(
                  children: [
                    Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: visuals.color.withOpacity(0.14),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Icon(visuals.icon, color: visuals.color, size: 24),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(name,
                              style: const TextStyle(
                                  fontWeight: FontWeight.bold, fontSize: 15.5)),
                          const SizedBox(height: 2),
                          Text(desc,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  fontSize: 12, color: Colors.grey)),
                        ],
                      ),
                    ),
                    Icon(
                      AppPrefs.isEnglish
                          ? Icons.chevron_right_rounded
                          : Icons.chevron_left_rounded,
                      color: Colors.grey,
                    ),
                  ],
                ),
        ),
      ),
    );
  }

  Widget _buildScheduleTab(Color cardBg, Color primary) {
    final currentDayLabel = _weekDays[_selectedScheduleDayIndex];
    final currentDayRawAr = _arabicWeekDaysRaw[_selectedScheduleDayIndex];
    final dayLectures = _schedules.where((s) {
      final d = (s['day_name'] ?? s['day'] ?? '').toString().trim();
      return d == currentDayRawAr || d == currentDayLabel;
    }).toList();

    return Column(
      children: [
        SizedBox(
          height: 40,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: _weekDays.length,
            separatorBuilder: (_, __) => const SizedBox(width: 6),
            itemBuilder: (_, idx) {
              final sel = _selectedScheduleDayIndex == idx;
              return ChoiceChip(
                visualDensity: VisualDensity.compact,
                label: Text(
                  _weekDays[idx],
                  style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: sel ? Colors.white : null),
                ),
                selected: sel,
                selectedColor: primary,
                onSelected: (_) =>
                    setState(() => _selectedScheduleDayIndex = idx),
              );
            },
          ),
        ),
        const SizedBox(height: 10),
        Expanded(
          child: dayLectures.isEmpty
              ? Center(
                  child: Text(
                    AppPrefs.tr(
                      'لا توجد محاضرات مجدولة ليوم $currentDayLabel',
                      'No lectures scheduled for $currentDayLabel',
                    ),
                    style: const TextStyle(color: Colors.grey, fontSize: 14),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount: dayLectures.length,
                  itemBuilder: (_, i) {
                    final lec = dayLectures[i];
                    final slot =
                        (lec['slot_label'] ?? lec['group_code'] ?? '').toString();
                    final isMyGroup = slot.contains(_practicalGroup);
                    return Card(
                      color: cardBg,
                      margin: const EdgeInsets.only(bottom: 10),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(18),
                        side: isMyGroup
                            ? BorderSide(color: primary, width: 1.5)
                            : BorderSide.none,
                      ),
                      child: ListTile(
                        leading: CircleAvatar(
                          backgroundColor: primary.withOpacity(0.14),
                          child: Icon(Icons.schedule_rounded, color: primary),
                        ),
                        title: Text(
                          (lec['subject_name'] ??
                                  AppPrefs.tr('محاضرة', 'Lecture'))
                              .toString(),
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        subtitle: Text(
                          '${lec['time_range'] ?? ''} • ${AppPrefs.tr('القاعة:', 'Hall:')} ${lec['hall'] ?? '---'} • ${AppPrefs.tr('د.', 'Dr.')} ${lec['doctor_name'] ?? '---'}',
                          style: const TextStyle(fontSize: 12),
                        ),
                        trailing: slot.isNotEmpty
                            ? Chip(
                                label: Text(slot,
                                    style: const TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.bold)),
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

  Widget _buildAssignmentsTab(Color cardBg, Color primary) {
    if (_assignments.isEmpty) {
      return Center(
        child: Text(
          AppPrefs.tr(
            'لا توجد تكاليف أو واجبات نشطة حالياً ✓',
            'No active assignments or tasks right now ✓',
          ),
          style: const TextStyle(color: Colors.grey, fontSize: 14.5),
        ),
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
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Chip(
                      label: Text(
                          (item['subject_name'] ??
                                  AppPrefs.tr('مادة', 'Subject'))
                              .toString(),
                          style: TextStyle(
                              color: primary,
                              fontWeight: FontWeight.bold,
                              fontSize: 11.5)),
                      backgroundColor: primary.withOpacity(0.12),
                    ),
                    Text(
                        '${AppPrefs.tr('التسليم:', 'Due:')} ${item['due_date'] ?? '---'}',
                        style: const TextStyle(
                            fontSize: 12,
                            color: Colors.redAccent,
                            fontWeight: FontWeight.bold)),
                  ],
                ),
                const SizedBox(height: 8),
                Text((item['title'] ?? '').toString(),
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 15.5)),
                const SizedBox(height: 4),
                Text((item['details'] ?? '').toString(),
                    style: const TextStyle(fontSize: 13, color: Colors.grey)),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildChatAndAssistantTab(Color cardBg, Color primary) {
    return Column(
      children: [
        Expanded(
          child: _chatMessages.isEmpty
              ? Center(
                  child: Text(
                    AppPrefs.tr(
                      'ابدأ النقاش مع زملائك في دفعة 39 (صناع الدواء)',
                      'Start discussing with your classmates in Batch 39',
                    ),
                    style: const TextStyle(color: Colors.grey),
                  ),
                )
              : ListView.builder(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  itemCount: _chatMessages.length,
                  itemBuilder: (_, idx) {
                    final msg = _chatMessages[idx];
                    final isMe =
                        (msg['student_id'] ?? '').toString() == _studentId;
                    return Align(
                      alignment: isMe
                          ? AlignmentDirectional.centerStart
                          : AlignmentDirectional.centerEnd,
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 10),
                        decoration: BoxDecoration(
                          color: isMe ? primary : cardBg,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (!isMe)
                              Text(
                                (msg['sender_name'] ??
                                        AppPrefs.tr('طالب', 'Student'))
                                    .toString(),
                                style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                    color: primary),
                              ),
                            Text(
                              (msg['message_text'] ?? '').toString(),
                              style: TextStyle(
                                  color: isMe ? Colors.white : null,
                                  fontSize: 13.5),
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
                    hintText: AppPrefs.tr(
                      'اكتب رسالة لدردشة الشطر...',
                      'Write a message to section chat...',
                    ),
                    filled: true,
                    fillColor: primary.withOpacity(0.06),
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(24),
                        borderSide: BorderSide.none),
                    contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 10),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              CircleAvatar(
                backgroundColor: primary,
                child: IconButton(
                  icon: const Icon(Icons.send_rounded,
                      color: Colors.white, size: 19),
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
                      await Supabase.instance.client
                          .from('public_messages')
                          .insert({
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

  void _showMyAttendanceDetailsSheet(Color cardBg, Color primary) {
    showModalBottomSheet(
      context: context,
      backgroundColor: cardBg,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (_) => Directionality(
        textDirection: AppPrefs.textDirection,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '${AppPrefs.tr('سجل حضوري الموثّق', 'My Verified Attendance')} (${_myAttendance.length})',
                style: TextStyle(
                    fontSize: 17, fontWeight: FontWeight.bold, color: primary),
              ),
              const SizedBox(height: 12),
              if (_myAttendance.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    AppPrefs.tr(
                      'لم يتم تسجيل حضور في أي محاضرة بعد.',
                      'No attendance records found yet.',
                    ),
                  ),
                )
              else
                SizedBox(
                  height: 280,
                  child: ListView.builder(
                    itemCount: _myAttendance.length,
                    itemBuilder: (_, i) {
                      final r = _myAttendance[i];
                      return ListTile(
                        leading: const Icon(Icons.verified_rounded,
                            color: Colors.green),
                        title: Text((r['session_code'] ?? '').toString(),
                            style: const TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 13)),
                        subtitle: Text(
                            '${AppPrefs.tr('بواسطة:', 'By:')} ${r['recorded_by'] ?? AppPrefs.tr('المندوب', 'Representative')}'),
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
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => Directionality(
          textDirection: AppPrefs.textDirection,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
                20, 20, 20, MediaQuery.of(ctx).viewInsets.bottom + 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(Icons.medical_services_rounded,
                        color: primary, size: 26),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        AppPrefs.tr(
                          'حقيبة صيدلي صناع الدواء (الحاسبات السريرية)',
                          'Pharmacist Bag (Clinical Calculators)',
                        ),
                        style: const TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 15.5),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: weightCtrl,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: AppPrefs.tr(
                        'وزن المريض (كجم - kg)', 'Patient Weight (kg)'),
                    border: const OutlineInputBorder(),
                  ),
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
                  decoration: InputDecoration(
                    labelText: AppPrefs.tr(
                        'الجرعة القياسية (mg/kg)', 'Standard Dose (mg/kg)'),
                    border: const OutlineInputBorder(),
                  ),
                  onChanged: (_) {
                    final w = double.tryParse(weightCtrl.text) ?? 0;
                    final d = double.tryParse(dosePerKgCtrl.text) ?? 0;
                    setSheet(() => calculatedDose = w * d);
                  },
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                      color: primary.withOpacity(0.12),
                      borderRadius: BorderRadius.circular(14)),
                  child: Text(
                    '${AppPrefs.tr('الجرعة المحسوبة:', 'Calculated Dose:')} ${calculatedDose.toStringAsFixed(2)} mg',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: primary),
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
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (_) => Directionality(
        textDirection: AppPrefs.textDirection,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.auto_stories_rounded,
                      color: Colors.amber, size: 26),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '${AppPrefs.tr('حقيبة المراجعة ليلة الامتحان', 'Exam Night Review Bag')} (${_referenceCards.length})',
                      style: const TextStyle(
                          fontWeight: FontWeight.bold, fontSize: 16),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (_referenceCards.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(20),
                  child: Text(
                    AppPrefs.tr(
                      'لا توجد بطاقات مرجع سريع مضافة حالياً. ستعمل البطاقات هنا أوفلاين 100% بمجرد إضافتها.',
                      'No quick reference cards added yet. Cards work 100% offline once added.',
                    ),
                  ),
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
                          title: Text((card['title'] ?? '').toString(),
                              style:
                                  const TextStyle(fontWeight: FontWeight.bold)),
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

  void _showNotificationsSheet(Color cardBg, Color primary) {
    showModalBottomSheet(
      context: context,
      backgroundColor: cardBg,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (_) => Directionality(
        textDirection: AppPrefs.textDirection,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '${AppPrefs.tr('إشعارات الدفعة', 'Batch Notifications')} (${_announcements.length})',
                style: TextStyle(
                    fontSize: 16, fontWeight: FontWeight.bold, color: primary),
              ),
              const SizedBox(height: 12),
              if (_announcements.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(20),
                  child: Text(
                    AppPrefs.tr(
                        'لا توجد إشعارات جديدة.', 'No new notifications.'),
                  ),
                )
              else
                SizedBox(
                  height: 240,
                  child: ListView.builder(
                    itemCount: _announcements.length,
                    itemBuilder: (_, i) {
                      final a = _announcements[i];
                      return ListTile(
                        leading: Icon(Icons.notifications_active_rounded,
                            color: primary),
                        title: Text((a['title'] ?? '').toString(),
                            style:
                                const TextStyle(fontWeight: FontWeight.bold)),
                        subtitle: Text(
                            (a['description'] ?? a['body'] ?? '').toString()),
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
}

/// ----------------------------------------------------------------------------
/// واجهة «أرشيف المستويات الدراسية» المستقلة (v1.6.0):
/// - تظهر كواجهة كاملة عند الضغط على أيقونة الأرشيف بجانب تبديل العرض
/// - تعرض كافة الأرشيفات المحفوظة على الهاتف فوراً، وتتيح تصفح موادها أوفلاين ومشاركتها
/// ----------------------------------------------------------------------------
class LevelsArchiveScreen extends StatefulWidget {
  final List<Map<String, dynamic>> currentSubjects;

  const LevelsArchiveScreen({
    super.key,
    required this.currentSubjects,
  });

  @override
  State<LevelsArchiveScreen> createState() => _LevelsArchiveScreenState();
}

class _LevelsArchiveScreenState extends State<LevelsArchiveScreen> {
  bool _loading = true;
  bool _saving = false;
  List<Map<String, dynamic>> _savedArchives = [];

  @override
  void initState() {
    super.initState();
    _loadSavedArchives();
  }

  Future<void> _loadSavedArchives() async {
    setState(() => _loading = true);
    final prefs = await SharedPreferences.getInstance();
    final List<Map<String, dynamic>> loaded = [];

    // 1. قراءة الأرشيفات المحفوظة في SharedPreferences
    final levels = prefs.getStringList('archived_levels_list') ?? [];
    for (final lvl in levels) {
      final raw = prefs.getString('archived_level_$lvl');
      if (raw != null && raw.isNotEmpty) {
        try {
          final map = Map<String, dynamic>.from(jsonDecode(raw));
          loaded.add(map);
        } catch (_) {}
      }
    }

    // 2. مسح ملفات الأرشيف JSON في مجلد المستندات إن وُجدت
    try {
      final dir = await getApplicationDocumentsDirectory();
      final files = dir
          .listSync()
          .whereType<File>()
          .where((f) => f.path.contains('Sonaa_AlDawa_Level') && f.path.endsWith('.json'))
          .toList();
      for (final f in files) {
        try {
          final raw = await f.readAsString();
          final map = Map<String, dynamic>.from(jsonDecode(raw));
          map['_file_path'] = f.path;
          final already = loaded.any((e) =>
              (e['level_label'] ?? e['level_number']).toString() ==
              (map['level_label'] ?? map['level_number']).toString());
          if (!already) {
            loaded.add(map);
          } else {
            for (final existing in loaded) {
              if ((existing['level_label'] ?? existing['level_number']).toString() ==
                  (map['level_label'] ?? map['level_number']).toString()) {
                existing['_file_path'] = f.path;
              }
            }
          }
        } catch (_) {}
      }
    } catch (_) {}

    if (mounted) {
      setState(() {
        _savedArchives = loaded;
        _loading = false;
      });
    }
  }

  Future<void> _archiveCurrentLevelNow() async {
    setState(() => _saving = true);
    try {
      final prefs = await SharedPreferences.getInstance();
      final Map<String, List<Map<String, dynamic>>> materialsBySub = {};
      final Map<String, List<Map<String, dynamic>>> questionsBySub = {};

      for (final sub in widget.currentSubjects) {
        final sid = sub['id'].toString();
        try {
          final mRaw = prefs.getString('cache_materials_$sid') ?? '[]';
          materialsBySub[sid] = List<Map<String, dynamic>>.from(
            (jsonDecode(mRaw) as List).map((e) => Map<String, dynamic>.from(e)),
          );
        } catch (_) {}
        try {
          final qRaw = prefs.getString('cache_questions_$sid') ?? '[]';
          questionsBySub[sid] = List<Map<String, dynamic>>.from(
            (jsonDecode(qRaw) as List).map((e) => Map<String, dynamic>.from(e)),
          );
        } catch (_) {}
      }

      final int levelNum = _savedArchives.length + 1;
      final file = await LevelArchiveManager.exportFullLevelArchive(
        levelNumber: levelNum,
        subjects: widget.currentSubjects,
        materialsBySubject: materialsBySub,
        questionsBySubject: questionsBySub,
        referencesBySubject: {},
      );

      // إضافة اسم المستوى النشط ووقت الحفظ داخل الحزمة
      final raw = await file.readAsString();
      final bundle = Map<String, dynamic>.from(jsonDecode(raw));
      bundle['level_label'] = AppPrefs.activeLevelLabel;
      bundle['saved_date'] =
          '${DateTime.now().year}-${DateTime.now().month.toString().padLeft(2, '0')}-${DateTime.now().day.toString().padLeft(2, '0')}';
      await file.writeAsString(jsonEncode(bundle));
      await prefs.setString('archived_level_$levelNum', jsonEncode(bundle));

      await _loadSavedArchives();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppPrefs.tr(
                '✅ تم حفظ وأرشفة (${AppPrefs.activeLevelLabel}) بنجاح وظهوره في القائمة.',
                '✅ Archived (${AppPrefs.activeLevelLabel}) successfully.',
              ),
            ),
            backgroundColor: Colors.green,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _openArchivedLevelDetails(Map<String, dynamic> archive) {
    final subjects = List<Map<String, dynamic>>.from(
      (archive['subjects'] as List? ?? []).map((e) => Map<String, dynamic>.from(e)),
    );
    final label = (archive['level_label'] ??
            '${AppPrefs.tr('المستوى', 'Level')} ${archive['level_number'] ?? 1}')
        .toString();

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (ctx) => Directionality(
        textDirection: AppPrefs.textDirection,
        child: SizedBox(
          height: MediaQuery.of(ctx).size.height * 0.72,
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$label (${subjects.length} ${AppPrefs.tr('مواد', 'subjects')})',
                  style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.bold,
                      color: AppPrefs.pharmaPrimary),
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: subjects.isEmpty
                      ? Center(
                          child: Text(
                            AppPrefs.tr('لا توجد مواد محفوظة في هذا الأرشيف.',
                                'No subjects saved in this archive.'),
                          ),
                        )
                      : ListView.builder(
                          itemCount: subjects.length,
                          itemBuilder: (_, i) {
                            final sub = subjects[i];
                            final name = AppLocalizer.localizeSubjectName(sub);
                            final visuals = AppPrefs.subjectVisuals(name);
                            return Card(
                              margin: const EdgeInsets.only(bottom: 8),
                              child: ListTile(
                                leading: CircleAvatar(
                                  backgroundColor:
                                      visuals.color.withOpacity(0.15),
                                  child: Icon(visuals.icon,
                                      color: visuals.color),
                                ),
                                title: Text(name,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.bold)),
                                subtitle: Text(
                                    (sub['description'] ?? '').toString()),
                                trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 16),
                                onTap: () {
                                  Navigator.pop(ctx);
                                  Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) => SubjectScreen(
                                        subject: sub,
                                        defaultColor: visuals.color,
                                      ),
                                    ),
                                  );
                                },
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    const primary = AppPrefs.pharmaPrimary;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? AppPrefs.darkCardBg : Colors.white;

    return Directionality(
      textDirection: AppPrefs.textDirection,
      child: Scaffold(
        backgroundColor:
            isDark ? AppPrefs.darkScaffoldBg : AppPrefs.pharmaScaffoldBg,
        appBar: AppBar(
          title: Text(
            AppPrefs.tr('أرشيف المستويات الدراسية', 'Academic Levels Archive'),
          ),
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            // بطاقة أرشفة المستوى النشط الحالي
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: primary.withOpacity(0.1),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: primary.withOpacity(0.35)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: primary,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: const Icon(Icons.inventory_2_rounded,
                            color: Colors.white, size: 26),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              AppPrefs.activeLevelLabel,
                              style: const TextStyle(
                                  fontWeight: FontWeight.bold, fontSize: 15.5),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${widget.currentSubjects.length} ${AppPrefs.tr('مواد دراسية جاهزة للأرشفة الأوفلاين', 'subjects ready for offline archive')}',
                              style: const TextStyle(
                                  fontSize: 12, color: Colors.grey),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    height: 46,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: primary,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14)),
                      ),
                      icon: _saving
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                  strokeWidth: 2, color: Colors.white),
                            )
                          : const Icon(Icons.archive_rounded),
                      label: Text(
                        AppPrefs.tr(
                          'حفظ وأرشفة المستوى الحالي الآن',
                          'Save & Archive Current Level Now',
                        ),
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      onPressed: _saving ? null : _archiveCurrentLevelNow,
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 20),
            Text(
              '${AppPrefs.tr('المستويات المؤرشفة المحفوظة', 'Saved Archived Levels')} (${_savedArchives.length})',
              style:
                  const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 10),

            if (_loading)
              const Center(
                  child: Padding(
                padding: EdgeInsets.all(24),
                child: CircularProgressIndicator(),
              ))
            else if (_savedArchives.isEmpty)
              Container(
                padding: const EdgeInsets.all(28),
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Column(
                  children: [
                    Icon(Icons.folder_off_rounded,
                        size: 46, color: Colors.grey.shade400),
                    const SizedBox(height: 10),
                    Text(
                      AppPrefs.tr(
                        'لا توجد مستويات مؤرشفة بعد.\nاضغط على زر الحفظ بالأعلى لأرشفة المستوى الحالي.',
                        'No archived levels yet.\nTap Save above to archive the current level.',
                      ),
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.grey, height: 1.5),
                    ),
                  ],
                ),
              )
            else
              ..._savedArchives.map((arch) {
                final title = (arch['level_label'] ??
                        '${AppPrefs.tr('المستوى', 'Level')} ${arch['level_number'] ?? 1}')
                    .toString();
                final subsCount = (arch['subjects'] as List? ?? []).length;
                final savedDate = (arch['saved_date'] ??
                        (arch['exported_at'] ?? '').toString().split('T').first)
                    .toString();
                final filePath = (arch['_file_path'] ?? '').toString();

                return Card(
                  color: cardBg,
                  margin: const EdgeInsets.only(bottom: 10),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(18)),
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 8),
                    leading: CircleAvatar(
                      backgroundColor: primary.withOpacity(0.15),
                      child: const Icon(Icons.inventory_2_rounded,
                          color: primary),
                    ),
                    title: Text(title,
                        style: const TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 15)),
                    subtitle: Text(
                      '$subsCount ${AppPrefs.tr('مواد', 'subjects')} • ${AppPrefs.tr('تاريخ الأرشفة:', 'Archived:')} $savedDate',
                      style: const TextStyle(fontSize: 12),
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (filePath.isNotEmpty && File(filePath).existsSync())
                          IconButton(
                            tooltip: AppPrefs.tr('مشاركة ملف الأرشيف', 'Share Archive'),
                            icon: const Icon(Icons.share_rounded,
                                color: primary, size: 20),
                            onPressed: () async {
                              await Share.shareXFiles([XFile(filePath)],
                                  text: title);
                            },
                          ),
                        Icon(
                          AppPrefs.isEnglish
                              ? Icons.chevron_right_rounded
                              : Icons.chevron_left_rounded,
                          color: Colors.grey,
                        ),
                      ],
                    ),
                    onTap: () => _openArchivedLevelDetails(arch),
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }
}

/// ----------------------------------------------------------------------------
/// شاشة «الدعم والأجهزة» المستقلة:
/// 1. بطاقة المساعد الذكي (روبوت الدعم) — للجميع
/// 2. بطاقة صندوق المحادثات الخاصة والردود — للمشرفين فقط وتختفي تماماً عن الطلاب والطالبات
/// 3. قسم فريق الدعم الفني والمطورين والمناديب مع زر «محادثة» — للجميع
/// ----------------------------------------------------------------------------
class SupportAndDevicesScreen extends StatefulWidget {
  final String studentId;
  final String studentName;
  final String studentGender;
  final bool isAdmin;

  const SupportAndDevicesScreen({
    super.key,
    required this.studentId,
    required this.studentName,
    required this.studentGender,
    required this.isAdmin,
  });

  @override
  State<SupportAndDevicesScreen> createState() =>
      _SupportAndDevicesScreenState();
}

class _SupportAndDevicesScreenState extends State<SupportAndDevicesScreen> {
  bool _loading = true;
  late bool _hasAdminAccess;
  List<Map<String, dynamic>> _supportTeam = [];
  List<Map<String, dynamic>> _privateInquiries = [];

  @override
  void initState() {
    super.initState();
    _hasAdminAccess = widget.isAdmin;
    _loadSupportData();
  }

  Future<void> _loadSupportData() async {
    setState(() => _loading = true);
    try {
      final prefs = await SharedPreferences.getInstance();
      final isAdm = prefs.getBool('is_admin') ?? false;
      final isVip = prefs.getBool('is_vip_admin') ?? false;
      _hasAdminAccess = widget.isAdmin || isAdm || isVip;

      final client = Supabase.instance.client;
      final admins = await client
          .from('students')
          .select('student_id, full_name, name, is_admin, is_vip_admin')
          .or('is_admin.eq.true,is_vip_admin.eq.true');
      _supportTeam =
          admins.map((e) => Map<String, dynamic>.from(e)).toList();

      if (_hasAdminAccess) {
        final inquiries = await client
            .from('assistant_inquiries')
            .select()
            .order('id', ascending: false)
            .limit(50);
        _privateInquiries =
            inquiries.map((e) => Map<String, dynamic>.from(e)).toList();
      }
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
  }

  void _openSmartBotInquiryDialog() {
    final ctrl = TextEditingController();
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) => Directionality(
        textDirection: AppPrefs.textDirection,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
              20, 20, 20, MediaQuery.of(ctx).viewInsets.bottom + 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(Icons.smart_toy_rounded,
                      color: AppPrefs.pharmaPrimary, size: 26),
                  const SizedBox(width: 10),
                  Text(
                    AppPrefs.tr(
                      'المساعد الذكي (روبوت الدعم)',
                      'Smart Assistant (Support Bot)',
                    ),
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 16),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: ctrl,
                maxLines: 3,
                decoration: InputDecoration(
                  hintText: AppPrefs.tr(
                    'اكتب سؤالك أو استفسارك الفني أو الأكاديمي...',
                    'Type your technical or academic question...',
                  ),
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppPrefs.pharmaPrimary,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14)),
                ),
                icon: const Icon(Icons.send_rounded),
                label: Text(AppPrefs.tr('إرسال للمساعد', 'Send to Bot')),
                onPressed: () async {
                  final text = ctrl.text.trim();
                  if (text.isEmpty) return;
                  Navigator.pop(ctx);
                  try {
                    await Supabase.instance.client
                        .from('assistant_inquiries')
                        .insert({
                      'student_id': widget.studentId,
                      'student_name': widget.studentName,
                      'gender': widget.studentGender,
                      'question_text': text,
                      'status': 'pending',
                    });
                  } catch (_) {}
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          AppPrefs.tr(
                            '✅ تم إرسال استفسارك بنجاح وسيتم الرد عليك قريباً.',
                            '✅ Inquiry sent successfully.',
                          ),
                        ),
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
    );
  }

  void _openAdminPrivateInboxSheet() {
    if (!_hasAdminAccess) return;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => Directionality(
          textDirection: AppPrefs.textDirection,
          child: SizedBox(
            height: MediaQuery.of(ctx).size.height * 0.78,
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          AppPrefs.tr(
                            'صندوق المحادثات الخاصة والردود (${_privateInquiries.length})',
                            'Private Conversations & Replies (${_privateInquiries.length})',
                          ),
                          style: const TextStyle(
                              fontSize: 16.5, fontWeight: FontWeight.bold),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.refresh_rounded),
                        onPressed: () async {
                          await _loadSupportData();
                          setSheet(() {});
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Expanded(
                    child: _privateInquiries.isEmpty
                        ? Center(
                            child: Text(
                              AppPrefs.tr(
                                'لا توجد رسائل خاصة واردة حالياً.',
                                'No incoming private messages right now.',
                              ),
                            ),
                          )
                        : ListView.builder(
                            itemCount: _privateInquiries.length,
                            itemBuilder: (_, i) {
                              final q = _privateInquiries[i];
                              final replyText =
                                  (q['admin_reply'] ?? '').toString().trim();
                              final replyCtrl =
                                  TextEditingController(text: replyText);

                              return Card(
                                margin: const EdgeInsets.only(bottom: 12),
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(16)),
                                child: Padding(
                                  padding: const EdgeInsets.all(14),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          const CircleAvatar(
                                            radius: 16,
                                            backgroundColor:
                                                AppPrefs.pharmaPrimary,
                                            child: Icon(Icons.person_rounded,
                                                color: Colors.white, size: 18),
                                          ),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: Text(
                                              '${q['student_name'] ?? 'طالب'} (${q['student_id'] ?? ''})',
                                              style: const TextStyle(
                                                  fontWeight: FontWeight.bold,
                                                  fontSize: 13.5),
                                            ),
                                          ),
                                          Chip(
                                            label: Text(
                                              replyText.isNotEmpty
                                                  ? AppPrefs.tr(
                                                      'تم الرد ✓', 'Replied ✓')
                                                  : AppPrefs.tr(
                                                      'بانتظار الرد', 'Pending'),
                                              style: const TextStyle(
                                                  fontSize: 10.5,
                                                  fontWeight: FontWeight.bold),
                                            ),
                                            backgroundColor: (replyText.isNotEmpty
                                                    ? Colors.green
                                                    : Colors.orange)
                                                .withOpacity(0.15),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 8),
                                      Text(
                                        (q['question_text'] ?? '').toString(),
                                        style: const TextStyle(fontSize: 13.5),
                                      ),
                                      const SizedBox(height: 10),
                                      Row(
                                        children: [
                                          Expanded(
                                            child: TextField(
                                              controller: replyCtrl,
                                              decoration: InputDecoration(
                                                hintText: AppPrefs.tr(
                                                    'اكتب ردك هنا...',
                                                    'Write your reply...'),
                                                isDense: true,
                                                border:
                                                    const OutlineInputBorder(),
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          ElevatedButton.icon(
                                            style: ElevatedButton.styleFrom(
                                              backgroundColor:
                                                  AppPrefs.pharmaPrimary,
                                              foregroundColor: Colors.white,
                                            ),
                                            icon: const Icon(
                                                Icons.reply_rounded,
                                                size: 17),
                                            label: Text(
                                                AppPrefs.tr('رد', 'Reply')),
                                            onPressed: () async {
                                              final r = replyCtrl.text.trim();
                                              if (r.isEmpty) return;
                                              try {
                                                await Supabase.instance.client
                                                    .from('assistant_inquiries')
                                                    .update({
                                                  'admin_reply': r,
                                                  'status': 'answered',
                                                }).eq('id', q['id']);
                                                setSheet(() {
                                                  q['admin_reply'] = r;
                                                });
                                              } catch (_) {}
                                            },
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _openDirectChatWithMember(String memberName) {
    final msgCtrl = TextEditingController();
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) => Directionality(
        textDirection: AppPrefs.textDirection,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
              20, 20, 20, MediaQuery.of(ctx).viewInsets.bottom + 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '${AppPrefs.tr('محادثة خاصة مع:', 'Direct Chat with:')} $memberName',
                style:
                    const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: msgCtrl,
                maxLines: 3,
                decoration: InputDecoration(
                  hintText: AppPrefs.tr(
                    'اكتب رسالتك هنا...',
                    'Write your message here...',
                  ),
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppPrefs.pharmaPrimary,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14)),
                ),
                icon: const Icon(Icons.send_rounded),
                label: Text(AppPrefs.tr('إرسال الرسالة', 'Send Message')),
                onPressed: () async {
                  final text = msgCtrl.text.trim();
                  if (text.isEmpty) return;
                  Navigator.pop(ctx);
                  try {
                    await Supabase.instance.client
                        .from('assistant_inquiries')
                        .insert({
                      'student_id': widget.studentId,
                      'student_name': widget.studentName,
                      'gender': widget.studentGender,
                      'question_text': '[$memberName]: $text',
                      'status': 'pending',
                    });
                  } catch (_) {}
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          AppPrefs.tr(
                            '✅ تم إرسال رسالتك إلى $memberName بنجاح.',
                            '✅ Message sent to $memberName.',
                          ),
                        ),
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
    );
  }

  @override
  Widget build(BuildContext context) {
    const primary = AppPrefs.pharmaPrimary;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? AppPrefs.darkCardBg : Colors.white;

    return Directionality(
      textDirection: AppPrefs.textDirection,
      child: Scaffold(
        appBar: AppBar(
          title: Text(AppPrefs.tr('الدعم والأجهزة', 'Support & Devices')),
          actions: [
            IconButton(
              icon: const Icon(Icons.refresh_rounded),
              onPressed: _loadSupportData,
            ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            // 1. بطاقة المساعد الذكي (روبوت الدعم) — للجميع
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: primary.withOpacity(0.1),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: primary.withOpacity(0.35)),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: primary,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: const Icon(Icons.smart_toy_rounded,
                        color: Colors.white, size: 26),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          AppPrefs.tr(
                            'المساعد الذكي (روبوت الدعم)',
                            'Smart Assistant (Support Bot)',
                          ),
                          style: const TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 15),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          AppPrefs.tr(
                            'للمساعدة الفورية والأسئلة الشائعة وإرسال الاستفسارات الخاصة',
                            'Instant help, FAQs, and private inquiries',
                          ),
                          style: const TextStyle(
                              fontSize: 12, color: Colors.black54),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: primary,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12)),
                    ),
                    icon: const Icon(Icons.smart_toy_outlined, size: 18),
                    label: Text(AppPrefs.tr('الروبوت', 'Bot')),
                    onPressed: _openSmartBotInquiryDialog,
                  ),
                ],
              ),
            ),

            // 2. بطاقة صندوق المحادثات الخاصة والردود — للمشرفين فقط وتختفي تماماً عن الطلاب والطالبات
            if (_hasAdminAccess) ...[
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: const Color(0xFFE8EAF6),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: Colors.indigo.shade200),
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.indigo,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: const Icon(Icons.forum_rounded,
                          color: Colors.white, size: 24),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            AppPrefs.tr(
                              'صندوق المحادثات الخاصة والردود',
                              'Private Conversations & Replies',
                            ),
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 14.5,
                              color: Colors.black87,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            AppPrefs.tr(
                              'عرض والرد على جميع المحادثات الخاصة مع المطورين والمناديب والطلاب',
                              'View and reply to private messages with developers, reps, and students',
                            ),
                            style: const TextStyle(
                                fontSize: 11.5, color: Colors.black54),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.indigo,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12)),
                      ),
                      icon: const Icon(Icons.open_in_new_rounded, size: 17),
                      label: Text(AppPrefs.tr('فتح', 'Open')),
                      onPressed: _openAdminPrivateInboxSheet,
                    ),
                  ],
                ),
              ),
            ],

            const SizedBox(height: 20),
            Text(
              AppPrefs.tr(
                'فريق الدعم الفني والمطورين والمناديب',
                'Technical Support, Developers & Representatives',
              ),
              style:
                  const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 10),

            if (_loading)
              const Center(
                  child: Padding(
                padding: EdgeInsets.all(20),
                child: CircularProgressIndicator(),
              ))
            else if (_supportTeam.isEmpty)
              Card(
                color: cardBg,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16)),
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: primary.withOpacity(0.15),
                    child: const Icon(Icons.support_agent_rounded,
                        color: primary),
                  ),
                  title: Text(
                    AppPrefs.tr(
                        'إدارة ومطورو تطبيق صناع الدواء', 'Sonaa Al-Dawa Team'),
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  subtitle: Text(
                    AppPrefs.tr('الدعم الفني للدفعة 39', 'Batch 39 Support'),
                  ),
                  trailing: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: primary,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12)),
                    ),
                    icon: const Icon(Icons.chat_bubble_outline_rounded,
                        size: 17),
                    label: Text(AppPrefs.tr('محادثة', 'Chat')),
                    onPressed: () =>
                        _openDirectChatWithMember('إدارة تطبيق صناع الدواء'),
                  ),
                ),
              )
            else
              ..._supportTeam.map((member) {
                final mName = (member['full_name'] ??
                        member['name'] ??
                        AppPrefs.tr('مشرف الدفعة', 'Batch Admin'))
                    .toString();
                final mRole = (member['is_vip_admin'] == true
                        ? AppPrefs.tr('مطور التطبيق / إدارة VIP',
                            'App Developer / VIP Admin')
                        : AppPrefs.tr(
                            'مندوب / مشرف الدفعة', 'Batch Representative'))
                    .toString();

                return Card(
                  color: cardBg,
                  margin: const EdgeInsets.only(bottom: 10),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16)),
                  child: ListTile(
                    leading: CircleAvatar(
                      backgroundColor: primary.withOpacity(0.15),
                      child: const Icon(Icons.verified_user_rounded,
                          color: primary),
                    ),
                    title: Text(mName,
                        style: const TextStyle(fontWeight: FontWeight.bold)),
                    subtitle: Text(mRole,
                        style: TextStyle(color: primary, fontSize: 12)),
                    trailing: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: primary,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12)),
                      ),
                      icon: const Icon(Icons.chat_bubble_outline_rounded,
                          size: 17),
                      label: Text(AppPrefs.tr('محادثة', 'Chat')),
                      onPressed: () => _openDirectChatWithMember(mName),
                    ),
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }
}
