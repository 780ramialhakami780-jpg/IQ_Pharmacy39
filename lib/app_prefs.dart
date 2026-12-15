import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AppThemeSpec {
  final String id;
  final String nameAr;
  final String nameEn;
  final bool isDark;
  final Color primary;
  final Color secondary;
  final Color scaffoldBg;
  final Color cardBg;
  final String iconStyle; // 'rounded' | 'outlined' | 'sharp' | 'squircle' | 'duotone' | 'classic' | 'soft'

  const AppThemeSpec({
    required this.id,
    required this.nameAr,
    required this.nameEn,
    required this.isDark,
    required this.primary,
    required this.secondary,
    required this.scaffoldBg,
    required this.cardBg,
    required this.iconStyle,
  });
}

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

  static const List<AppThemeSpec> availableThemes = [
    // 7 Light Themes tailored to University Colleges
    AppThemeSpec(
      id: 'light_pharmacy',
      nameAr: 'أخضر الصيدلة العام',
      nameEn: 'General Pharmacy Emerald',
      isDark: false,
      primary: Color(0xFF00897B),
      secondary: Color(0xFF26A69A),
      scaffoldBg: Color(0xFFF4F8F7),
      cardBg: Colors.white,
      iconStyle: 'rounded',
    ),
    AppThemeSpec(
      id: 'light_clinical',
      nameAr: 'تركواز الصيدلة السريرية',
      nameEn: 'Clinical Pharmacy Teal',
      isDark: false,
      primary: Color(0xFF00796B),
      secondary: Color(0xFF4DB6AC),
      scaffoldBg: Color(0xFFEFF7F6),
      cardBg: Colors.white,
      iconStyle: 'duotone',
    ),
    AppThemeSpec(
      id: 'light_medicine',
      nameAr: 'أزرق الطب والعلوم الصحية',
      nameEn: 'Medicine & Health Azure',
      isDark: false,
      primary: Color(0xFF1565C0),
      secondary: Color(0xFF42A5F5),
      scaffoldBg: Color(0xFFF2F6FC),
      cardBg: Colors.white,
      iconStyle: 'outlined',
    ),
    AppThemeSpec(
      id: 'light_engineering',
      nameAr: 'كهرمان الهندسة والعمارة',
      nameEn: 'Engineering Amber',
      isDark: false,
      primary: Color(0xFFD97706),
      secondary: Color(0xFFF59E0B),
      scaffoldBg: Color(0xFFFCF9F2),
      cardBg: Colors.white,
      iconStyle: 'sharp',
    ),
    AppThemeSpec(
      id: 'light_tech',
      nameAr: 'بنفسجي الحاسوب والتقنية',
      nameEn: 'IT & Cyber Violet',
      isDark: false,
      primary: Color(0xFF6D28D9),
      secondary: Color(0xFF8B5CF6),
      scaffoldBg: Color(0xFFF6F3FC),
      cardBg: Colors.white,
      iconStyle: 'squircle',
    ),
    AppThemeSpec(
      id: 'light_sharia',
      nameAr: 'ذهبي الشريعة والقانون',
      nameEn: 'Sharia & Law Gold',
      isDark: false,
      primary: Color(0xFF8D6E63),
      secondary: Color(0xFFB08968),
      scaffoldBg: Color(0xFFFAF7F4),
      cardBg: Colors.white,
      iconStyle: 'classic',
    ),
    AppThemeSpec(
      id: 'light_applied_med',
      nameAr: 'وردي العلوم الطبية والتمريض',
      nameEn: 'Applied Medical Rose',
      isDark: false,
      primary: Color(0xFFC2185B),
      secondary: Color(0xFFEC407A),
      scaffoldBg: Color(0xFFFDF3F7),
      cardBg: Colors.white,
      iconStyle: 'soft',
    ),

    // 7 Dark Themes tailored to University Colleges
    AppThemeSpec(
      id: 'dark_midnight_pharma',
      nameAr: 'الليل الصيدلاني العميق',
      nameEn: 'Midnight Pharmacy',
      isDark: true,
      primary: Color(0xFF26A69A),
      secondary: Color(0xFF80CBC4),
      scaffoldBg: Color(0xFF0F172A),
      cardBg: Color(0xFF1E293B),
      iconStyle: 'rounded',
    ),
    AppThemeSpec(
      id: 'dark_neon_emerald',
      nameAr: 'الزمرد الليلي النيوني',
      nameEn: 'Neon Emerald Dark',
      isDark: true,
      primary: Color(0xFF10B981),
      secondary: Color(0xFF34D399),
      scaffoldBg: Color(0xFF091512),
      cardBg: Color(0xFF122620),
      iconStyle: 'duotone',
    ),
    AppThemeSpec(
      id: 'dark_clinical_navy',
      nameAr: 'الأزرق السريري الليلي',
      nameEn: 'Clinical Navy Dark',
      isDark: true,
      primary: Color(0xFF38BDF8),
      secondary: Color(0xFF7DD3FC),
      scaffoldBg: Color(0xFF0B132B),
      cardBg: Color(0xFF1C2541),
      iconStyle: 'outlined',
    ),
    AppThemeSpec(
      id: 'dark_amber_forge',
      nameAr: 'العنبر الهندسي الداكن',
      nameEn: 'Dark Amber Engineering',
      isDark: true,
      primary: Color(0xFFF59E0B),
      secondary: Color(0xFFFBBF24),
      scaffoldBg: Color(0xFF181410),
      cardBg: Color(0xFF27211B),
      iconStyle: 'sharp',
    ),
    AppThemeSpec(
      id: 'dark_cyber_violet',
      nameAr: 'السايبر البنفسجي التقني',
      nameEn: 'Cyber Violet Dark',
      isDark: true,
      primary: Color(0xFFA78BFA),
      secondary: Color(0xFFC4B5FD),
      scaffoldBg: Color(0xFF130E24),
      cardBg: Color(0xFF21193B),
      iconStyle: 'squircle',
    ),
    AppThemeSpec(
      id: 'dark_royal_gold',
      nameAr: 'الذهب الملكي الداكن',
      nameEn: 'Royal Gold Dark',
      isDark: true,
      primary: Color(0xFFD4A373),
      secondary: Color(0xFFE9EDC9),
      scaffoldBg: Color(0xFF161311),
      cardBg: Color(0xFF26211D),
      iconStyle: 'classic',
    ),
    AppThemeSpec(
      id: 'dark_amoled_pure',
      nameAr: 'الوضع الليلي النقي (AMOLED)',
      nameEn: 'Pure AMOLED Dark',
      isDark: true,
      primary: Color(0xFF2DD4BF),
      secondary: Color(0xFF5EEAD4),
      scaffoldBg: Color(0xFF000000),
      cardBg: Color(0xFF141414),
      iconStyle: 'soft',
    ),
  ];

  static String themePreset = 'light_pharmacy';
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

  static AppThemeSpec get currentTheme {
    if (themePreset == 'dark') {
      return availableThemes.firstWhere((t) => t.id == 'dark_midnight_pharma');
    }
    if (themePreset == 'light') {
      return availableThemes.firstWhere((t) => t.id == 'light_pharmacy');
    }
    return availableThemes.firstWhere(
      (t) => t.id == themePreset,
      orElse: () => availableThemes.first,
    );
  }

  static bool get isDark => currentTheme.isDark;
  static Color get primaryColor => currentTheme.primary;
  static Color get activeScaffoldBg => currentTheme.scaffoldBg;
  static Color get activeCardBg => currentTheme.cardBg;
  static String get activeIconStyle => currentTheme.iconStyle;

  static bool get isEnglish => langCode == 'en';
  static TextDirection get textDirection =>
      isEnglish ? TextDirection.ltr : TextDirection.rtl;
  static bool get hasActiveWallpaper =>
      wallpaperType != 'none' && wallpaperValue.isNotEmpty;

  static String tr(String ar, String en) => isEnglish ? en : ar;

  static String? get resolvedFontFamily =>
      (fontFamily == 'system' || fontFamily.trim().isEmpty) ? null : fontFamily;

  /// تحجيم الأيقونات والتبويبات تلقائياً ليتناسب مع حجم الخط المختار
  static double scaledIconSize(double baseSize) =>
      (baseSize * (0.85 + (fontScale - 1.0) * 0.65)).clamp(baseSize * 0.8, baseSize * 1.35);

  static double get scaledTabHeight =>
      (46.0 * (0.9 + (fontScale - 1.0) * 0.55)).clamp(42.0, 62.0);

  /// تنسيق حاوية الأيقونة بحسب السمة النشطة (أسلوب سمات سامسونج)
  static BoxDecoration iconBoxDecoration(Color baseColor, {double radius = 13}) {
    switch (activeIconStyle) {
      case 'outlined':
        return BoxDecoration(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(color: baseColor, width: 1.8),
        );
      case 'sharp':
        return BoxDecoration(
          color: baseColor.withOpacity(0.16),
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: baseColor.withOpacity(0.45), width: 1),
        );
      case 'squircle':
        return BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [baseColor.withOpacity(0.24), baseColor.withOpacity(0.08)],
          ),
          borderRadius: BorderRadius.circular(radius + 4),
        );
      case 'duotone':
        return BoxDecoration(
          color: baseColor.withOpacity(0.18),
          shape: BoxShape.circle,
        );
      case 'classic':
        return BoxDecoration(
          color: baseColor,
          borderRadius: BorderRadius.circular(radius),
        );
      case 'soft':
        return BoxDecoration(
          color: baseColor.withOpacity(0.12),
          borderRadius: BorderRadius.circular(radius + 6),
        );
      case 'rounded':
      default:
        return BoxDecoration(
          color: baseColor.withOpacity(0.15),
          borderRadius: BorderRadius.circular(radius),
        );
    }
  }

  static Color iconForegroundColor(Color baseColor) {
    if (activeIconStyle == 'classic') return Colors.white;
    return baseColor;
  }

  static Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    themePreset = prefs.getString('theme_preset') ?? 'light_pharmacy';
    langCode = prefs.getString('lang_code') ?? 'ar';
    fontFamily = prefs.getString('font_family') ?? 'system';
    fontScale = (prefs.getDouble('font_scale') ?? 1.0).clamp(0.80, 1.40);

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
    fontScale = scale.clamp(0.80, 1.40);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble('font_scale', fontScale);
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
      return (icon: Icons.science_rounded, color: primaryColor);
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
      return (icon: Icons.medication_liquid_rounded, color: primaryColor);
    }
    return (icon: Icons.menu_book_rounded, color: primaryColor);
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
    await setThemePreset('light_pharmacy');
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
              : Container(color: AppPrefs.activeScaffoldBg),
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
