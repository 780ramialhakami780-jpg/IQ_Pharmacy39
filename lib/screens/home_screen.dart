import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../app_prefs.dart';
import '../services/notification_service.dart';
import '../services/offline_attendance_service.dart';
import '../services/university_cloud_router.dart';
import '../subject_screen.dart';
import '../gpa_screen.dart';
import '../directory_screen.dart';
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

  String _collegeCode = 'PHAR';
  String _collegeName = 'كلية الصيدلة';
  String _departmentId = 'default_pharm';
  String _departmentName = 'صيدلة سريرية';
  int _levelNumber = 1;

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
  Map<String, dynamic>? _replyingToMessage;
  final Map<String, String> _messageReactions = {};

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
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _syncCloudDataSilently();
      _refreshLocalAttendanceCount();
    }
  }

  bool _matchesAcademicScope(Map<String, dynamic> item) {
    final targetGender =
        (item['target_gender'] ?? 'all').toString().trim().toLowerCase();
    final genderOk = targetGender.isEmpty ||
        targetGender == 'all' ||
        targetGender == _studentGender;
    if (!genderOk) return false;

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

  Future<void> _initHomeData() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _studentId = prefs.getString('student_id') ?? '';
      _studentName = prefs.getString('student_name') ?? 'طالب جامعي';
      _studentGender = prefs.getString('student_gender') ?? 'male';
      _practicalGroup = prefs.getString('practical_group') ?? 'A';
      _isAdmin = prefs.getBool('is_admin') ?? false;
      _isVipAdmin = prefs.getBool('is_vip_admin') ?? false;
      _collegeCode = prefs.getString('college_code') ?? 'PHAR';
      _collegeName = prefs.getString('college_name') ?? 'كلية الصيدلة';
      _departmentId = prefs.getString('department_id') ?? 'default_pharm';
      _departmentName = prefs.getString('department_name') ?? 'صيدلة سريرية';
      _levelNumber = prefs.getInt('level_number') ?? 1;
      _headerLogoUrl = prefs.getString('cache_header_logo_url') ?? '';
      _urgentBannerText = prefs.getString('cache_urgent_banner') ?? '';
      _todayCalendarOccasion = prefs.getString('cache_today_occasion') ?? '';
    });

    await _loadCachedCollections(prefs);
    await _refreshLocalAttendanceCount();
    await _syncCloudDataSilently();
  }

  Future<void> _refreshLocalAttendanceCount() async {
    final prefs = await SharedPreferences.getInstance();
    final List<Map<String, dynamic>> combined = [];
    try {
      final raw = prefs.getString('cache_my_attendance');
      if (raw != null && raw.isNotEmpty) {
        final list = jsonDecode(raw) as List<dynamic>;
        combined.addAll(list.map((e) => Map<String, dynamic>.from(e as Map)));
      }
    } catch (_) {}

    try {
      final localSessions =
          await OfflineAttendanceService.instance.getAllLocalSessions();
      for (final entry in localSessions.entries) {
        final session = Map<String, dynamic>.from(entry.value as Map);
        final attendees =
            Map<String, dynamic>.from(session['attendees'] as Map? ?? {});
        if (attendees.containsKey(_studentId)) {
          final att = Map<String, dynamic>.from(attendees[_studentId] as Map);
          final already = combined.any(
              (c) => (c['session_code'] ?? '').toString() == entry.key);
          if (!already) {
            combined.add({
              'session_code': entry.key,
              'subject_name': session['subject_name'] ?? 'محاضرة دراسية',
              'lecture_type': session['lecture_type'] ?? 'نظري',
              'recorded_by': att['recorded_by'] ?? session['supervisor_name'] ?? 'المندوب',
              'timestamp': att['timestamp'] ?? session['created_at'] ?? '',
            });
          }
        }
      }
    } catch (_) {}

    await prefs.setString('cache_my_attendance', jsonEncode(combined));
    if (mounted) {
      setState(() => _myAttendance = combined);
    }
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

    final scopeKey = '${_departmentId}_${_levelNumber}_$_studentGender';
    if (!mounted) return;
    setState(() {
      _subjects = decodeList('cache_subjects_$scopeKey');
      _announcements = decodeList('cache_announcements_$scopeKey');
      _schedules = decodeList('cache_schedules_$scopeKey');
      _assignments = decodeList('cache_assignments_$scopeKey');
      _myAttendance = decodeList('cache_my_attendance');
      _chatMessages = decodeList('cache_chat_$scopeKey');
      _referenceCards = decodeList('cache_ref_cards_$scopeKey');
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
      final client = UniversityCloudRouter.activeClient;
      final prefs = await SharedPreferences.getInstance();
      final scopeKey = '${_departmentId}_${_levelNumber}_$_studentGender';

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
          activeLevel: settingsMap['active_level_label'] ?? '$_departmentName — المستوى $_levelNumber',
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
            .where(_matchesAcademicScope)
            .toList();
        await prefs.setString(
            'cache_subjects_$scopeKey', jsonEncode(filtered));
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
            .where(_matchesAcademicScope)
            .toList();
        await prefs.setString(
            'cache_announcements_$scopeKey', jsonEncode(filtered));
        if (mounted) setState(() => _announcements = filtered);
      } catch (_) {}

      try {
        final schRows = await client.from('schedules').select().order('id');
        final filtered = schRows
            .map((e) => Map<String, dynamic>.from(e))
            .where(_matchesAcademicScope)
            .toList();
        await prefs.setString(
            'cache_schedules_$scopeKey', jsonEncode(filtered));
        await NotificationService.instance.syncScheduleOfflineAlarms(filtered);
        if (mounted) setState(() => _schedules = filtered);
      } catch (_) {}

      try {
        final assRows = await client
            .from('assignments')
            .select()
            .order('id', ascending: false);
        final filtered = assRows
            .map((e) => Map<String, dynamic>.from(e))
            .where(_matchesAcademicScope)
            .toList();
        await prefs.setString(
            'cache_assignments_$scopeKey', jsonEncode(filtered));
        if (mounted) setState(() => _assignments = filtered);
      } catch (_) {}

      try {
        final refRows = await client
            .from('reference_cards')
            .select()
            .order('id', ascending: false);
        final filtered = refRows
            .map((e) => Map<String, dynamic>.from(e))
            .where(_matchesAcademicScope)
            .toList();
        await prefs.setString(
            'cache_ref_cards_$scopeKey', jsonEncode(filtered));
        if (mounted) setState(() => _referenceCards = filtered);
      } catch (_) {}

      try {
        final chatRows = await client
            .from('public_messages')
            .select()
            .order('id', ascending: false)
            .limit(60);
        final filtered = chatRows
            .map((e) => Map<String, dynamic>.from(e))
            .where(_matchesAcademicScope)
            .toList()
            .reversed
            .toList();
        await prefs.setString(
            'cache_chat_$scopeKey', jsonEncode(filtered));
        if (mounted) setState(() => _chatMessages = filtered);
      } catch (_) {}

      await _loadCachedCollections(prefs);
      await _refreshLocalAttendanceCount();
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
    const days = [
      'الإثنين',
      'الثلاثاء',
      'الأربعاء',
      'الخميس',
      'الجمعة',
      'السبت',
      'الأحد'
    ];
    const months = [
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
    final shouldExit = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: const Row(
            children: [
              Icon(Icons.exit_to_app_rounded, color: Colors.red),
              SizedBox(width: 8),
              Text('تأكيد الخروج'),
            ],
          ),
          content: const Text(
            'هل تريد إغلاق التطبيق الآن؟ سيتم حفظ كافة بياناتك المحلية بأمان.',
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

  void _switchMainTabBySwipe(DragEndDetails details) {
    final vx = details.primaryVelocity ?? 0;
    if (vx.abs() < 180) return;
    setState(() {
      if (vx < 0) {
        _selectedTabIndex = (_selectedTabIndex + 1).clamp(0, 3);
      } else {
        _selectedTabIndex = (_selectedTabIndex - 1).clamp(0, 3);
      }
    });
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
                          // منطقة تمرير أفقية سفلية للتنقل بالإصبع بين الشاشات الأربع
                          GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onHorizontalDragEnd: _switchMainTabBySwipe,
                            child: Container(
                              height: 14,
                              width: double.infinity,
                              alignment: Alignment.center,
                              child: Container(
                                width: 38,
                                height: 3.5,
                                decoration: BoxDecoration(
                                  color: Colors.grey.withOpacity(0.32),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),

                      // الشريط الجانبي العائم: أيقونات ملونة فقط بدون نصوص وبدون أي تعتيم للشاشة
                      _buildYouTubeStyleFloatingIconsDock(
                          cardBg, primary, isDark),
                    ],
                  ),
                ),
                bottomNavigationBar: GestureDetector(
                  onHorizontalDragEnd: _switchMainTabBySwipe,
                  child: NavigationBar(
                    selectedIndex: _selectedTabIndex,
                    backgroundColor: isDark ? AppPrefs.darkCardBg : Colors.white,
                    indicatorColor: primary.withOpacity(0.16),
                    onDestinationSelected: (idx) =>
                        setState(() => _selectedTabIndex = idx),
                    destinations: [
                      NavigationDestination(
                        icon: const Icon(Icons.home_outlined),
                        selectedIcon:
                            const Icon(Icons.home_rounded, color: primary),
                        label: AppPrefs.tr('الرئيسية', 'Home'),
                      ),
                      NavigationDestination(
                        icon: const Icon(Icons.calendar_month_outlined),
                        selectedIcon: const Icon(Icons.calendar_month_rounded,
                            color: primary),
                        label: AppPrefs.tr('الجدول', 'Schedule'),
                      ),
                      NavigationDestination(
                        icon: const Icon(Icons.push_pin_outlined),
                        selectedIcon:
                            const Icon(Icons.push_pin_rounded, color: primary),
                        label: AppPrefs.tr('التكاليف', 'Tasks'),
                      ),
                      NavigationDestination(
                        icon: const Icon(Icons.chat_bubble_outline_rounded),
                        selectedIcon: const Icon(Icons.chat_bubble_rounded,
                            color: primary),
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

  /// الترويسة الجامعية المدمجة: الشعار مطبوع مباشرة في الترويسة بدون إطار دائري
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
                    Text(
                      '$_collegeName • $_departmentName (م$_levelNumber)',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 10.5,
                          color: Colors.grey,
                          fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
              // الشعار مدمج مباشرة في الترويسة بدون إطار دائري
              SizedBox(
                width: 48,
                height: 48,
                child: _headerLogoUrl.isNotEmpty
                    ? Image.network(
                        _headerLogoUrl,
                        fit: BoxFit.contain,
                        errorBuilder: (_, __, ___) => Icon(
                            Icons.account_balance_rounded,
                            color: primary,
                            size: 32),
                      )
                    : Icon(Icons.account_balance_rounded,
                        color: primary, size: 32),
              ),
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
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
                            _arabicDateBadge(),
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
                tooltip: 'أداة التحضير الموحدة',
                onTap: () async {
                  await Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => UnifiedStudentAttendanceScreen(
                        studentId: _studentId,
                        studentName: _studentName,
                        studentGender: _studentGender,
                      ),
                    ),
                  );
                  _refreshLocalAttendanceCount();
                },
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
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) =>
                        NotificationsFullScreen(announcements: _announcements),
                  ),
                ),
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
                    builder: (_) =>
                        SettingsScreen(onSyncNow: _syncCloudDataSilently),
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

  /// الشريط الجانبي العائم: أيقونات ملونة فقط بدون أسماء وبدون أي تعتيم للشاشة
  Widget _buildYouTubeStyleFloatingIconsDock(
      Color cardBg, Color primary, bool isDark) {
    final tools = [
      {
        'icon': Icons.medical_services_rounded,
        'color': const Color(0xFF00897B),
        'tooltip': 'حقيبة الصيدلي الإكلينيكي',
        'onTap': () => Navigator.push(
              context,
              MaterialPageRoute(
                  builder: (_) => const ClinicalPharmacistBagScreen()),
            ),
      },
      {
        'icon': Icons.auto_stories_rounded,
        'color': const Color(0xFFF59E0B),
        'tooltip': 'حقيبة المراجعة ليلة الامتحان',
        'onTap': () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => ExamNightReviewBagScreen(
                  subjects: _subjects,
                  referenceCards: _referenceCards,
                ),
              ),
            ),
      },
      {
        'icon': Icons.calculate_rounded,
        'color': const Color(0xFF1E88E5),
        'tooltip': 'حاسبة المعدل التراكمي (GPA)',
        'onTap': () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const GpaScreen()),
            ),
      },
      {
        'icon': Icons.contact_phone_rounded,
        'color': const Color(0xFF8E24AA),
        'tooltip': 'دليل الطلاب والروابط المهمة',
        'onTap': () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const DirectoryScreen()),
            ),
      },
      {
        'icon': Icons.support_agent_rounded,
        'color': const Color(0xFF43A047),
        'tooltip': 'الدعم والأجهزة',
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
      left: 0,
      top: MediaQuery.of(context).size.height * 0.25,
      child: GestureDetector(
        onHorizontalDragEnd: (details) {
          if ((details.primaryVelocity ?? 0) > 100) {
            setState(() => _isSideDockExpanded = true);
          } else if ((details.primaryVelocity ?? 0) < -100) {
            setState(() => _isSideDockExpanded = false);
          }
        },
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            GestureDetector(
              onTap: () =>
                  setState(() => _isSideDockExpanded = !_isSideDockExpanded),
              child: Container(
                width: 24,
                height: 64,
                decoration: BoxDecoration(
                  color: (isDark ? const Color(0xFF1E293B) : Colors.white)
                      .withOpacity(0.95),
                  borderRadius:
                      const BorderRadius.horizontal(right: Radius.circular(14)),
                  boxShadow: [
                    BoxShadow(
                        color: Colors.black.withOpacity(0.14), blurRadius: 8),
                  ],
                  border: Border.all(color: primary.withOpacity(0.3)),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      _isSideDockExpanded
                          ? Icons.chevron_left_rounded
                          : Icons.chevron_right_rounded,
                      color: primary,
                      size: 20,
                    ),
                    const SizedBox(height: 2),
                    Container(
                      width: 4,
                      height: 4,
                      decoration: BoxDecoration(
                          color: primary.withOpacity(0.6),
                          shape: BoxShape.circle),
                    ),
                  ],
                ),
              ),
            ),
            AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              width: _isSideDockExpanded ? 58 : 0,
              clipBehavior: Clip.hardEdge,
              decoration: BoxDecoration(
                color: cardBg.withOpacity(0.97),
                borderRadius:
                    const BorderRadius.horizontal(right: Radius.circular(20)),
                boxShadow: _isSideDockExpanded
                    ? [
                        BoxShadow(
                            color: Colors.black.withOpacity(0.16),
                            blurRadius: 12,
                            offset: const Offset(2, 4))
                      ]
                    : [],
                border: _isSideDockExpanded
                    ? Border.all(color: primary.withOpacity(0.25))
                    : null,
              ),
              child: _isSideDockExpanded
                  ? Padding(
                      padding: const EdgeInsets.symmetric(
                          vertical: 8, horizontal: 6),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: tools.map((t) {
                          final color = t['color'] as Color;
                          return Padding(
                            padding: const EdgeInsets.symmetric(vertical: 5),
                            child: Tooltip(
                              message: t['tooltip'] as String,
                              child: InkWell(
                                borderRadius: BorderRadius.circular(12),
                                onTap: () {
                                  setState(() => _isSideDockExpanded = false);
                                  (t['onTap'] as VoidCallback)();
                                },
                                child: Container(
                                  width: 42,
                                  height: 42,
                                  decoration: BoxDecoration(
                                    color: color.withOpacity(0.16),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Icon(t['icon'] as IconData,
                                      color: color, size: 22),
                                ),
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

  /// التبويب الأول: الرئيسية (بدون شريط بحث)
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
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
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
                    subtitle:
                        AppPrefs.tr('اضغط لعرض التفاصيل', 'Tap for details'),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => MyAttendanceFullScreen(
                          subjects: _subjects,
                          attendanceRecords: _myAttendance,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
          ],

          Row(
            children: [
              Text(
                AppPrefs.tr('المواد الدراسية', 'Academic Subjects'),
                style:
                    const TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
              ),
              const Spacer(),
              IconButton(
                tooltip: AppPrefs.tr(
                    'أرشيف المستويات الدراسية', 'Levels Archive'),
                icon: Icon(Icons.inventory_2_rounded, color: primary),
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) =>
                        LevelsArchiveScreen(currentSubjects: _subjects),
                  ),
                ),
              ),
              IconButton(
                tooltip: AppPrefs.tr('تبديل طريقة العرض', 'Toggle Layout'),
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
                  Icon(Icons.menu_book_rounded,
                      size: 46, color: primary.withOpacity(0.5)),
                  const SizedBox(height: 10),
                  const Text(
                    'لا توجد مواد دراسية مضافة لهذا التخصص حالياً.\nاضغط على زر التحديث بالأعلى للمزامنة.',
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
              itemCount: orderedSubjects.length,
              itemBuilder: (_, idx) => _buildSubjectCard(
                  orderedSubjects[idx], cardBg, primary,
                  isGrid: true),
            )
          else
            ...orderedSubjects.map(
                (sub) => _buildSubjectCard(sub, cardBg, primary, isGrid: false)),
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
        ? rawOpts
            .split('\n')
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList()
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
                onTap: () => setState(() => _dismissedAnnouncementIds.add(annId)),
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
              final chosen = _userVotes[annId] == i;
              return GestureDetector(
                onTap: () => setState(() => _userVotes[annId] = i),
                child: Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: chosen
                        ? Colors.tealAccent.withOpacity(0.22)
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
                      if (chosen)
                        const Text('تم التصويت ✓',
                            style: TextStyle(
                                color: Colors.tealAccent,
                                fontSize: 11,
                                fontWeight: FontWeight.bold)),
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
              builder: (_) =>
                  SubjectScreen(subject: sub, defaultColor: vis.color),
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
                    const Icon(Icons.chevron_right_rounded, color: Colors.grey),
                  ],
                ),
        ),
      ),
    );
  }

  /// التبويب الثاني: الجدول الأسبوعي مع التمرير الأفقي لأيام الأسبوع من أعلى الشاشة
  Widget _buildScheduleTab(Color cardBg, Color primary) {
    final currentDay = _weekDays[_selectedScheduleDayIndex];
    final dayLectures = _schedules.where((s) {
      final d = (s['day_name'] ?? s['day'] ?? '').toString().trim();
      return d == currentDay;
    }).toList();

    return Column(
      children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragEnd: (details) {
            final vx = details.primaryVelocity ?? 0;
            if (vx.abs() < 120) return;
            setState(() {
              if (vx < 0) {
                _selectedScheduleDayIndex =
                    (_selectedScheduleDayIndex + 1).clamp(0, _weekDays.length - 1);
              } else {
                _selectedScheduleDayIndex =
                    (_selectedScheduleDayIndex - 1).clamp(0, _weekDays.length - 1);
              }
            });
          },
          child: SizedBox(
            height: 48,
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
                    style: TextStyle(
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
                          (lec['subject_name'] ?? 'محاضرة').toString(),
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        subtitle: Text(
                          '${lec['time_range'] ?? ''} • القاعة: ${lec['hall'] ?? '---'} • د. ${lec['doctor_name'] ?? '---'}',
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

  /// التبويب الثالث: التكاليف والواجبات
  Widget _buildAssignmentsTab(Color cardBg, Color primary) {
    if (_assignments.isEmpty) {
      return const Center(
        child: Text('لا توجد تكاليف أو واجبات نشطة حالياً ✓',
            style: TextStyle(color: Colors.grey, fontSize: 14.5)),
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
                      label: Text((item['subject_name'] ?? 'مادة').toString(),
                          style: TextStyle(
                              color: primary,
                              fontWeight: FontWeight.bold,
                              fontSize: 11.5)),
                      backgroundColor: primary.withOpacity(0.12),
                    ),
                    Text('التسليم: ${item['due_date'] ?? '---'}',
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

  /// التبويب الرابع: دردشة الدفعة بتجربة واتساب (رد بالاقتباس، تفاعل بالرموز، نسخ، وحذف)
  Widget _buildChatAndAssistantTab(Color cardBg, Color primary) {
    return Column(
      children: [
        Expanded(
          child: _chatMessages.isEmpty
              ? Center(
                  child: Text(
                    'ابدأ النقاش مع زملائك في $_departmentName (المستوى $_levelNumber)\nاسحب أو اضغط مطوّلاً على أي رسالة للرد أو التفاعل',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.grey, height: 1.5),
                  ),
                )
              : ListView.builder(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  itemCount: _chatMessages.length,
                  itemBuilder: (_, idx) {
                    final msg = _chatMessages[idx];
                    final msgId = (msg['id'] ?? idx).toString();
                    final isMe =
                        (msg['student_id'] ?? '').toString() == _studentId;
                    final rawText = (msg['message_text'] ?? '').toString();
                    final reaction = _messageReactions[msgId];

                    String? quoteHeader;
                    String displayBody = rawText;
                    if (rawText.startsWith('↪️ [')) {
                      final endIdx = rawText.indexOf(']\n');
                      if (endIdx != -1) {
                        quoteHeader = rawText.substring(3, endIdx);
                        displayBody = rawText.substring(endIdx + 2);
                      }
                    }

                    return Dismissible(
                      key: ValueKey('swipe_$msgId'),
                      direction: DismissDirection.startToEnd,
                      confirmDismiss: (_) async {
                        setState(() => _replyingToMessage = msg);
                        return false;
                      },
                      background: Container(
                        alignment: Alignment.centerRight,
                        padding: const EdgeInsets.only(right: 20),
                        child: Icon(Icons.reply_rounded, color: primary),
                      ),
                      child: GestureDetector(
                        onLongPress: () => _showWhatsAppMessageOptions(
                            msg, msgId, displayBody, isMe, cardBg, primary),
                        child: Align(
                          alignment: isMe
                              ? Alignment.centerRight
                              : Alignment.centerLeft,
                          child: Column(
                            crossAxisAlignment: isMe
                                ? CrossAxisAlignment.end
                                : CrossAxisAlignment.start,
                            children: [
                              Container(
                                constraints: BoxConstraints(
                                  maxWidth:
                                      MediaQuery.of(context).size.width * 0.78,
                                ),
                                margin: const EdgeInsets.only(bottom: 4),
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 14, vertical: 10),
                                decoration: BoxDecoration(
                                  color: isMe ? primary : cardBg,
                                  borderRadius: BorderRadius.only(
                                    topLeft: const Radius.circular(18),
                                    topRight: const Radius.circular(18),
                                    bottomLeft: Radius.circular(isMe ? 18 : 4),
                                    bottomRight: Radius.circular(isMe ? 4 : 18),
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withOpacity(0.04),
                                      blurRadius: 4,
                                      offset: const Offset(0, 1),
                                    ),
                                  ],
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    if (!isMe)
                                      Padding(
                                        padding:
                                            const EdgeInsets.only(bottom: 3),
                                        child: Text(
                                          (msg['sender_name'] ?? 'طالب')
                                              .toString(),
                                          style: TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.bold,
                                              color: primary),
                                        ),
                                      ),
                                    if (quoteHeader != null)
                                      Container(
                                        margin:
                                            const EdgeInsets.only(bottom: 6),
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 8, vertical: 5),
                                        decoration: BoxDecoration(
                                          color: isMe
                                              ? Colors.black12
                                              : primary.withOpacity(0.08),
                                          borderRadius:
                                              BorderRadius.circular(8),
                                          border: Border(
                                            right: BorderSide(
                                              color: isMe
                                                  ? Colors.tealAccent
                                                  : primary,
                                              width: 3,
                                            ),
                                          ),
                                        ),
                                        child: Text(
                                          quoteHeader,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            color: isMe
                                                ? Colors.white70
                                                : Colors.grey.shade700,
                                          ),
                                        ),
                                      ),
                                    Text(
                                      displayBody,
                                      style: TextStyle(
                                          color: isMe ? Colors.white : null,
                                          fontSize: 14,
                                          height: 1.4),
                                    ),
                                  ],
                                ),
                              ),
                              if (reaction != null)
                                Container(
                                  margin: const EdgeInsets.only(bottom: 6),
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: cardBg,
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                        color: Colors.grey.withOpacity(0.25)),
                                  ),
                                  child: Text(reaction,
                                      style: const TextStyle(fontSize: 13)),
                                )
                              else
                                const SizedBox(height: 4),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
        ),
        if (_replyingToMessage != null)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            color: primary.withOpacity(0.12),
            child: Row(
              children: [
                Icon(Icons.reply_rounded, color: primary, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'الرد على ${_replyingToMessage!['sender_name'] ?? 'طالب'}',
                        style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 11.5,
                            color: primary),
                      ),
                      Text(
                        (_replyingToMessage!['message_text'] ?? '').toString(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close_rounded, size: 18),
                  onPressed: () => setState(() => _replyingToMessage = null),
                ),
              ],
            ),
          ),
        Container(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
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
                    final rawInput = _chatCtrl.text.trim();
                    if (rawInput.isEmpty) return;

                    String finalMessage = rawInput;
                    if (_replyingToMessage != null) {
                      final sender =
                          (_replyingToMessage!['sender_name'] ?? 'طالب')
                              .toString();
                      final orig =
                          (_replyingToMessage!['message_text'] ?? '').toString();
                      finalMessage = '↪️ [$sender: $orig]\n$rawInput';
                    }

                    _chatCtrl.clear();
                    setState(() {
                      _replyingToMessage = null;
                      _chatMessages.add({
                        'id': DateTime.now().millisecondsSinceEpoch,
                        'student_id': _studentId,
                        'sender_name': _studentName,
                        'message_text': finalMessage,
                        'target_gender': _studentGender,
                        'college_code': _collegeCode,
                        'department_id': _departmentId,
                        'level_number': _levelNumber,
                      });
                    });
                    try {
                      await UniversityCloudRouter.activeClient
                          .from('public_messages')
                          .insert({
                        'student_id': _studentId,
                        'sender_name': _studentName,
                        'message_text': finalMessage,
                        'target_gender': _studentGender,
                        'college_code': _collegeCode,
                        'department_id': _departmentId,
                        'level_number': _levelNumber,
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

  void _showWhatsAppMessageOptions(
    Map<String, dynamic> msg,
    String msgId,
    String bodyText,
    bool isMe,
    Color cardBg,
    Color primary,
  ) {
    final emojis = ['❤️', '👍', '😂', '😮', '🤲', '👏'];
    showModalBottomSheet(
      context: context,
      backgroundColor: cardBg,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: emojis.map((em) {
                  return InkWell(
                    borderRadius: BorderRadius.circular(20),
                    onTap: () {
                      Navigator.pop(ctx);
                      setState(() => _messageReactions[msgId] = em);
                    },
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: Text(em, style: const TextStyle(fontSize: 26)),
                    ),
                  );
                }).toList(),
              ),
              const Divider(height: 20),
              ListTile(
                leading: Icon(Icons.reply_rounded, color: primary),
                title: const Text('رد على الرسالة',
                    style: TextStyle(fontWeight: FontWeight.bold)),
                onTap: () {
                  Navigator.pop(ctx);
                  setState(() => _replyingToMessage = msg);
                },
              ),
              ListTile(
                leading: const Icon(Icons.copy_rounded, color: Colors.blue),
                title: const Text('نسخ النص',
                    style: TextStyle(fontWeight: FontWeight.bold)),
                onTap: () {
                  Navigator.pop(ctx);
                  Clipboard.setData(ClipboardData(text: bodyText));
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                        content: Text('تم نسخ الرسالة ✓'),
                        duration: Duration(seconds: 2)),
                  );
                },
              ),
              if (isMe || _isAdmin || _isVipAdmin)
                ListTile(
                  leading: const Icon(Icons.delete_outline_rounded,
                      color: Colors.redAccent),
                  title: const Text('حذف الرسالة',
                      style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: Colors.redAccent)),
                  onTap: () async {
                    Navigator.pop(ctx);
                    setState(() => _chatMessages.remove(msg));
                    if (msg['id'] != null) {
                      try {
                        await UniversityCloudRouter.activeClient
                            .from('public_messages')
                            .delete()
                            .eq('id', msg['id']);
                      } catch (_) {}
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

/// ============================================================================
/// 1. شاشة أداة التحضير الموحدة الكاملة (QR + رادار البلوتوث + المقرر + نظري/عملي + كود 4 أرقام)
/// ============================================================================
class UnifiedStudentAttendanceScreen extends StatefulWidget {
  final String studentId;
  final String studentName;
  final String studentGender;

  const UnifiedStudentAttendanceScreen({
    super.key,
    required this.studentId,
    required this.studentName,
    required this.studentGender,
  });

  @override
  State<UnifiedStudentAttendanceScreen> createState() =>
      _UnifiedStudentAttendanceScreenState();
}

class _UnifiedStudentAttendanceScreenState
    extends State<UnifiedStudentAttendanceScreen> {
  final TextEditingController _pinCtrl = TextEditingController();
  List<Map<String, dynamic>> _courses = [];
  String _selectedCourse = 'PHAR-101 - صيدلة فيزيائية (Physical Pharmacy)';
  String _lectureType = 'نظري';
  bool _bluetoothActive = false;
  String? _detectedRadarSession;
  String? _detectedSupervisorName;
  StreamSubscription? _scanSub;

  @override
  void initState() {
    super.initState();
    _loadCoursesAndStartRadar();
  }

  @override
  void dispose() {
    _scanSub?.cancel();
    try {
      FlutterBluePlus.stopScan();
    } catch (_) {}
    _pinCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadCoursesAndStartRadar() async {
    final prefs = await SharedPreferences.getInstance();
    try {
      final raw = prefs.getString('cache_subjects_${widget.studentGender}');
      if (raw != null && raw.isNotEmpty) {
        final list = (jsonDecode(raw) as List)
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
        if (list.isNotEmpty && mounted) {
          setState(() {
            _courses = list;
            _selectedCourse = AppLocalizer.localizeSubjectName(list.first);
          });
        }
      }
    } catch (_) {}

    await _startBluetoothRadarScan();
  }

  Future<void> _startBluetoothRadarScan() async {
    try {
      final state = await FlutterBluePlus.adapterState.first;
      if (mounted) {
        setState(() => _bluetoothActive = state == BluetoothAdapterState.on);
      }
      if (state == BluetoothAdapterState.on) {
        await FlutterBluePlus.startScan(timeout: const Duration(seconds: 12));
        _scanSub?.cancel();
        _scanSub = FlutterBluePlus.scanResults.listen((results) {
          for (final r in results) {
            final advName = r.advertisementData.advName;
            if (advName.startsWith('SONAA_')) {
              if (mounted) {
                setState(() {
                  _detectedRadarSession = advName;
                  _detectedSupervisorName = 'مندوب القاعة (رادار البلوتوث)';
                });
              }
              break;
            }
          }
        });
      }
    } catch (_) {
      if (mounted) setState(() => _bluetoothActive = false);
    }
  }

  Future<void> _confirmAttendance({required String method, String? code}) async {
    final sessionId = _detectedRadarSession ??
        'SONAA_${DateTime.now().year}${DateTime.now().month.toString().padLeft(2, '0')}${DateTime.now().day.toString().padLeft(2, '0')}_${code ?? 'QR'}';

    await OfflineAttendanceService.instance.registerStudentLocally(
      sessionId: sessionId,
      studentId: widget.studentId,
      studentName: widget.studentName,
      recordedBy: _detectedSupervisorName ?? 'التحضير الذكي ($method)',
    );

    final prefs = await SharedPreferences.getInstance();
    List<Map<String, dynamic>> current = [];
    try {
      final raw = prefs.getString('cache_my_attendance');
      if (raw != null && raw.isNotEmpty) {
        current = (jsonDecode(raw) as List)
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
      }
    } catch (_) {}

    current.insert(0, {
      'session_code': sessionId,
      'subject_name': _selectedCourse,
      'lecture_type': _lectureType,
      'recorded_by': _detectedSupervisorName ?? 'التحضير الذكي ($method)',
      'timestamp': DateTime.now().toIso8601String(),
    });
    await prefs.setString('cache_my_attendance', jsonEncode(current));

    await AppSoundEffects.playAttendanceConfirmed();
    await NotificationService.instance.triggerStudentCheckedInNotification(
      sessionId: sessionId,
      subjectName: _selectedCourse,
      supervisorName: _detectedSupervisorName ?? 'نظام التحضير الموحد',
    );

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('✅ تم تسجيل حضورك في ($_selectedCourse - $_lectureType) بنجاح'),
        backgroundColor: Colors.green,
      ),
    );
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? AppPrefs.darkCardBg : Colors.white;
    const primary = AppPrefs.pharmaPrimary;

    final qrPayload = jsonEncode({
      'id': widget.studentId,
      'name': widget.studentName,
      'gender': widget.studentGender,
      'course': _selectedCourse,
      'type': _lectureType,
    });

    final courseOptions = _courses.isNotEmpty
        ? _courses.map((c) => AppLocalizer.localizeSubjectName(c)).toList()
        : ['PHAR-101 - صيدلة فيزيائية (Physical Pharmacy)'];

    if (!courseOptions.contains(_selectedCourse)) {
      _selectedCourse = courseOptions.first;
    }

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor:
            isDark ? AppPrefs.darkScaffoldBg : AppPrefs.pharmaScaffoldBg,
        appBar: AppBar(
          title: const Row(
            children: [
              Icon(Icons.radar_rounded, color: primary),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'أداة التحضير الموحدة (الرادار + الكود + QR)',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15.5),
                ),
              ),
            ],
          ),
          actions: [
            IconButton(
              tooltip: 'إعادة فحص البلوتوث',
              icon: const Icon(Icons.refresh_rounded),
              onPressed: _startBluetoothRadarScan,
            ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            // بطاقة التحضير الذكية (QR)
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: primary.withOpacity(0.08),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: primary.withOpacity(0.25)),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: QrImageView(
                      data: qrPayload,
                      version: QrVersions.auto,
                      size: 86,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'بطاقة التحضير الذكية (QR)',
                          style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 14.5,
                              color: primary),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${widget.studentName} (${widget.studentId})',
                          style: const TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 12.5),
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          'أبرز هذا الكود للمندوب لمسحه أو استخدم الرادار والكود بالأسفل (يعمل بدون إنترنت).',
                          style: TextStyle(fontSize: 11.5, color: Colors.grey),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 14),

            // شريط حالة رادار البلوتوث
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: _detectedRadarSession != null
                    ? Colors.green.withOpacity(0.14)
                    : (_bluetoothActive
                        ? Colors.teal.withOpacity(0.12)
                        : Colors.amber.withOpacity(0.16)),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: _detectedRadarSession != null
                      ? Colors.green
                      : (_bluetoothActive ? Colors.teal : Colors.amber.shade700),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    _detectedRadarSession != null
                        ? Icons.bluetooth_connected_rounded
                        : (_bluetoothActive
                            ? Icons.bluetooth_searching_rounded
                            : Icons.bluetooth_disabled_rounded),
                    color: _detectedRadarSession != null
                        ? Colors.green
                        : (_bluetoothActive
                            ? Colors.teal
                            : Colors.amber.shade800),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _detectedRadarSession != null
                          ? 'تم التقاط جلسة تحضير قريبة ($_detectedRadarSession)! اضغط للتأكيد الفوري.'
                          : (_bluetoothActive
                              ? 'رادار البلوتوث نشط ويبحث تلقائياً عن جلسة المندوب في القاعة...'
                              : 'شغّل زر البلوتوث في هاتفك للالتقاط التلقائي، أو أدخل الكود الرباعي بالأسفل.'),
                      style: const TextStyle(
                          fontSize: 12.5, fontWeight: FontWeight.w600),
                    ),
                  ),
                  if (_detectedRadarSession != null)
                    ElevatedButton(
                      style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.green,
                          foregroundColor: Colors.white),
                      onPressed: () =>
                          _confirmAttendance(method: 'رادار البلوتوث'),
                      child: const Text('تأكيد'),
                    ),
                ],
              ),
            ),

            const SizedBox(height: 16),

            // اختيار المقرر
            DropdownButtonFormField<String>(
              value: _selectedCourse,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: 'كود واسم المقرر',
                filled: true,
                fillColor: cardBg,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: const BorderSide(color: primary, width: 1.5),
                ),
              ),
              items: courseOptions
                  .map((c) => DropdownMenuItem(
                        value: c,
                        child: Text(c,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.bold)),
                      ))
                  .toList(),
              onChanged: (v) {
                if (v != null) setState(() => _selectedCourse = v);
              },
            ),

            const SizedBox(height: 14),

            // أزرار نظري / عملي
            Row(
              children: [
                Expanded(
                  child: _typeToggleBtn(
                    label: 'نظري',
                    selected: _lectureType == 'نظري',
                    onTap: () => setState(() => _lectureType = 'نظري'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _typeToggleBtn(
                    label: 'عملي',
                    selected: _lectureType == 'عملي',
                    onTap: () => setState(() => _lectureType = 'عملي'),
                  ),
                ),
              ],
            ),

            const SizedBox(height: 14),

            // حقل الكود المتغير (4 أرقام)
            TextField(
              controller: _pinCtrl,
              keyboardType: TextInputType.number,
              maxLength: 4,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                hintText: 'الكود المتغيّر (4 أرقام)',
                filled: true,
                fillColor: cardBg,
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16)),
              ),
            ),

            const SizedBox(height: 10),

            SizedBox(
              width: double.infinity,
              height: 50,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: primary,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16)),
                ),
                icon: const Icon(Icons.check_circle_rounded),
                label: const Text('تأكيد الحضور بالكود',
                    style:
                        TextStyle(fontWeight: FontWeight.bold, fontSize: 15.5)),
                onPressed: () {
                  final code = _pinCtrl.text.trim();
                  if (code.length < 4) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('يرجى إدخال الكود الرباعي المكون من 4 أرقام'),
                        backgroundColor: Colors.redAccent,
                      ),
                    );
                    return;
                  }
                  _confirmAttendance(method: 'الكود الرباعي', code: code);
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _typeToggleBtn({
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Container(
        height: 46,
        decoration: BoxDecoration(
          color: selected ? const Color(0xFF1565C0) : Colors.transparent,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected
                ? const Color(0xFF1565C0)
                : Colors.grey.withOpacity(0.4),
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (selected) ...[
              const Icon(Icons.check_rounded, color: Colors.white, size: 18),
              const SizedBox(width: 6),
            ],
            Text(
              label,
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: selected ? Colors.white : null,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// ============================================================================
/// 2. شاشة سجل حضوري الكاملة والمصنّفة حسب المواد الدراسية
/// ============================================================================
class MyAttendanceFullScreen extends StatelessWidget {
  final List<Map<String, dynamic>> subjects;
  final List<Map<String, dynamic>> attendanceRecords;

  const MyAttendanceFullScreen({
    super.key,
    required this.subjects,
    required this.attendanceRecords,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? AppPrefs.darkCardBg : Colors.white;
    const primary = AppPrefs.pharmaPrimary;

    final Map<String, List<Map<String, dynamic>>> grouped = {};
    for (final s in subjects) {
      final name = AppLocalizer.localizeSubjectName(s);
      grouped[name] = [];
    }

    for (final rec in attendanceRecords) {
      final subName = (rec['subject_name'] ?? '').toString().trim();
      String matchedKey = '';
      for (final k in grouped.keys) {
        if (subName.isNotEmpty &&
            (k.contains(subName) || subName.contains(k))) {
          matchedKey = k;
          break;
        }
      }
      if (matchedKey.isEmpty) {
        matchedKey = subName.isNotEmpty ? subName : 'محاضرات عامة';
        grouped.putIfAbsent(matchedKey, () => []);
      }
      grouped[matchedKey]!.add(rec);
    }

    final entries = grouped.entries.toList();

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor:
            isDark ? AppPrefs.darkScaffoldBg : AppPrefs.pharmaScaffoldBg,
        appBar: AppBar(
          title: Text(
            'سجل حضوري الموثّق (${attendanceRecords.length})',
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
          ),
        ),
        body: entries.isEmpty
            ? const Center(
                child: Text('لا توجد مواد أو سجلات حضور مسجلة بعد.'),
              )
            : ListView.builder(
                padding: const EdgeInsets.all(16),
                itemCount: entries.length,
                itemBuilder: (_, idx) {
                  final subjectName = entries[idx].key;
                  final recs = entries[idx].value;
                  final vis = AppPrefs.subjectVisuals(subjectName);

                  return Card(
                    color: cardBg,
                    margin: const EdgeInsets.only(bottom: 12),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(18)),
                    child: ExpansionTile(
                      leading: CircleAvatar(
                        backgroundColor: vis.color.withOpacity(0.14),
                        child: Icon(vis.icon, color: vis.color),
                      ),
                      title: Text(subjectName,
                          style: const TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 15)),
                      subtitle: Text(
                        'عدد مرات الحضور: ${recs.length} محاضرة',
                        style: TextStyle(
                          color: recs.isNotEmpty ? Colors.green : Colors.grey,
                          fontWeight: FontWeight.w600,
                          fontSize: 12.5,
                        ),
                      ),
                      children: recs.isEmpty
                          ? [
                              const Padding(
                                padding: EdgeInsets.all(14),
                                child: Text(
                                  'لم يتم تسجيل حضور في هذه المادة بعد.',
                                  style: TextStyle(color: Colors.grey),
                                ),
                              )
                            ]
                          : recs.map((r) {
                              final dateStr = (r['timestamp'] ?? '')
                                  .toString()
                                  .split('T')
                                  .first;
                              final lecType =
                                  (r['lecture_type'] ?? 'نظري').toString();
                              final by =
                                  (r['recorded_by'] ?? 'المندوب').toString();
                              return ListTile(
                                dense: true,
                                leading: const Icon(Icons.verified_rounded,
                                    color: Colors.green, size: 20),
                                title: Text(
                                  'محاضرة ($lecType) ${dateStr.isNotEmpty ? '• $dateStr' : ''}',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 13),
                                ),
                                subtitle: Text('بواسطة: $by',
                                    style: const TextStyle(fontSize: 11.5)),
                              );
                            }).toList(),
                    ),
                  );
                },
              ),
      ),
    );
  }
}

/// ============================================================================
/// 3. شاشة الإشعارات الكاملة
/// ============================================================================
class NotificationsFullScreen extends StatelessWidget {
  final List<Map<String, dynamic>> announcements;
  const NotificationsFullScreen({super.key, required this.announcements});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? AppPrefs.darkCardBg : Colors.white;
    const primary = AppPrefs.pharmaPrimary;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor:
            isDark ? AppPrefs.darkScaffoldBg : AppPrefs.pharmaScaffoldBg,
        appBar: AppBar(
          title: Text(
            'إشعارات الدفعة (${announcements.length})',
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
          ),
        ),
        body: announcements.isEmpty
            ? const Center(
                child: Text('لا توجد إشعارات جديدة حالياً.',
                    style: TextStyle(color: Colors.grey, fontSize: 15)),
              )
            : ListView.builder(
                padding: const EdgeInsets.all(16),
                itemCount: announcements.length,
                itemBuilder: (_, i) {
                  final a = announcements[i];
                  return Card(
                    color: cardBg,
                    margin: const EdgeInsets.only(bottom: 12),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(18)),
                    child: ListTile(
                      contentPadding: const EdgeInsets.all(14),
                      leading: CircleAvatar(
                        backgroundColor: primary.withOpacity(0.14),
                        child: const Icon(Icons.notifications_active_rounded,
                            color: primary),
                      ),
                      title: Text((a['title'] ?? '').toString(),
                          style: const TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 15)),
                      subtitle: Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(
                            (a['description'] ?? a['body'] ?? '').toString()),
                      ),
                    ),
                  );
                },
              ),
      ),
    );
  }
}

/// ============================================================================
/// 4. شاشة الدعم والأجهزة (بدون بطاقة حالة الجهاز، وصندوق المحادثات للمشرفين فقط)
/// ============================================================================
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
  List<Map<String, dynamic>> _teamMembers = [
    {'name': 'د. رامي حكمي', 'role': 'مطور التطبيق'},
  ];

  @override
  void initState() {
    super.initState();
    _loadTeam();
  }

  Future<void> _loadTeam() async {
    try {
      final row = await UniversityCloudRouter.activeClient
          .from('app_settings')
          .select('value')
          .eq('key', 'support_contacts')
          .maybeSingle();
      if (row != null && (row['value'] ?? '').toString().isNotEmpty) {
        final list = (jsonDecode(row['value'].toString()) as List)
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
        if (list.isNotEmpty && mounted) {
          setState(() => _teamMembers = list);
        }
      }
    } catch (_) {}
  }

  void _openDirectChatWithSupport(String recipientName) {
    final msgCtrl = TextEditingController();
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
              20, 20, 20, MediaQuery.of(ctx).viewInsets.bottom + 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('مراسلة $recipientName',
                  style: const TextStyle(
                      fontWeight: FontWeight.bold, fontSize: 16)),
              const SizedBox(height: 12),
              TextField(
                controller: msgCtrl,
                maxLines: 3,
                decoration: const InputDecoration(
                  hintText: 'اكتب رسالتك أو استفسارك هنا...',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                    backgroundColor: AppPrefs.pharmaPrimary,
                    foregroundColor: Colors.white),
                icon: const Icon(Icons.send_rounded),
                label: const Text('إرسال الرسالة'),
                onPressed: () async {
                  final q = msgCtrl.text.trim();
                  if (q.isEmpty) return;
                  Navigator.pop(ctx);
                  try {
                    await UniversityCloudRouter.activeClient
                        .from('assistant_inquiries')
                        .insert({
                      'student_id': widget.studentId,
                      'student_name': widget.studentName,
                      'gender': widget.studentGender,
                      'question_text': '[$recipientName] $q',
                      'status': 'pending',
                    });
                  } catch (_) {}
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('✅ تم إرسال رسالتك بنجاح'),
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
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? AppPrefs.darkCardBg : Colors.white;
    const primary = AppPrefs.pharmaPrimary;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor:
            isDark ? AppPrefs.darkScaffoldBg : AppPrefs.pharmaScaffoldBg,
        appBar: AppBar(
          title: const Text('الدعم والأجهزة',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
          actions: [
            IconButton(
              icon: const Icon(Icons.refresh_rounded),
              onPressed: _loadTeam,
            ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            // 1. بطاقة المساعد الذكي (روبوت الدعم)
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: cardBg,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: primary.withOpacity(0.25)),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: primary.withOpacity(0.14),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: const Icon(Icons.smart_toy_rounded,
                        color: primary, size: 26),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('المساعد الذكي (روبوت الدعم)',
                            style: TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 14.5)),
                        SizedBox(height: 3),
                        Text(
                          'إجابات فورية للأسئلة الشائعة وإرسال الاستفسارات المنظمة',
                          style: TextStyle(fontSize: 11.5, color: Colors.grey),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF1565C0),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14)),
                    ),
                    icon: const Icon(Icons.smart_toy_outlined, size: 17),
                    label: const Text('الروبوت',
                        style: TextStyle(fontWeight: FontWeight.bold)),
                    onPressed: () =>
                        _openDirectChatWithSupport('المساعد الذكي للدفعة'),
                  ),
                ],
              ),
            ),

            // 2. صندوق المحادثات الخاصة والردود (يظهر للمشرفين فقط ويُخفى عن الطلاب)
            if (widget.isAdmin) ...[
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: Colors.grey.withOpacity(0.2)),
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: primary.withOpacity(0.14),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: const Icon(Icons.forum_rounded,
                          color: primary, size: 26),
                    ),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('صندوق المحادثات الخاصة والردود',
                              style: TextStyle(
                                  fontWeight: FontWeight.bold, fontSize: 14.5)),
                          SizedBox(height: 3),
                          Text(
                            'عرض جميع محادثاتك الخاصة مع المطورين والمناديب والطلاب',
                            style:
                                TextStyle(fontSize: 11.5, color: Colors.grey),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF1565C0),
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14)),
                      ),
                      icon: const Icon(Icons.open_in_new_rounded, size: 17),
                      label: const Text('فتح',
                          style: TextStyle(fontWeight: FontWeight.bold)),
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const AdminStudentInboxScreen(),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],

            const SizedBox(height: 20),
            const Text(
              'فريق الدعم الفني والمطورين والمناديب',
              style: TextStyle(
                  fontWeight: FontWeight.bold, fontSize: 15, color: primary),
            ),
            const SizedBox(height: 10),

            ..._teamMembers.map((m) {
              final name = (m['name'] ?? 'د. رامي حكمي').toString();
              final role = (m['role'] ?? 'مطور التطبيق').toString();
              return Card(
                color: cardBg,
                margin: const EdgeInsets.only(bottom: 10),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18)),
                child: ListTile(
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  leading: CircleAvatar(
                    backgroundColor: primary.withOpacity(0.14),
                    child:
                        const Icon(Icons.support_agent_rounded, color: primary),
                  ),
                  title: Text(name,
                      style: const TextStyle(
                          fontWeight: FontWeight.bold, fontSize: 15)),
                  subtitle: Text(role,
                      style: const TextStyle(color: primary, fontSize: 12.5)),
                  trailing: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: primary,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12)),
                    ),
                    icon: const Icon(Icons.chat_rounded, size: 16),
                    label: const Text('محادثة',
                        style: TextStyle(fontWeight: FontWeight.bold)),
                    onPressed: () => _openDirectChatWithSupport(name),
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

/// شاشة صندوق رسائل الطلاب للمشرفين
class AdminStudentInboxScreen extends StatefulWidget {
  const AdminStudentInboxScreen({super.key});

  @override
  State<AdminStudentInboxScreen> createState() =>
      _AdminStudentInboxScreenState();
}

class _AdminStudentInboxScreenState extends State<AdminStudentInboxScreen> {
  List<Map<String, dynamic>> _threads = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadInbox();
  }

  Future<void> _loadInbox() async {
    setState(() => _loading = true);
    try {
      final rows = await UniversityCloudRouter.activeClient
          .from('assistant_inquiries')
          .select()
          .order('id', ascending: false);
      if (mounted) {
        setState(() {
          _threads =
              rows.map((e) => Map<String, dynamic>.from(e as Map)).toList();
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _openThreadReply(Map<String, dynamic> item) {
    final replyCtrl =
        TextEditingController(text: (item['admin_reply'] ?? '').toString());
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
              20, 20, 20, MediaQuery.of(ctx).viewInsets.bottom + 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '${item['student_name'] ?? 'طالب'}',
                style:
                    const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
              ),
              const SizedBox(height: 6),
              Text((item['question_text'] ?? '').toString()),
              const SizedBox(height: 12),
              TextField(
                controller: replyCtrl,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'اكتب الرد',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                    backgroundColor: AppPrefs.pharmaPrimary,
                    foregroundColor: Colors.white),
                icon: const Icon(Icons.send_rounded),
                label: const Text('إرسال الرد'),
                onPressed: () async {
                  Navigator.pop(ctx);
                  try {
                    await UniversityCloudRouter.activeClient
                        .from('assistant_inquiries')
                        .update({
                      'admin_reply': replyCtrl.text.trim(),
                      'status': 'answered',
                    }).eq('id', item['id']);
                  } catch (_) {}
                  _loadInbox();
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
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? AppPrefs.darkCardBg : Colors.white;
    const primary = AppPrefs.pharmaPrimary;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor:
            isDark ? AppPrefs.darkScaffoldBg : AppPrefs.pharmaScaffoldBg,
        appBar: AppBar(
          title: const Text('صندوق رسائل الطلاب',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _threads.isEmpty
                ? const Center(child: Text('لا توجد رسائل واردة حالياً'))
                : ListView.builder(
                    padding: const EdgeInsets.all(16),
                    itemCount: _threads.length,
                    itemBuilder: (_, i) {
                      final t = _threads[i];
                      return Card(
                        color: cardBg,
                        margin: const EdgeInsets.only(bottom: 10),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(18)),
                        child: ListTile(
                          leading: CircleAvatar(
                            backgroundColor: primary.withOpacity(0.14),
                            child: const Icon(Icons.person_rounded,
                                color: primary),
                          ),
                          title: Text(
                            (t['student_name'] ?? 'طالب').toString(),
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          subtitle: Text(
                            (t['question_text'] ?? '').toString(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: const Icon(Icons.chevron_left_rounded),
                          onTap: () => _openThreadReply(t),
                        ),
                      );
                    },
                  ),
        floatingActionButton: FloatingActionButton.extended(
          backgroundColor: primary,
          foregroundColor: Colors.white,
          icon: const Icon(Icons.add_comment_rounded),
          label: const Text('محادثة جديدة',
              style: TextStyle(fontWeight: FontWeight.bold)),
          onPressed: () {
            final idCtrl = TextEditingController();
            final msgCtrl = TextEditingController();
            showDialog(
              context: context,
              builder: (ctx) => Directionality(
                textDirection: TextDirection.rtl,
                child: AlertDialog(
                  title: const Text('بدء محادثة جديدة مع طالب'),
                  content: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextField(
                        controller: idCtrl,
                        decoration: const InputDecoration(
                            labelText: 'رقم القيد أو اسم الطالب'),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: msgCtrl,
                        decoration:
                            const InputDecoration(labelText: 'نص الرسالة'),
                      ),
                    ],
                  ),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: const Text('إلغاء')),
                    ElevatedButton(
                      onPressed: () async {
                        if (idCtrl.text.trim().isEmpty ||
                            msgCtrl.text.trim().isEmpty) return;
                        Navigator.pop(ctx);
                        try {
                          await UniversityCloudRouter.activeClient
                              .from('assistant_inquiries')
                              .insert({
                            'student_id': idCtrl.text.trim(),
                            'student_name': idCtrl.text.trim(),
                            'question_text': msgCtrl.text.trim(),
                            'status': 'answered',
                          });
                        } catch (_) {}
                        _loadInbox();
                      },
                      child: const Text('إرسال'),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// ============================================================================
/// 5. حقيبة الصيدلي الإكلينيكي (3 تبويبات: تصفية الكرياتينين، جرعات الأطفال، القيم المخبرية)
/// ============================================================================
class ClinicalPharmacistBagScreen extends StatefulWidget {
  const ClinicalPharmacistBagScreen({super.key});

  @override
  State<ClinicalPharmacistBagScreen> createState() =>
      _ClinicalPharmacistBagScreenState();
}

class _ClinicalPharmacistBagScreenState
    extends State<ClinicalPharmacistBagScreen> {
  final _ageCtrl = TextEditingController();
  final _weightCtrl = TextEditingController();
  final _scrCtrl = TextEditingController();
  bool _isFemale = false;
  double? _crclResult;

  final _childWeightCtrl = TextEditingController();
  final _dailyDoseCtrl = TextEditingController();
  final _freqCtrl = TextEditingController(text: '3');
  double? _totalDailyDose;
  double? _singleDose;

  final List<Map<String, String>> _labValues = const [
    {'name': 'Sodium (Na+)', 'range': '135 - 145 mEq/L'},
    {'name': 'Potassium (K+)', 'range': '3.5 - 5.0 mEq/L'},
    {'name': 'Serum Creatinine (SCr)', 'range': '0.6 - 1.2 mg/dL'},
    {'name': 'BUN', 'range': '7 - 20 mg/dL'},
    {'name': 'Fasting Blood Glucose', 'range': '70 - 100 mg/dL'},
    {'name': 'HbA1c (Normal)', 'range': 'Less than 5.7%'},
    {'name': 'Hemoglobin (Hb)', 'range': 'Male: 13.5-17.5 | Female: 12.0-16.0 g/dL'},
    {'name': 'WBC Count', 'range': '4,500 - 11,000 /µL'},
    {'name': 'Platelets', 'range': '150,000 - 450,000 /µL'},
    {'name': 'INR (Normal / Warfarin)', 'range': 'Normal: 0.8-1.1 | Therapeutic: 2.0-3.0'},
  ];

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? AppPrefs.darkCardBg : Colors.white;
    const primary = AppPrefs.pharmaPrimary;

    return DefaultTabController(
      length: 3,
      child: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          backgroundColor:
              isDark ? AppPrefs.darkScaffoldBg : AppPrefs.pharmaScaffoldBg,
          appBar: AppBar(
            title: const Text('حقيبة الصيدلي الإكلينيكي',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
            bottom: const TabBar(
              indicatorColor: primary,
              labelColor: primary,
              labelStyle: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5),
              tabs: [
                Tab(text: 'تصفية الكرياتينين'),
                Tab(text: 'جرعات الأطفال'),
                Tab(text: 'القيم المخبرية'),
              ],
            ),
          ),
          body: TabBarView(
            children: [
              // 1. Cockcroft-Gault Equation (CrCl)
              ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Card(
                    color: cardBg,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(20)),
                    child: Padding(
                      padding: const EdgeInsets.all(18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Align(
                            alignment: Alignment.centerLeft,
                            child: Text(
                              'Cockcroft-Gault Equation (CrCl)',
                              style: TextStyle(
                                  color: primary,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13.5),
                            ),
                          ),
                          const SizedBox(height: 14),
                          TextField(
                            controller: _ageCtrl,
                            keyboardType: TextInputType.number,
                            decoration: InputDecoration(
                              labelText: 'العمر (سنة)',
                              border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(14)),
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: _weightCtrl,
                            keyboardType: TextInputType.number,
                            decoration: InputDecoration(
                              labelText: 'الوزن (kg)',
                              border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(14)),
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: _scrCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            decoration: InputDecoration(
                              labelText: 'Serum Creatinine (mg/dL)',
                              border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(14)),
                            ),
                          ),
                          const SizedBox(height: 10),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('أنثى (Female x 0.85)',
                                style: TextStyle(fontWeight: FontWeight.bold)),
                            value: _isFemale,
                            activeColor: primary,
                            onChanged: (v) => setState(() => _isFemale = v),
                          ),
                          const SizedBox(height: 12),
                          SizedBox(
                            height: 48,
                            child: ElevatedButton(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: primary,
                                foregroundColor: Colors.white,
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14)),
                              ),
                              onPressed: () {
                                final age =
                                    double.tryParse(_ageCtrl.text.trim()) ?? 0;
                                final wt =
                                    double.tryParse(_weightCtrl.text.trim()) ??
                                        0;
                                final scr =
                                    double.tryParse(_scrCtrl.text.trim()) ?? 0;
                                if (age > 0 && wt > 0 && scr > 0) {
                                  double val =
                                      ((140 - age) * wt) / (72 * scr);
                                  if (_isFemale) val *= 0.85;
                                  setState(() => _crclResult = val);
                                }
                              },
                              child: const Text('حساب تصفية الكرياتينين',
                                  style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 15)),
                            ),
                          ),
                          if (_crclResult != null) ...[
                            const SizedBox(height: 16),
                            Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: primary.withOpacity(0.12),
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: Text(
                                'CrCl = ${_crclResult!.toStringAsFixed(2)} mL/min',
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.bold,
                                    color: primary),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              ),

              // 2. حاسبة جرعات الأطفال حسب الوزن
              ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Card(
                    color: cardBg,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(20)),
                    child: Padding(
                      padding: const EdgeInsets.all(18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Text(
                            'حاسبة جرعات الأطفال حسب الوزن',
                            style: TextStyle(
                                color: primary,
                                fontWeight: FontWeight.bold,
                                fontSize: 14.5),
                          ),
                          const SizedBox(height: 14),
                          TextField(
                            controller: _childWeightCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            decoration: InputDecoration(
                              labelText: 'وزن الطفل (kg)',
                              border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(14)),
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: _dailyDoseCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            decoration: InputDecoration(
                              labelText: 'الجرعة اليومية (mg/kg/day)',
                              border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(14)),
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: _freqCtrl,
                            keyboardType: TextInputType.number,
                            decoration: InputDecoration(
                              labelText: 'عدد الجرعات في اليوم (مثلاً: 3)',
                              border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(14)),
                            ),
                          ),
                          const SizedBox(height: 14),
                          SizedBox(
                            height: 48,
                            child: ElevatedButton(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: primary,
                                foregroundColor: Colors.white,
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14)),
                              ),
                              onPressed: () {
                                final w = double.tryParse(
                                        _childWeightCtrl.text.trim()) ??
                                    0;
                                final d = double.tryParse(
                                        _dailyDoseCtrl.text.trim()) ??
                                    0;
                                final f =
                                    int.tryParse(_freqCtrl.text.trim()) ?? 1;
                                if (w > 0 && d > 0 && f > 0) {
                                  setState(() {
                                    _totalDailyDose = w * d;
                                    _singleDose = (w * d) / f;
                                  });
                                }
                              },
                              child: const Text('حساب الجرعة',
                                  style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 15)),
                            ),
                          ),
                          if (_totalDailyDose != null && _singleDose != null) ...[
                            const SizedBox(height: 16),
                            Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: primary.withOpacity(0.12),
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: Column(
                                children: [
                                  Text(
                                    'الجرعة اليومية الكلية: ${_totalDailyDose!.toStringAsFixed(1)} mg/day',
                                    style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        color: primary,
                                        fontSize: 15),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    'الجرعة الواحدة: ${_singleDose!.toStringAsFixed(1)} mg لكل مرة',
                                    style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 14),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              ),

              // 3. القيم المخبرية
              ListView.builder(
                padding: const EdgeInsets.all(16),
                itemCount: _labValues.length,
                itemBuilder: (_, i) {
                  final lab = _labValues[i];
                  return Card(
                    color: cardBg,
                    margin: const EdgeInsets.only(bottom: 10),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16)),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 14),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Flexible(
                            child: Directionality(
                              textDirection: TextDirection.ltr,
                              child: Text(
                                lab['range']!,
                                style: const TextStyle(
                                    color: primary,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 12.5),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Directionality(
                            textDirection: TextDirection.ltr,
                            child: Text(
                              lab['name']!,
                              style: const TextStyle(
                                  fontWeight: FontWeight.bold, fontSize: 13.5),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// ============================================================================
/// 6. حقيبة المراجعة ليلة الامتحان (3 تبويبات: مرجع المواد، أسئلة مفضلة، ملفات مفضلة)
/// ============================================================================
class ExamNightReviewBagScreen extends StatefulWidget {
  final List<Map<String, dynamic>> subjects;
  final List<Map<String, dynamic>> referenceCards;

  const ExamNightReviewBagScreen({
    super.key,
    required this.subjects,
    required this.referenceCards,
  });

  @override
  State<ExamNightReviewBagScreen> createState() =>
      _ExamNightReviewBagScreenState();
}

class _ExamNightReviewBagScreenState extends State<ExamNightReviewBagScreen> {
  List<Map<String, dynamic>> _favQuestions = [];
  List<Map<String, dynamic>> _favMaterials = [];
  Map<String, String> _offlinePaths = {};

  @override
  void initState() {
    super.initState();
    _loadFavorites();
  }

  Future<void> _loadFavorites() async {
    final prefs = await SharedPreferences.getInstance();
    final favQs = <Map<String, dynamic>>[];
    final favMs = <Map<String, dynamic>>[];
    final paths = <String, String>{};

    for (final s in widget.subjects) {
      final sid = (s['id'] ?? '').toString();
      if (sid.isEmpty) continue;

      final fMIds = (prefs.getStringList('fav_m_$sid') ?? []).toSet();
      final fQIds = (prefs.getStringList('fav_q_$sid') ?? []).toSet();

      try {
        final rawPaths = jsonDecode(
                prefs.getString('offline_files_map_$sid') ?? '{}')
            as Map<String, dynamic>;
        rawPaths.forEach((k, v) => paths[k] = v.toString());
      } catch (_) {}

      try {
        final mats =
            jsonDecode(prefs.getString('cache_materials_$sid') ?? '[]') as List;
        for (final m in mats) {
          final map = Map<String, dynamic>.from(m as Map);
          final mid = (map['id'] ?? map['title']).toString();
          if (fMIds.contains(mid)) {
            favMs.add(map);
          }
        }
      } catch (_) {}

      try {
        final qs =
            jsonDecode(prefs.getString('cache_questions_$sid') ?? '[]') as List;
        for (final q in qs) {
          final map = Map<String, dynamic>.from(q as Map);
          final qid = (map['id'] ?? map['question_text']).toString();
          if (fQIds.contains(qid)) {
            favQs.add(map);
          }
        }
      } catch (_) {}
    }

    if (mounted) {
      setState(() {
        _favQuestions = favQs;
        _favMaterials = favMs;
        _offlinePaths = paths;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? AppPrefs.darkCardBg : Colors.white;
    const primary = AppPrefs.pharmaPrimary;

    return DefaultTabController(
      length: 3,
      child: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          backgroundColor:
              isDark ? AppPrefs.darkScaffoldBg : AppPrefs.pharmaScaffoldBg,
          appBar: AppBar(
            title: const Text('حقيبة المراجعة ليلة الامتحان',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
            bottom: TabBar(
              indicatorColor: primary,
              labelColor: primary,
              labelStyle:
                  const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5),
              tabs: [
                const Tab(text: 'مرجع المواد'),
                Tab(text: 'أسئلة مفضلة (${_favQuestions.length})'),
                Tab(text: 'ملفات مفضلة (${_favMaterials.length})'),
              ],
            ),
          ),
          body: TabBarView(
            children: [
              // 1. مرجع المواد
              ListView.builder(
                padding: const EdgeInsets.all(16),
                itemCount: widget.subjects.length,
                itemBuilder: (_, idx) {
                  final sub = widget.subjects[idx];
                  final sName = AppLocalizer.localizeSubjectName(sub);
                  final vis = AppPrefs.subjectVisuals(sName);
                  final matchingRefs = widget.referenceCards.where((r) {
                    final t = '${r['title'] ?? ''} ${r['subject_name'] ?? ''}';
                    return t.contains(sName);
                  }).toList();

                  return Card(
                    color: cardBg,
                    margin: const EdgeInsets.only(bottom: 10),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(18)),
                    child: ExpansionTile(
                      leading: Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: vis.color.withOpacity(0.14),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(vis.icon, color: vis.color),
                      ),
                      title: Text(sName,
                          style: const TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 15)),
                      subtitle: Text(
                        matchingRefs.isEmpty
                            ? 'لا توجد بطاقات مرجعية مضافة بعد'
                            : '${matchingRefs.length} بطاقة مرجعية',
                        style:
                            const TextStyle(fontSize: 11.5, color: Colors.grey),
                      ),
                      children: matchingRefs
                          .map((r) => ListTile(
                                title: Text((r['title'] ?? '').toString(),
                                    style: const TextStyle(
                                        fontWeight: FontWeight.bold)),
                                subtitle:
                                    Text((r['content'] ?? '').toString()),
                              ))
                          .toList(),
                    ),
                  );
                },
              ),

              // 2. أسئلة مفضلة
              _favQuestions.isEmpty
                  ? const Center(
                      child: Text('لا توجد أسئلة مفضلة محفوظة بعد',
                          style: TextStyle(color: Colors.grey)))
                  : ListView.builder(
                      padding: const EdgeInsets.all(16),
                      itemCount: _favQuestions.length,
                      itemBuilder: (_, i) {
                        final q = _favQuestions[i];
                        final List<dynamic> opts = q['options'] is String
                            ? jsonDecode(q['options'])
                            : (q['options'] ?? []);
                        final int cIdx = q['correct_index'] ?? 0;
                        final ans = (cIdx >= 0 && cIdx < opts.length)
                            ? opts[cIdx].toString()
                            : '';
                        return Card(
                          color: cardBg,
                          margin: const EdgeInsets.only(bottom: 10),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16)),
                          child: ListTile(
                            title: Text((q['question_text'] ?? '').toString(),
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold, fontSize: 14)),
                            subtitle: Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: Text('✅ $ans',
                                  style: const TextStyle(
                                      color: Colors.green,
                                      fontWeight: FontWeight.bold)),
                            ),
                          ),
                        );
                      },
                    ),

              // 3. ملفات مفضلة (تُفتح في العارض العام الموحد WpsStyleDocumentViewerScreen)
              _favMaterials.isEmpty
                  ? const Center(
                      child: Text('لا توجد ملفات مفضلة محفوظة بعد',
                          style: TextStyle(color: Colors.grey)))
                  : ListView.builder(
                      padding: const EdgeInsets.all(16),
                      itemCount: _favMaterials.length,
                      itemBuilder: (_, i) {
                        final m = _favMaterials[i];
                        final mid = (m['id'] ?? m['title']).toString();
                        final title = (m['title'] ?? '').toString();
                        final url = (m['file_url'] ?? '').toString();
                        final fType =
                            (m['file_type'] ?? 'pdf').toString().toLowerCase();
                        final localPath = _offlinePaths[mid];

                        return Card(
                          color: cardBg,
                          margin: const EdgeInsets.only(bottom: 10),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16)),
                          child: ListTile(
                            leading: const Icon(Icons.star_rounded,
                                color: Colors.amber),
                            title: Text(title,
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold)),
                            subtitle: Text(fType.toUpperCase()),
                            trailing: const Icon(Icons.auto_stories_rounded,
                                color: primary),
                            onTap: () {
                              WpsStyleDocumentViewerScreen.openAnyFile(
                                context,
                                title: title,
                                extension: fType,
                                fileUrl: url,
                                localFilePath: localPath,
                                accentColor: primary,
                              );
                            },
                          ),
                        );
                      },
                    ),
            ],
          ),
        ),
      ),
    );
  }
}
