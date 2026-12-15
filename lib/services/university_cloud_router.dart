import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class UniversityCloudRouter {
  UniversityCloudRouter._();

  // ضع هنا رابط ومفتاح المشروع المركزي للجامعة (Master)
  static const String masterUrl = 'https://stvavavzjrcxcivxykfv.supabase.co';
  static const String masterAnonKey = 'sb_publishable_2D5B4SJgPAwqZqqgpiFaMA_HzTlka-k';

  static late SupabaseClient masterClient;
  static SupabaseClient? _activeCollegeClient;
  static bool _isInitialized = false;

  /// العميل النشط حالياً لكلية الطالب
  static SupabaseClient get activeClient =>
      _activeCollegeClient ?? Supabase.instance.client;

  static Future<void> initialize() async {
    if (_isInitialized) return;
    await Supabase.initialize(
      url: masterUrl,
      anonKey: masterAnonKey,
    );
    masterClient = Supabase.instance.client;

    final prefs = await SharedPreferences.getInstance();
    final savedUrl = prefs.getString('college_supabase_url') ?? '';
    final savedKey = prefs.getString('college_supabase_anon_key') ?? '';
    if (savedUrl.isNotEmpty && savedKey.isNotEmpty) {
      _activeCollegeClient = SupabaseClient(savedUrl, savedKey);
    }
    _isInitialized = true;
  }

  /// جلب الكليات وتخصصاتها مع دعم العمل أوفلاين
  static Future<List<dynamic>> fetchCollegesWithDepartments() async {
    final prefs = await SharedPreferences.getInstance();
    try {
      final colleges = await masterClient
          .from('colleges_registry')
          .select('*, departments(*)')
          .eq('is_active', true)
          .order('name_ar')
          .timeout(const Duration(seconds: 8));

      await prefs.setString('cache_university_colleges', jsonEncode(colleges));
      return List<dynamic>.from(colleges);
    } catch (_) {
      final raw = prefs.getString('cache_university_colleges') ?? '[]';
      return List<dynamic>.from(jsonDecode(raw) as List);
    }
  }

  /// حفظ المسار الأكاديمي للطالب وتفعيل اتصال سيرفر الكلية
  static Future<void> selectAcademicTrack({
    required Map<String, dynamic> college,
    required Map<String, dynamic> department,
    required int levelNumber,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final url = (college['supabase_url'] ?? masterUrl).toString().trim();
    final key = (college['supabase_anon_key'] ?? masterAnonKey).toString().trim();

    await prefs.setString('college_id', (college['id'] ?? '').toString());
    await prefs.setString('college_name', (college['name_ar'] ?? '').toString());
    await prefs.setString('college_code', (college['code'] ?? 'PHAR').toString());
    await prefs.setString('college_supabase_url', url);
    await prefs.setString('college_supabase_anon_key', key);

    await prefs.setString('department_id', (department['id'] ?? '').toString());
    await prefs.setString('department_name', (department['name_ar'] ?? '').toString());
    await prefs.setInt('level_number', levelNumber);

    _activeCollegeClient = SupabaseClient(url, key);
  }
}
