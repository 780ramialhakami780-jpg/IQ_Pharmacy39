import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:audioplayers/audioplayers.dart';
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

  static String notificationSound = 'unified_default';
  static String notificationSoundName = 'نغمة التطبيق الموحدة';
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
  static TextDirection get textDirection =>
      isEnglish ? TextDirection.ltr : TextDirection.rtl;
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
    themeNotifier.value =
        themePreset == 'dark' ? ThemeMode.dark : ThemeMode.light;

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

    notificationSound =
        prefs.getString('notification_sound') ?? 'unified_default';
    notificationSoundName =
        prefs.getString('notification_sound_name') ?? 'نغمة التطبيق الموحدة';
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
    if (subjectOrder.isEmpty || rawSubjects.isEmpty) {
      return List.from(rawSubjects);
    }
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

  static Future<void> setNotificationSound(
      String soundKey, String soundName) async {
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

  /// Distinct icon and accent color per pharmacy subject
  static ({IconData icon, Color color}) subjectVisuals(String subjectName) {
    final name = subjectName.toLowerCase();
    if (name.contains('انجليز') || name.contains('إنجليز') || name.contains('english')) {
      return (icon: Icons.translate_rounded, color: const Color(0xFF1E88E5));
    }
    if (name.contains('عرب') || name.contains('arabic')) {
      return (icon: Icons.edit_note_rounded, color: const Color(0xFF00897B));
    }
    if (name.contains('حساب') || name.contains('رياض') || name.contains('calc')) {
      return (icon: Icons.calculate_rounded, color: const Color(0xFF8E24AA));
    }
    if (name.contains('حاسوب') || name.contains('كمبيوتر') || name.contains('computer')) {
      return (icon: Icons.computer_rounded, color: const Color(0xFF3949AB));
    }
    if (name.contains('فيزيائ') || name.contains('physical')) {
      return (icon: Icons.science_rounded, color: const Color(0xFFE53935));
    }
    if (name.contains('كيمياء') || name.contains('عضو') || name.contains('تحليل') || name.contains('chem')) {
      return (icon: Icons.biotech_rounded, color: const Color(0xFFD81B60));
    }
    if (name.contains('تشريح') || name.contains('فسيولوج') || name.contains('أحياء') || name.contains('احياء') || name.contains('anatomy') || name.contains('physio')) {
      return (icon: Icons.monitor_heart_rounded, color: const Color(0xFF00ACC1));
    }
    if (name.contains('صيدلان') || name.contains('دواء') || name.contains('عقاقير') || name.contains('pharm')) {
      return (icon: Icons.medication_liquid_rounded, color: const Color(0xFF2E7D32));
    }
    if (name.contains('ثقاف') || name.contains('إسلام') || name.contains('اسلام') || name.contains('قرآن')) {
      return (icon: Icons.auto_stories_rounded, color: const Color(0xFFF57C00));
    }
    return (icon: Icons.local_pharmacy_rounded, color: pharmaPrimary);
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
      'version': 3,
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
          map['notification_sound_name'] ?? 'نغمة التطبيق الموحدة',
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
    await setNotificationSound('unified_default', 'نغمة التطبيق الموحدة');
    await setTogglePref('vibration_enabled', true);
    await setTogglePref('notify_all', true);
    await setTogglePref('notify_academic', true);
    await setTogglePref('notify_private', true);
    await setTogglePref('mute_batch_chat', false);
    await setDhikrInterval(15);
  }
}

/// 100% Offline Interactive Sound Effects Engine (Quiz Correct/Wrong & Attendance Check-in)
class AppSoundEffects {
  static final AudioPlayer _player = AudioPlayer();
  static String? _correctPath;
  static String? _wrongPath;
  static String? _attendancePath;
  static bool _initialized = false;

  static Future<void> init() async {
    if (_initialized) return;
    try {
      final dir = await getApplicationDocumentsDirectory();
      final soundsDir = Directory('${dir.path}/offline_sounds_v16');
      if (!soundsDir.existsSync()) {
        soundsDir.createSync(recursive: true);
      }

      final correctFile = File('${soundsDir.path}/correct_chime.wav');
      if (!correctFile.existsSync()) {
        await correctFile.writeAsBytes(
          _buildToneSequenceWav([
            (freq: 523.25, durationMs: 95, volume: 0.45), // C5
            (freq: 659.25, durationMs: 95, volume: 0.50), // E5
            (freq: 783.99, durationMs: 170, volume: 0.55), // G5
          ]),
        );
      }
      _correctPath = correctFile.path;

      final wrongFile = File('${soundsDir.path}/wrong_alert.wav');
      if (!wrongFile.existsSync()) {
        await wrongFile.writeAsBytes(
          _buildToneSequenceWav([
            (freq: 240.0, durationMs: 140, volume: 0.50),
            (freq: 185.0, durationMs: 210, volume: 0.55),
          ]),
        );
      }
      _wrongPath = wrongFile.path;

      final attendanceFile = File('${soundsDir.path}/attendance_confirm.wav');
      if (!attendanceFile.existsSync()) {
        await attendanceFile.writeAsBytes(
          _buildToneSequenceWav([
            (freq: 659.25, durationMs: 110, volume: 0.55), // E5
            (freq: 987.77, durationMs: 240, volume: 0.65), // B5
          ]),
        );
      }
      _attendancePath = attendanceFile.path;

      _initialized = true;
    } catch (_) {}
  }

  static Future<void> playCorrect() async {
    try {
      if (!_initialized) await init();
      if (AppPrefs.quizHaptics) HapticFeedback.lightImpact();
      if (_correctPath != null) {
        await _player.stop();
        await _player.play(DeviceFileSource(_correctPath!));
      }
    } catch (_) {}
  }

  static Future<void> playWrong() async {
    try {
      if (!_initialized) await init();
      if (AppPrefs.quizHaptics) HapticFeedback.heavyImpact();
      if (_wrongPath != null) {
        await _player.stop();
        await _player.play(DeviceFileSource(_wrongPath!));
      }
    } catch (_) {}
  }

  static Future<void> playAttendanceConfirmed() async {
    try {
      if (!_initialized) await init();
      HapticFeedback.mediumImpact();
      if (_attendancePath != null) {
        await _player.stop();
        await _player.play(DeviceFileSource(_attendancePath!));
      }
    } catch (_) {}
  }

  static Uint8List _buildToneSequenceWav(
      List<({double freq, int durationMs, double volume})> notes) {
    const int sampleRate = 22050;
    final List<int> pcmSamples = [];

    for (final note in notes) {
      final int totalSamples = (sampleRate * note.durationMs / 1000).round();
      for (int i = 0; i < totalSamples; i++) {
        final double t = i / sampleRate;
        // Smooth fade-in and fade-out envelope to avoid audio clicks
        double env = 1.0;
        final int fadeSamples = (sampleRate * 0.012).round();
        if (i < fadeSamples) {
          env = i / fadeSamples;
        } else if (i > totalSamples - fadeSamples) {
          env = (totalSamples - i) / fadeSamples;
        }
        final double wave = math.sin(2 * math.pi * note.freq * t) +
            0.25 * math.sin(4 * math.pi * note.freq * t);
        final int sample =
            (wave * 0.8 * note.volume * env * 32767).round().clamp(-32768, 32767);
        pcmSamples.add(sample & 0xFF);
        pcmSamples.add((sample >> 8) & 0xFF);
      }
    }

    final int dataSize = pcmSamples.length;
    final int fileSize = 36 + dataSize;
    final ByteData header = ByteData(44);

    // RIFF header
    header.setUint8(0, 0x52); // R
    header.setUint8(1, 0x49); // I
    header.setUint8(2, 0x46); // F
    header.setUint8(3, 0x46); // F
    header.setUint32(4, fileSize, Endian.little);
    header.setUint8(8, 0x57); // W
    header.setUint8(9, 0x41); // A
    header.setUint8(10, 0x56); // V
    header.setUint8(11, 0x45); // E

    // fmt chunk
    header.setUint8(12, 0x66); // f
    header.setUint8(13, 0x6D); // m
    header.setUint8(14, 0x74); // t
    header.setUint8(15, 0x20); // space
    header.setUint32(16, 16, Endian.little); // PCM chunk size
    header.setUint16(20, 1, Endian.little); // PCM format
    header.setUint16(22, 1, Endian.little); // Mono
    header.setUint32(24, sampleRate, Endian.little);
    header.setUint32(28, sampleRate * 2, Endian.little); // Byte rate
    header.setUint16(32, 2, Endian.little); // Block align
    header.setUint16(34, 16, Endian.little); // Bits per sample

    // data chunk
    header.setUint8(36, 0x64); // d
    header.setUint8(37, 0x61); // a
    header.setUint8(38, 0x74); // t
    header.setUint8(39, 0x61); // a
    header.setUint32(40, dataSize, Endian.little);

    final bytes = BytesBuilder();
    bytes.add(header.buffer.asUint8List());
    bytes.add(pcmSamples);
    return bytes.toBytes();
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
            bgImage = Image.file(
              file,
              fit: BoxFit.cover,
              width: double.infinity,
              height: double.infinity,
            );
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
                color: (isDark ? Colors.black : Colors.white)
                    .withOpacity(dimOpacity),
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
