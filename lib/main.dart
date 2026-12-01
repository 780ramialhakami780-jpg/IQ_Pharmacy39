import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'services/notification_service.dart';
import 'screens/onboarding_registration_screen.dart';
import 'screens/home_screen.dart';
import 'screens/admin_panel_screen.dart';

import 'attendance_radar.dart';
import 'gpa_screen.dart';
import 'directory_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Supabase.initialize(
    url: 'YOUR_SUPABASE_URL',
    anonKey: 'YOUR_SUPABASE_ANON_KEY',
  );

  await NotificationService.instance.initialize();

  final prefs = await SharedPreferences.getInstance();
  final bool isLoggedIn = prefs.getBool('is_logged_in') ?? false;
  final bool isDarkMode = prefs.getBool('dark_mode') ?? false;

  runApp(
    SonaaAlDawaApp(
      isLoggedIn: isLoggedIn,
      initialDarkMode: isDarkMode,
    ),
  );
}

class SonaaAlDawaApp extends StatefulWidget {
  final bool isLoggedIn;
  final bool initialDarkMode;

  const SonaaAlDawaApp({
    super.key,
    required this.isLoggedIn,
    required this.initialDarkMode,
  });

  @override
  State<SonaaAlDawaApp> createState() => _SonaaAlDawaAppState();
}

class _SonaaAlDawaAppState extends State<SonaaAlDawaApp> {
  late bool _isLoggedIn;
  late bool _isDarkMode;

  @override
  void initState() {
    super.initState();
    _isLoggedIn = widget.isLoggedIn;
    _isDarkMode = widget.initialDarkMode;
  }

  Future<void> _handleRegistrationCompleted() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _isLoggedIn = true;
      _isDarkMode = prefs.getBool('dark_mode') ?? _isDarkMode;
    });
  }

  void _openAdminPanel(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => const AdminPanelSelectorScreen(),
      ),
    );
  }

  void _openUnifiedAttendance(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => const StudentFastAttendanceSheet(),
      ),
    );
  }

  void _openAdminRadar(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => const AdminRadarScreen(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: NotificationService.navigatorKey,
      debugShowCheckedModeBanner: false,
      title: 'صناع الدواء - دفعة 39 صيدلة',
      themeMode: _isDarkMode ? ThemeMode.dark : ThemeMode.light,
      theme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: const Color(0xFF1565C0),
        brightness: Brightness.light,
      ),
      darkTheme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: const Color(0xFF1565C0),
        brightness: Brightness.dark,
      ),
      routes: {
        '/admin': (_) => const AdminPanelSelectorScreen(),
        '/attendance': (_) => const StudentFastAttendanceSheet(),
        '/admin-radar': (_) => const AdminRadarScreen(),
        '/gpa': (_) => const GpaScreen(),
        '/directory': (_) => const DirectoryScreen(),
      },
      home: !_isLoggedIn
          ? OnboardingRegistrationScreen(
              onCompleted: _handleRegistrationCompleted,
            )
          : Builder(
              builder: (innerContext) => HomeScreen(
                onOpenAdminPanel: () => _openAdminPanel(innerContext),
                onOpenUnifiedAttendance: () =>
                    _openUnifiedAttendance(innerContext),
                onOpenAdminRadar: () => _openAdminRadar(innerContext),
              ),
            ),
    );
  }
}
