import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../services/notification_service.dart';
import '../services/offline_attendance_service.dart';

/// الشاشة الرئيسية الموحدة (المحطات 2، 3، 6):
/// - مزامنة تلقائية عند الفتح والعودة دون تعليق
/// - السحب الذكي من الأسفل للتنقل بين التبويبات الـ 4، ومن الأعلى داخل الجدول للتنقل بين الأيام
/// - جولة تعريفية لمرة واحدة عند الدخول الأول (انزلاق لتبديل الصفحة + التالي) بدون إعادة من الإعدادات
/// - إزالة أي نص أو صلاحية تلقائية مخصصة في الرئيسية
/// - إغلاق فعلي وآمن للتطبيق عند تأكيد الخروج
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
  int _selectedTabIndex = 0; // 0: الرئيسية، 1: الجدول، 2: التكاليف، 3: الدردشة
  int _selectedScheduleDayIndex = 0;
  bool _isSyncing = false;
  String _studentName = '';
  bool _isAdmin = false;

  // الجولة التعليمية لمرة واحدة فقط
  bool _showFirstTimeTutorial = false;
  int _tutorialStep = 0;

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
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _syncCloudDataSilently();
    }
  }

  Future<void> _initHomeData() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _studentName = prefs.getString('student_name') ?? 'طالب صناع الدواء';
      _isAdmin = prefs.getBool('is_admin') ?? false;
      _showFirstTimeTutorial =
          prefs.getBool('show_first_time_tutorial') ?? false;
    });

    await _syncCloudDataSilently();
  }

  void _handleDeepLink(Map<String, dynamic> payload) {
    final target = payload['resolved_target']?.toString() ?? '';
    if (target == 'admin_radar_screen') {
      widget.onOpenAdminRadar();
    } else if (target == 'student_fast_attendance_sheet') {
      widget.onOpenUnifiedAttendance();
    }
  }

  /// مزامنة سحابية تلقائية معزولة لكل جدول حتى لا يتوقف التحديث
  Future<void> _syncCloudDataSilently() async {
    if (_isSyncing) return;
    setState(() => _isSyncing = true);

    try {
      final client = Supabase.instance.client;
      await Future.wait([
        client
            .from('subjects')
            .select()
            .timeout(const Duration(seconds: 8))
            .catchError((_) => <dynamic>[]),
        client
            .from('announcements')
            .select()
            .timeout(const Duration(seconds: 8))
            .catchError((_) => <dynamic>[]),
        client
            .from('schedules')
            .select()
            .timeout(const Duration(seconds: 8))
            .catchError((_) => <dynamic>[]),
      ]);
    } finally {
      if (mounted) {
        setState(() => _isSyncing = false);
      }
    }
  }

  Future<void> _completeFirstTimeTutorial() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('show_first_time_tutorial', false);
    if (mounted) {
      setState(() => _showFirstTimeTutorial = false);
    }
  }

  /// المحطة السادسة: تأكيد الخروج وحفظ الحالة والإغلاق الفعلي للتطبيق
  Future<bool> _onWillPopExit() async {
    final shouldExit = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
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
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
          'last_clean_exit_at', DateTime.now().toIso8601String());
      await SystemNavigator.pop();
      exit(0);
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    return WillPopScope(
      onWillPop: _onWillPopExit,
      child: Directionality(
        textDirection: TextDirection.rtl,
        child: Stack(
          children: [
            Scaffold(
              appBar: AppBar(
                title: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'أهلاً، ${_studentName.split(' ').first}',
                      style: const TextStyle(
                          fontSize: 17, fontWeight: FontWeight.bold),
                    ),
                    const Text(
                      'دفعة 39 صيدلة (صناع الدواء)',
                      style: TextStyle(fontSize: 12),
                    ),
                  ],
                ),
                actions: [
                  IconButton(
                    icon: const Icon(Icons.radar_rounded),
                    tooltip: 'أداة التحضير الموحدة',
                    onPressed: widget.onOpenUnifiedAttendance,
                  ),
                  IconButton(
                    icon: const Icon(Icons.sync_rounded),
                    tooltip: 'مزامنة',
                    onPressed: _syncCloudDataSilently,
                  ),
                  if (_isAdmin)
                    IconButton(
                      icon: const Icon(Icons.admin_panel_settings_rounded),
                      tooltip: 'لوحة الإدارة',
                      onPressed: widget.onOpenAdminPanel,
                    ),
                ],
                bottom: _isSyncing
                    ? const PreferredSize(
                        preferredSize: Size.fromHeight(3),
                        child: LinearProgressIndicator(minHeight: 3),
                      )
                    : null,
              ),
              body: Column(
                children: [
                  Expanded(
                    child: _buildActiveTabBody(),
                  ),
                  // منطقة السحب الذكي من أسفل الشاشة للتنقل بين التبويبات الأربعة
                  GestureDetector(
                    onHorizontalDragEnd: (details) {
                      final velocity = details.primaryVelocity ?? 0;
                      if (velocity < -200 && _selectedTabIndex < 3) {
                        setState(() => _selectedTabIndex++);
                      } else if (velocity > 200 && _selectedTabIndex > 0) {
                        setState(() => _selectedTabIndex--);
                      }
                    },
                    child: NavigationBar(
                      selectedIndex: _selectedTabIndex,
                      onDestinationSelected: (idx) =>
                          setState(() => _selectedTabIndex = idx),
                      destinations: const [
                        NavigationDestination(
                          icon: Icon(Icons.home_outlined),
                          selectedIcon: Icon(Icons.home_rounded),
                          label: 'الرئيسية',
                        ),
                        NavigationDestination(
                          icon: Icon(Icons.calendar_month_outlined),
                          selectedIcon: Icon(Icons.calendar_month_rounded),
                          label: 'الجدول',
                        ),
                        NavigationDestination(
                          icon: Icon(Icons.assignment_outlined),
                          selectedIcon: Icon(Icons.assignment_rounded),
                          label: 'التكاليف',
                        ),
                        NavigationDestination(
                          icon: Icon(Icons.chat_bubble_outline_rounded),
                          selectedIcon: Icon(Icons.chat_bubble_rounded),
                          label: 'الدردشة',
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (_showFirstTimeTutorial) _buildFirstTimeTutorialOverlay(),
          ],
        ),
      ),
    );
  }

  Widget _buildActiveTabBody() {
    if (_selectedTabIndex == 1) {
      // تبويب الجدول: السحب من أعلى الشاشة للتنقل بين أيام الأسبوع
      return Column(
        children: [
          GestureDetector(
            onHorizontalDragEnd: (details) {
              final velocity = details.primaryVelocity ?? 0;
              if (velocity < -200 &&
                  _selectedScheduleDayIndex < _weekDays.length - 1) {
                setState(() => _selectedScheduleDayIndex++);
              } else if (velocity > 200 && _selectedScheduleDayIndex > 0) {
                setState(() => _selectedScheduleDayIndex--);
              }
            },
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
              color: const Color(0xFF1565C0).withOpacity(0.08),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Icon(Icons.swipe_rounded,
                      size: 18, color: Color(0xFF1565C0)),
                  Text(
                    'جدول يوم ${_weekDays[_selectedScheduleDayIndex]} (اسحب أعلى الشاشة للتبديل)',
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF1565C0),
                    ),
                  ),
                  const SizedBox(width: 18),
                ],
              ),
            ),
          ),
          Expanded(
            child: Center(
              child: Text(
                'محاضرات يوم ${_weekDays[_selectedScheduleDayIndex]}',
                style: const TextStyle(fontSize: 18),
              ),
            ),
          ),
        ],
      );
    }

    final titles = [
      'المواد الدراسية والأرشيف',
      'الجدول',
      'التكاليف والواجبات',
      'دردشة الدفعة والمساعد الذكي',
    ];
    return Center(
      child: Text(
        titles[_selectedTabIndex],
        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
      ),
    );
  }

  /// الجولة التعليمية لمرة واحدة عند الدخول الأول فقط (بأسلوب انزلاق لتبديل الصفحة + التالي)
  Widget _buildFirstTimeTutorialOverlay() {
    final steps = [
      {
        'icon': Icons.swipe_rounded,
        'title': 'انزلاق لتبديل الصفحة',
        'desc':
            'اسحب بإصبعك يميناً ويساراً في أسفل الشاشة للتنقل السريع بين التبويبات الأربعة، وفي أعلى شاشة الجدول للتنقل بين الأيام.',
      },
      {
        'icon': Icons.radar_rounded,
        'title': 'أداة التحضير الموحدة',
        'desc':
            'من الأعلى يمكنك فتح الرادار أو الباركود QR لتسجيل حضورك بدون إنترنت داخل القاعة.',
      },
      {
        'icon': Icons.folder_special_rounded,
        'title': 'المواد وأرشيف المستويات',
        'desc':
            'تصفح موادك وملفاتك واحتفظ بأرشيف مستواك الدراسي كاملاً على هاتفك.',
      },
    ];

    final current = steps[_tutorialStep];

    return Container(
      color: Colors.black.withOpacity(0.78),
      alignment: Alignment.center,
      padding: const EdgeInsets.all(24),
      child: Material(
        color: const Color(0xFF263238),
        borderRadius: BorderRadius.circular(22),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(current['icon'] as IconData,
                  size: 64, color: Colors.lightBlueAccent),
              const SizedBox(height: 16),
              Text(
                current['title'] as String,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                current['desc'] as String,
                textAlign: TextAlign.center,
                style: const TextStyle(
                    color: Colors.white70, fontSize: 14.5, height: 1.5),
              ),
              const SizedBox(height: 24),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  TextButton(
                    onPressed: _completeFirstTimeTutorial,
                    child: const Text('تخطي',
                        style: TextStyle(color: Colors.white60)),
                  ),
                  ElevatedButton(
                    onPressed: () {
                      if (_tutorialStep < steps.length - 1) {
                        setState(() => _tutorialStep++);
                      } else {
                        _completeFirstTimeTutorial();
                      }
                    },
                    child: Text(
                        _tutorialStep < steps.length - 1 ? 'التالي' : 'ابدأ الآن'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
