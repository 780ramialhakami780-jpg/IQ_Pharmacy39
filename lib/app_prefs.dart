import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AppPrefs {
  static final ValueNotifier<int> settingsNotifier = ValueNotifier<int>(0);
  static final ValueNotifier<ThemeMode> themeNotifier =
      ValueNotifier<ThemeMode>(ThemeMode.light);
  static final ValueNotifier<Locale> localeNotifier =
      ValueNotifier<Locale>(const Locale('ar'));

  static const Color pharmaPrimary = Color(0xFF00897B);
  static const Color pharmaScaffoldBg = Color(0xFFF4F8F7);
  static const Color darkScaffoldBg = Color(0xFF0F172A);
  static const Color darkCardBg = Color(0xFF1E293B);

  static String themePreset = 'light';
  static String langCode = 'ar';
  static String fontFamily = 'system';
  static double fontScale = 1.0;
  static double cardRadius = 18.0;

  static String wallpaperType = 'none';
  static String wallpaperValue = '';
  static double wallpaperDim = 0.25;

  // Security & Biometrics (Samsung OneUI style)
  static String appLockType = 'none'; // 'none' | 'pin' | 'password' | 'pattern'
  static String appPin = '';
  static String appPassword = '';
  static String appPattern = '';
  static bool fingerprintEnabled = false;
  static bool faceUnlockEnabled = false;

  // Notifications
  static bool notifyAll = true;
  static bool notifyAcademic = true;
  static bool notifyPrivate = true;
  static bool muteBatchChat = false;
  static bool vibrationEnabled = true;
  static int dhikrIntervalMinutes = 30;
  static String unifiedTonePath = '';

  // Dashboard
  static bool subjectsGrid = false;
  static bool showAnnouncements = true;
  static bool showQuickCards = true;
  static List<String> subjectOrder = [];
  static String activeLevelLabel = 'المستوى الأول — الفصل الثاني';

  static List<Map<String, dynamic>> cloudFonts = [];
  static List<Map<String, dynamic>> cloudWallpapers = [];
  static List<Map<String, dynamic>> cloudRingtones = [];
  static final Set<String> _loadedDynamicFonts = {};

  static List<Map<String, dynamic>> get customCloudFonts => cloudFonts;
  static set customCloudFonts(List<Map<String, dynamic>> val) =>
      cloudFonts = val;

  static List<Map<String, dynamic>> get customCloudWallpapers =>
      cloudWallpapers;
  static set customCloudWallpapers(List<Map<String, dynamic>> val) =>
      cloudWallpapers = val;

  static List<Map<String, dynamic>> get customCloudRingtones => cloudRingtones;
  static set customCloudRingtones(List<Map<String, dynamic>> val) =>
      cloudRingtones = val;

  static bool get isDark => themePreset == 'dark';
  static bool get isEnglish => langCode == 'en';
  static TextDirection get textDirection =>
      isEnglish ? TextDirection.ltr : TextDirection.rtl;
  static bool get hasActiveWallpaper =>
      wallpaperType != 'none' && wallpaperValue.isNotEmpty;

  static String tr(String ar, String en) => isEnglish ? en : ar;

  static String? get resolvedFontFamily =>
      (fontFamily == 'system' || fontFamily.trim().isEmpty) ? null : fontFamily;

  static Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    themePreset = prefs.getString('theme_preset') ?? 'light';
    langCode = prefs.getString('lang_code') ?? 'ar';
    fontFamily = prefs.getString('font_family') ?? 'system';
    fontScale = prefs.getDouble('font_scale') ?? 1.0;

    wallpaperType = prefs.getString('wallpaper_type') ?? 'none';
    wallpaperValue = prefs.getString('wallpaper_value') ?? '';
    wallpaperDim = prefs.getDouble('wallpaper_dim') ?? 0.25;

    appLockType = prefs.getString('app_lock_type') ?? 'none';
    appPin = prefs.getString('app_pin') ?? '';
    appPassword = prefs.getString('app_password') ?? '';
    appPattern = prefs.getString('app_pattern') ?? '';
    fingerprintEnabled = prefs.getBool('fingerprint_enabled') ?? false;
    faceUnlockEnabled = prefs.getBool('face_unlock_enabled') ?? false;

    if (appLockType == 'biometric') {
      fingerprintEnabled = true;
    }

    notifyAll = prefs.getBool('notify_all') ?? true;
    notifyAcademic = prefs.getBool('notify_academic') ?? true;
    notifyPrivate = prefs.getBool('notify_private') ?? true;
    muteBatchChat = prefs.getBool('mute_batch_chat') ?? false;
    vibrationEnabled = prefs.getBool('vibration_enabled') ?? true;
    dhikrIntervalMinutes = prefs.getInt('dhikr_interval_minutes') ?? 30;
    unifiedTonePath = prefs.getString('unified_tone_path') ?? '';

    subjectsGrid = prefs.getBool('subjects_grid') ?? false;
    showAnnouncements = prefs.getBool('show_announcements') ?? true;
    showQuickCards = prefs.getBool('show_quick_cards') ?? true;
    subjectOrder = prefs.getStringList('subject_order') ?? [];
    activeLevelLabel =
        prefs.getString('active_level_label') ?? 'المستوى الأول — الفصل الثاني';

    try {
      final rawFonts = prefs.getString('cache_cloud_fonts');
      if (rawFonts != null && rawFonts.isNotEmpty) {
        cloudFonts = (jsonDecode(rawFonts) as List)
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
      }
    } catch (_) {}

    await _ensureDynamicFontLoaded(fontFamily);

    themeNotifier.value = isDark ? ThemeMode.dark : ThemeMode.light;
    localeNotifier.value = Locale(langCode);
    await ensureUnifiedChimeFile();
    settingsNotifier.value++;
  }

  /// تحميل وتفعيل أي خط مخصص تم رفعه من لوحة VIP عبر FontLoader
  static Future<void> _ensureDynamicFontLoaded(String family) async {
    const bundled = {'system', 'cairo', 'tajawal', 'amiri', 'ruqaa', 'almarai'};
    if (bundled.contains(family) || _loadedDynamicFonts.contains(family)) {
      return;
    }
    final match = cloudFonts.firstWhere(
      (f) => (f['name'] ?? '').toString() == family,
      orElse: () => {},
    );
    final url = (match['url'] ?? '').toString().trim();
    if (url.isEmpty) return;

    try {
      final dir = await getApplicationDocumentsDirectory();
      final safeName = family.replaceAll(RegExp(r'[^\w\u0600-\u06FF]+'), '_');
      final fontFile = File('${dir.path}/custom_font_$safeName.ttf');
      if (!fontFile.existsSync() || fontFile.lengthSync() < 500) {
        final client = HttpClient();
        final req = await client.getUrl(Uri.parse(url));
        final resp = await req.close();
        if (resp.statusCode >= 200 && resp.statusCode < 300) {
          final sink = fontFile.openWrite();
          await for (final chunk in resp) {
            sink.add(chunk);
          }
          await sink.flush();
          await sink.close();
        }
        client.close();
      }
      if (fontFile.existsSync() && fontFile.lengthSync() > 500) {
        final bytes = await fontFile.readAsBytes();
        final loader = FontLoader(family);
        loader.addFont(Future.value(ByteData.sublistView(bytes)));
        await loader.load();
        _loadedDynamicFonts.add(family);
      }
    } catch (_) {}
  }

  /// توليد ملف نغمة WAV موحدة ونقية للتطبيق
  static Future<String> ensureUnifiedChimeFile() async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final file = File('${dir.path}/sonaa_aldawa_unified_chime.wav');
      if (!file.existsSync() || file.lengthSync() < 1000) {
        final bytes = _generatePleasantChimeWav();
        await file.writeAsBytes(bytes, flush: true);
      }
      unifiedTonePath = file.path;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('unified_tone_path', file.path);
      return file.path;
    } catch (_) {
      return '';
    }
  }

  static Uint8List _generatePleasantChimeWav() {
    const int sampleRate = 22050;
    const double durationSec = 0.65;
    final int numSamples = (sampleRate * durationSec).toInt();
    final int dataSize = numSamples * 2;
    final ByteData buffer = ByteData(44 + dataSize);

    void writeStr(int offset, String s) {
      for (int i = 0; i < s.length; i++) {
        buffer.setUint8(offset + i, s.codeUnitAt(i));
      }
    }

    writeStr(0, 'RIFF');
    buffer.setUint32(4, 36 + dataSize, Endian.little);
    writeStr(8, 'WAVE');
    writeStr(12, 'fmt ');
    buffer.setUint32(16, 16, Endian.little);
    buffer.setUint16(20, 1, Endian.little);
    buffer.setUint16(22, 1, Endian.little);
    buffer.setUint32(24, sampleRate, Endian.little);
    buffer.setUint32(28, sampleRate * 2, Endian.little);
    buffer.setUint16(32, 2, Endian.little);
    buffer.setUint16(34, 16, Endian.little);
    writeStr(36, 'data');
    buffer.setUint32(40, dataSize, Endian.little);

    for (int i = 0; i < numSamples; i++) {
      final double t = i / sampleRate;
      final double freq = t < 0.24 ? 659.25 : 987.77;
      final double localT = t < 0.24 ? t : (t - 0.24);
      final double env = exp(-localT * 6.5) * (1.0 - exp(-localT * 180.0));
      final double sample =
          (sin(2 * pi * freq * t) + 0.35 * sin(2 * pi * freq * 2 * t)) *
              env *
              0.55;
      final int pcm = (sample.clamp(-1.0, 1.0) * 32767).toInt();
      buffer.setInt16(44 + i * 2, pcm, Endian.little);
    }

    return buffer.buffer.asUint8List();
  }

  static bool get hasAnySecurityLock =>
      appLockType != 'none' || fingerprintEnabled || faceUnlockEnabled;

  static Future<void> setThemePreset(String preset) async {
    themePreset = preset;
    themeNotifier.value = isDark ? ThemeMode.dark : ThemeMode.light;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('theme_preset', preset);
    settingsNotifier.value++;
  }

  static Future<void> setLang(String code) async {
    langCode = code;
    localeNotifier.value = Locale(code);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('lang_code', code);
    settingsNotifier.value++;
  }

  static Future<void> setFontFamily(String family) async {
    fontFamily = family;
    await _ensureDynamicFontLoaded(family);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('font_family', family);
    settingsNotifier.value++;
  }

  static Future<void> setFontScale(double scale) async {
    fontScale = scale;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble('font_scale', scale);
    settingsNotifier.value++;
  }

  static Future<void> setWallpaper(String type, String value) async {
    wallpaperType = type;
    wallpaperValue = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('wallpaper_type', type);
    await prefs.setString('wallpaper_value', value);
    settingsNotifier.value++;
  }

  static Future<void> setWallpaperDim(double dim) async {
    wallpaperDim = dim;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble('wallpaper_dim', dim);
    settingsNotifier.value++;
  }

  static Future<void> setAppLockConfig({
    required String lockType,
    String pin = '',
    String pattern = '',
    String password = '',
    bool? fingerprint,
    bool? faceUnlock,
  }) async {
    appLockType = lockType;
    if (lockType == 'pin' && pin.isNotEmpty) appPin = pin;
    if (lockType == 'pattern' && pattern.isNotEmpty) appPattern = pattern;
    if (lockType == 'password' && password.isNotEmpty) appPassword = password;
    if (fingerprint != null) fingerprintEnabled = fingerprint;
    if (faceUnlock != null) faceUnlockEnabled = faceUnlock;

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('app_lock_type', appLockType);
    await prefs.setString('app_pin', appPin);
    await prefs.setString('app_pattern', appPattern);
    await prefs.setString('app_password', appPassword);
    await prefs.setBool('fingerprint_enabled', fingerprintEnabled);
    await prefs.setBool('face_unlock_enabled', faceUnlockEnabled);
    settingsNotifier.value++;
  }

  static Future<void> setBiometricToggles({
    bool? fingerprint,
    bool? faceUnlock,
  }) async {
    if (fingerprint != null) fingerprintEnabled = fingerprint;
    if (faceUnlock != null) faceUnlockEnabled = faceUnlock;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('fingerprint_enabled', fingerprintEnabled);
    await prefs.setBool('face_unlock_enabled', faceUnlockEnabled);
    settingsNotifier.value++;
  }

  static Future<void> setTogglePref(String key, bool val) async {
    if (key == 'notify_all') notifyAll = val;
    if (key == 'notify_academic') notifyAcademic = val;
    if (key == 'notify_private') notifyPrivate = val;
    if (key == 'mute_batch_chat') muteBatchChat = val;
    if (key == 'vibration_enabled') vibrationEnabled = val;
    if (key == 'show_announcements') showAnnouncements = val;
    if (key == 'show_quick_cards') showQuickCards = val;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(key, val);
    settingsNotifier.value++;
  }

  static Future<void> setDhikrInterval(int mins) async {
    dhikrIntervalMinutes = mins;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('dhikr_interval_minutes', mins);
    settingsNotifier.value++;
  }

  static Future<void> setSubjectsGrid(bool grid) async {
    subjectsGrid = grid;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('subjects_grid', grid);
    settingsNotifier.value++;
  }

  static Future<void> updateCloudAssets({
    List<Map<String, dynamic>>? fonts,
    List<Map<String, dynamic>>? wallpapers,
    List<Map<String, dynamic>>? ringtones,
    String? activeLevel,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    if (fonts != null) {
      cloudFonts = fonts;
      await prefs.setString('cache_cloud_fonts', jsonEncode(fonts));
      await _ensureDynamicFontLoaded(fontFamily);
    }
    if (wallpapers != null) cloudWallpapers = wallpapers;
    if (ringtones != null) cloudRingtones = ringtones;
    if (activeLevel != null && activeLevel.isNotEmpty) {
      activeLevelLabel = activeLevel;
      await prefs.setString('active_level_label', activeLevel);
    }
    settingsNotifier.value++;
  }

  static List<Map<String, dynamic>> applySubjectOrder(
      List<Map<String, dynamic>> list) {
    if (subjectOrder.isEmpty) return list;
    final copy = List<Map<String, dynamic>>.from(list);
    copy.sort((a, b) {
      final ia = subjectOrder.indexOf((a['id'] ?? '').toString());
      final ib = subjectOrder.indexOf((b['id'] ?? '').toString());
      if (ia == -1 && ib == -1) return 0;
      if (ia == -1) return 1;
      if (ib == -1) return -1;
      return ia.compareTo(ib);
    });
    return copy;
  }

  static ({IconData icon, Color color}) subjectVisuals(String name) {
    final n = name.toLowerCase();
    if (n.contains('كيمياء') || n.contains('chem')) {
      return (icon: Icons.science_rounded, color: const Color(0xFF00897B));
    }
    if (n.contains('أحياء') || n.contains('نبات') || n.contains('bio')) {
      return (icon: Icons.biotech_rounded, color: const Color(0xFF2E7D32));
    }
    if (n.contains('حسابات') || n.contains('math') || n.contains('calc')) {
      return (icon: Icons.calculate_rounded, color: const Color(0xFF8E24AA));
    }
    if (n.contains('إنجليز') || n.contains('english')) {
      return (icon: Icons.translate_rounded, color: const Color(0xFF1E88E5));
    }
    if (n.contains('عرب') || n.contains('arab')) {
      return (icon: Icons.edit_note_rounded, color: const Color(0xFF00796B));
    }
    if (n.contains('تشريح') || n.contains('فسيولوج') || n.contains('anat')) {
      return (icon: Icons.monitor_heart_rounded, color: const Color(0xFFE53935));
    }
    if (n.contains('صيدلان') || n.contains('دواء') || n.contains('pharm')) {
      return (icon: Icons.medication_liquid_rounded, color: const Color(0xFF00897B));
    }
    return (icon: Icons.menu_book_rounded, color: const Color(0xFF00897B));
  }

  static TextTheme applyFontToTextTheme(TextTheme base) {
    final fam = resolvedFontFamily;
    if (fam == null) return base;
    return base.apply(fontFamily: fam);
  }

  static String exportBackupJson() {
    return jsonEncode({
      'theme_preset': themePreset,
      'lang_code': langCode,
      'font_family': fontFamily,
      'font_scale': fontScale,
      'subjects_grid': subjectsGrid,
      'dhikr_interval_minutes': dhikrIntervalMinutes,
    });
  }

  static Future<bool> importBackupJson(String raw) async {
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      if (map['theme_preset'] != null) {
        await setThemePreset(map['theme_preset'].toString());
      }
      if (map['lang_code'] != null) {
        await setLang(map['lang_code'].toString());
      }
      if (map['font_family'] != null) {
        await setFontFamily(map['font_family'].toString());
      }
      if (map['font_scale'] is num) {
        await setFontScale((map['font_scale'] as num).toDouble());
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  static Future<void> resetAllSettings() async {
    await setThemePreset('light');
    await setLang('ar');
    await setFontFamily('system');
    await setFontScale(1.0);
    await setWallpaper('none', '');
    await setDhikrInterval(30);
  }
}

class AppSoundEffects {
  static Future<void> init() async {
    await AppPrefs.ensureUnifiedChimeFile();
  }

  static Future<void> playCorrectAnswer() async {
    await SystemSound.play(SystemSoundType.click);
    if (AppPrefs.vibrationEnabled) HapticFeedback.lightImpact();
  }

  static Future<void> playWrongAnswer() async {
    await SystemSound.play(SystemSoundType.alert);
    if (AppPrefs.vibrationEnabled) HapticFeedback.heavyImpact();
  }

  static Future<void> playAttendanceConfirmed() async {
    await SystemSound.play(SystemSoundType.alert);
    if (AppPrefs.vibrationEnabled) HapticFeedback.mediumImpact();
  }
}

class AppWallpaperScaffold extends StatelessWidget {
  final Widget child;
  const AppWallpaperScaffold({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    if (!AppPrefs.hasActiveWallpaper) return child;
    final file = File(AppPrefs.wallpaperValue);
    return Stack(
      children: [
        Positioned.fill(
          child: file.existsSync()
              ? Image.file(file, fit: BoxFit.cover)
              : Container(color: AppPrefs.pharmaScaffoldBg),
        ),
        Positioned.fill(
          child: Container(
            color: Colors.black.withOpacity(AppPrefs.wallpaperDim),
          ),
        ),
        child,
      ],
    );
  }
}
