import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:google_fonts/google_fonts.dart';

class AppPrefs {
  static final themeNotifier = ValueNotifier<ThemeMode>(ThemeMode.light);
  static final localeNotifier = ValueNotifier<Locale>(const Locale('ar'));
  static final settingsNotifier = ValueNotifier<int>(0);

  static const Color pharmaPrimary = Color(0xFF00796B);
  static const Color pharmaScaffoldBg = Color(0xFFF4F8F7);
  static const Color darkScaffoldBg = Color(0xFF0F172A);
  static const Color darkCardBg = Color(0xFF1E293B);

  static String themePreset = 'light';
  static String wallpaperType = 'none';
  static String wallpaperValue = '';
  static double wallpaperDim = 0.35;

  static String fontFamily = 'system';
  static double fontScale = 1.0;
  static List<Map<String, dynamic>> customCloudFonts = [];
  static List<Map<String, dynamic>> customCloudWallpapers = [];
  static List<Map<String, dynamic>> customCloudRingtones = [];

  static bool subjectsGrid = false;
  static List<String> subjectOrder = [];
  static String activeLevelLabel = 'المستوى الأول — الفصل الثاني';

  static double cardRadius = 16.0;
  static bool showAnnouncements = true;
  static bool showQuickCards = true;
  static bool quizHaptics = true;
  static bool dataSaver = false;

  static String notificationSound = 'default';
  static String notificationSoundName = 'نغمة النظام الافتراضية';
  static bool vibrationEnabled = true;
  static bool notifyAll = true;
  static bool notifyAcademic = true;
  static bool notifyPrivate = true;
  static bool muteBatchChat = false;
  static int dhikrIntervalMinutes = 15;

  static String appLockType = 'none'; // 'none' | 'biometric' | 'pin' | 'pattern' | 'password'
  static bool pinEnabled = false;
  static String appPin = '';
  static String appPattern = '';
  static String appPassword = '';
  static bool biometricEnabled = false;

  static bool get isEnglish => localeNotifier.value.languageCode == 'en';
  static bool get isDark => themePreset == 'dark';
  static bool get hasActiveWallpaper =>
      wallpaperType != 'none' && wallpaperValue.trim().isNotEmpty;

  static String tr(String ar, String en) => isEnglish ? en : ar;

  static void _notify() {
    settingsNotifier.value++;
  }

  static Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final lang = prefs.getString('lang_code') ?? 'ar';
    localeNotifier.value = Locale(lang);

    themePreset = prefs.getString('theme_preset') ?? 'light';
    themeNotifier.value = themePreset == 'dark' ? ThemeMode.dark : ThemeMode.light;

    wallpaperType = prefs.getString('wallpaper_type') ?? 'none';
    wallpaperValue = prefs.getString('wallpaper_value') ?? '';
    wallpaperDim = (prefs.getDouble('wallpaper_dim') ?? 0.35).clamp(0.0, 0.95);

    fontFamily = prefs.getString('font_family') ?? 'system';
    fontScale = prefs.getDouble('font_scale') ?? 1.0;

    subjectsGrid = prefs.getBool('subjects_grid') ?? false;
    subjectOrder = prefs.getStringList('subject_order') ?? [];
    activeLevelLabel =
        prefs.getString('active_level_label') ?? 'المستوى الأول — الفصل الثاني';

    cardRadius = prefs.getDouble('card_radius') ?? 16.0;
    showAnnouncements = prefs.getBool('show_announcements') ?? true;
    showQuickCards = prefs.getBool('show_quick_cards') ?? true;
    quizHaptics = prefs.getBool('quiz_haptics') ?? true;
    dataSaver = prefs.getBool('data_saver') ?? false;

    notificationSound = prefs.getString('notification_sound') ?? 'default';
    notificationSoundName =
        prefs.getString('notification_sound_name') ?? 'نغمة النظام الافتراضية';
    vibrationEnabled = prefs.getBool('vibration_enabled') ?? true;
    notifyAll = prefs.getBool('notify_all') ?? true;
    notifyAcademic = prefs.getBool('notify_academic') ?? true;
    notifyPrivate = prefs.getBool('notify_private') ?? true;
    muteBatchChat = prefs.getBool('mute_batch_chat') ?? false;
    dhikrIntervalMinutes = prefs.getInt('dhikr_interval_minutes') ?? 15;

    appLockType = prefs.getString('app_lock_type') ?? 'none';
    pinEnabled = prefs.getBool('pin_enabled') ?? false;
    appPin = prefs.getString('app_pin') ?? '';
    appPattern = prefs.getString('app_pattern') ?? '';
    appPassword = prefs.getString('app_password') ?? '';
    biometricEnabled = prefs.getBool('biometric_enabled') ?? false;

    try {
      customCloudFonts = List<Map<String, dynamic>>.from(
        (jsonDecode(prefs.getString('cache_custom_fonts') ?? '[]') as List)
            .map((e) => Map<String, dynamic>.from(e as Map)),
      );
      customCloudWallpapers = List<Map<String, dynamic>>.from(
        (jsonDecode(prefs.getString('cache_custom_wallpapers') ?? '[]') as List)
            .map((e) => Map<String, dynamic>.from(e as Map)),
      );
      customCloudRingtones = List<Map<String, dynamic>>.from(
        (jsonDecode(prefs.getString('cache_custom_ringtones') ?? '[]') as List)
            .map((e) => Map<String, dynamic>.from(e as Map)),
      );
    } catch (_) {}

    if (fontFamily.startsWith('custom_')) {
      await ensureCustomFontLoaded(fontFamily);
    }
  }

  static Future<void> updateCloudAssets({
    List<Map<String, dynamic>>? fonts,
    List<Map<String, dynamic>>? wallpapers,
    List<Map<String, dynamic>>? ringtones,
    String? activeLevel,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    if (fonts != null) {
      customCloudFonts = fonts;
      await prefs.setString('cache_custom_fonts', jsonEncode(fonts));
    }
    if (wallpapers != null) {
      customCloudWallpapers = wallpapers;
      await prefs.setString('cache_custom_wallpapers', jsonEncode(wallpapers));
    }
    if (ringtones != null) {
      customCloudRingtones = ringtones;
      await prefs.setString('cache_custom_ringtones', jsonEncode(ringtones));
    }
    if (activeLevel != null && activeLevel.trim().isNotEmpty) {
      activeLevelLabel = activeLevel.trim();
      await prefs.setString('active_level_label', activeLevelLabel);
    }
    _notify();
  }

  static Future<void> ensureCustomFontLoaded(String familyKey) async {
    try {
      final match = customCloudFonts.firstWhere(
        (f) => 'custom_${f['id'] ?? f['name']}' == familyKey,
        orElse: () => {},
      );
      final url = (match['url'] ?? '').toString().trim();
      if (url.isEmpty) return;

      final dir = await getApplicationDocumentsDirectory();
      final fontsDir = Directory('${dir.path}/custom_fonts');
      if (!fontsDir.existsSync()) fontsDir.createSync(recursive: true);

      final safeName = familyKey.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
      final file = File('${fontsDir.path}/$safeName.ttf');
      if (!file.existsSync()) {
        final resp = await http.get(Uri.parse(url));
        if (resp.statusCode == 200) {
          await file.writeAsBytes(resp.bodyBytes);
        }
      }
      if (file.existsSync()) {
        final bytes = await file.readAsBytes();
        final loader = FontLoader(familyKey);
        loader.addFont(Future.value(ByteData.sublistView(bytes)));
        await loader.load();
      }
    } catch (_) {}
  }

  static Future<void> setDark(bool dark) async {
    await setThemePreset(dark ? 'dark' : 'light');
  }

  static Future<void> setThemePreset(String preset) async {
    themePreset = preset;
    themeNotifier.value = preset == 'dark' ? ThemeMode.dark : ThemeMode.light;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('theme_preset', preset);
    await prefs.setBool('is_dark', preset == 'dark');
    _notify();
  }

  static Future<void> setLang(String code) async {
    localeNotifier.value = Locale(code);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('lang_code', code);
    _notify();
  }

  static Future<void> setWallpaper(String type, String value) async {
    wallpaperType = type;
    wallpaperValue = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('wallpaper_type', type);
    await prefs.setString('wallpaper_value', value);
    _notify();
  }

  static Future<void> setWallpaperDim(double dim) async {
    wallpaperDim = dim.clamp(0.0, 0.95);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble('wallpaper_dim', wallpaperDim);
    _notify();
  }

  static Future<void> setFontFamily(String family) async {
    fontFamily = family;
    if (family.startsWith('custom_')) {
      await ensureCustomFontLoaded(family);
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('font_family', family);
    _notify();
  }

  static Future<void> setFontScale(double scale) async {
    fontScale = scale;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble('font_scale', scale);
    _notify();
  }

  static Future<void> setSubjectsGrid(bool grid) async {
    subjectsGrid = grid;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('subjects_grid', grid);
    _notify();
  }

  static Future<void> setSubjectOrder(List<String> order) async {
    subjectOrder = order;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList('subject_order', order);
    _notify();
  }

  static List<dynamic> applySubjectOrder(List<dynamic> rawSubjects) {
    if (subjectOrder.isEmpty || rawSubjects.isEmpty) return List.from(rawSubjects);
    final list = List<dynamic>.from(rawSubjects);
    list.sort((a, b) {
      final idA = (a['id'] ?? '').toString();
      final idB = (b['id'] ?? '').toString();
      final idxA = subjectOrder.indexOf(idA);
      final idxB = subjectOrder.indexOf(idB);
      if (idxA == -1 && idxB == -1) return 0;
      if (idxA == -1) return 1;
      if (idxB == -1) return -1;
      return idxA.compareTo(idxB);
    });
    return list;
  }

  static Future<void> setCardRadius(double radius) async {
    cardRadius = radius;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble('card_radius', radius);
    _notify();
  }

  static Future<void> setNotificationSound(String soundKey, String soundName) async {
    notificationSound = soundKey;
    notificationSoundName = soundName;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('notification_sound', soundKey);
    await prefs.setString('notification_sound_name', soundName);
    _notify();
  }

  static Future<void> setDhikrInterval(int minutes) async {
    dhikrIntervalMinutes = minutes;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('dhikr_interval_minutes', minutes);
    _notify();
  }

  static Future<void> setTogglePref(String key, bool val) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(key, val);
    switch (key) {
      case 'show_announcements':
        showAnnouncements = val;
        break;
      case 'show_quick_cards':
        showQuickCards = val;
        break;
      case 'quiz_haptics':
        quizHaptics = val;
        break;
      case 'data_saver':
        dataSaver = val;
        break;
      case 'vibration_enabled':
        vibrationEnabled = val;
        break;
      case 'notify_all':
        notifyAll = val;
        break;
      case 'notify_academic':
        notifyAcademic = val;
        break;
      case 'notify_private':
        notifyPrivate = val;
        break;
      case 'mute_batch_chat':
        muteBatchChat = val;
        break;
    }
    _notify();
  }

  static Future<void> setAppLockConfig({
    required String lockType,
    String pin = '',
    String pattern = '',
    String password = '',
  }) async {
    appLockType = lockType;
    appPin = pin;
    appPattern = pattern;
    appPassword = password;
    pinEnabled = lockType != 'none';
    biometricEnabled = lockType == 'biometric';

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('app_lock_type', lockType);
    await prefs.setBool('pin_enabled', pinEnabled);
    await prefs.setBool('biometric_enabled', biometricEnabled);
    await prefs.setString('app_pin', pin);
    await prefs.setString('app_pattern', pattern);
    await prefs.setString('app_password', password);
    await prefs.setBool('app_lock_enabled', pinEnabled);
    _notify();
  }

  static Future<void> setAppPin(bool enabled, String pin) async {
    await setAppLockConfig(
      lockType: enabled ? 'pin' : 'none',
      pin: enabled ? pin : '',
    );
  }

  static TextTheme applyFontToTextTheme(TextTheme base) {
    String? familyName;
    if (fontFamily.startsWith('custom_')) {
      familyName = fontFamily;
    } else {
      switch (fontFamily) {
        case 'cairo':
          familyName = GoogleFonts.cairo().fontFamily;
          break;
        case 'tajawal':
          familyName = GoogleFonts.tajawal().fontFamily;
          break;
        case 'amiri':
          familyName = GoogleFonts.amiri().fontFamily;
          break;
        case 'ruqaa':
          familyName = GoogleFonts.arefRuqaa().fontFamily;
          break;
        case 'almarai':
          familyName = GoogleFonts.almarai().fontFamily;
          break;
        default:
          return base;
      }
    }
    return base.apply(fontFamily: familyName);
  }

  static String exportBackupJson() {
    return const JsonEncoder.withIndent('  ').convert({
      'app': 'IQ_Pharmacy39',
      'version': 2,
      'theme_preset': themePreset,
      'lang_code': localeNotifier.value.languageCode,
      'wallpaper_type': wallpaperType == 'gallery' ? 'none' : wallpaperType,
      'wallpaper_value': wallpaperType == 'gallery' ? '' : wallpaperValue,
      'wallpaper_dim': wallpaperDim,
      'font_family': fontFamily,
      'font_scale': fontScale,
      'subjects_grid': subjectsGrid,
      'subject_order': subjectOrder,
      'card_radius': cardRadius,
      'notification_sound': notificationSound,
      'notification_sound_name': notificationSoundName,
      'vibration_enabled': vibrationEnabled,
      'notify_all': notifyAll,
      'notify_academic': notifyAcademic,
      'notify_private': notifyPrivate,
      'mute_batch_chat': muteBatchChat,
      'dhikr_interval_minutes': dhikrIntervalMinutes,
    });
  }

  static Future<bool> importBackupJson(String rawJson) async {
    try {
      final map = jsonDecode(rawJson) as Map<String, dynamic>;
      if (map['app'] != 'IQ_Pharmacy39') return false;

      if (map['theme_preset'] != null) await setThemePreset(map['theme_preset']);
      if (map['lang_code'] != null) await setLang(map['lang_code']);
      if (map['wallpaper_type'] != null) {
        await setWallpaper(map['wallpaper_type'], map['wallpaper_value'] ?? '');
      }
      if (map['wallpaper_dim'] != null) {
        await setWallpaperDim((map['wallpaper_dim'] as num).toDouble());
      }
      if (map['font_family'] != null) await setFontFamily(map['font_family']);
      if (map['font_scale'] != null) {
        await setFontScale((map['font_scale'] as num).toDouble());
      }
      if (map['subjects_grid'] != null) await setSubjectsGrid(map['subjects_grid']);
      if (map['subject_order'] != null) {
        await setSubjectOrder(List<String>.from(map['subject_order']));
      }
      if (map['card_radius'] != null) {
        await setCardRadius((map['card_radius'] as num).toDouble());
      }
      if (map['notification_sound'] != null) {
        await setNotificationSound(
          map['notification_sound'],
          map['notification_sound_name'] ?? 'نغمة مخصصة',
        );
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  static Future<void> resetAllSettings() async {
    await setThemePreset('light');
    await setLang('ar');
    await setWallpaper('none', '');
    await setWallpaperDim(0.35);
    await setFontFamily('system');
    await setFontScale(1.0);
    await setSubjectsGrid(false);
    await setSubjectOrder([]);
    await setCardRadius(16.0);
    await setNotificationSound('default', 'نغمة النظام الافتراضية');
    await setTogglePref('vibration_enabled', true);
    await setTogglePref('notify_all', true);
    await setTogglePref('notify_academic', true);
    await setTogglePref('notify_private', true);
    await setTogglePref('mute_batch_chat', false);
    await setDhikrInterval(15);
  }
}

class AppWallpaperScaffold extends StatelessWidget {
  final Widget child;
  const AppWallpaperScaffold({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: AppPrefs.settingsNotifier,
      builder: (context, _, __) {
        final hasWp = AppPrefs.hasActiveWallpaper;
        if (!hasWp) return child;

        final isDark = Theme.of(context).brightness == Brightness.dark;
        final dimOpacity = AppPrefs.wallpaperDim.clamp(0.0, 0.95);

        Widget? bgImage;
        if (AppPrefs.wallpaperType == 'gallery') {
          final file = File(AppPrefs.wallpaperValue);
          if (file.existsSync()) {
            bgImage = Image.file(file, fit: BoxFit.cover, width: double.infinity, height: double.infinity);
          }
        } else if (AppPrefs.wallpaperType == 'cloud') {
          bgImage = Image.network(
            AppPrefs.wallpaperValue,
            fit: BoxFit.cover,
            width: double.infinity,
            height: double.infinity,
            errorBuilder: (_, __, ___) => const SizedBox.shrink(),
          );
        } else if (AppPrefs.wallpaperType == 'preset') {
          final colorVal = int.tryParse(AppPrefs.wallpaperValue) ?? 0xFFE0F2F1;
          bgImage = Container(color: Color(colorVal));
        }

        if (bgImage == null) return child;

        return Stack(
          fit: StackFit.expand,
          children: [
            bgImage,
            IgnorePointer(
              child: Container(
                color: (isDark ? Colors.black : Colors.white).withOpacity(dimOpacity),
              ),
            ),
            Theme(
              data: Theme.of(context).copyWith(
                scaffoldBackgroundColor: Colors.transparent,
              ),
              child: child,
            ),
          ],
        );
      },
    );
  }
}
