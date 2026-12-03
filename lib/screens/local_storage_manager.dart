import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class LocalStorageManager {
  LocalStorageManager._();
  static final LocalStorageManager instance = LocalStorageManager._();

  Future<Directory> _getMaterialsDirectory() async {
    final baseDir = await getApplicationDocumentsDirectory();
    final materialsDir = Directory('${baseDir.path}/sonaa_aldawa_materials');
    if (!await materialsDir.exists()) {
      await materialsDir.create(recursive: true);
    }
    return materialsDir;
  }

  Future<File?> getLocalMaterialFile(String fileName) async {
    final dir = await _getMaterialsDirectory();
    final sanitizedName = fileName.replaceAll(RegExp(r'[^\w\.\-\u0600-\u06FF]'), '_');
    final file = File('${dir.path}/$sanitizedName');
    if (await file.exists() && await file.length() > 0) {
      return file;
    }
    return null;
  }

  Future<File> getOrDownloadMaterial({
    required String url,
    required String fileName,
    void Function(double progress)? onProgress,
  }) async {
    final existingFile = await getLocalMaterialFile(fileName);
    if (existingFile != null) {
      onProgress?.call(1.0);
      return existingFile;
    }

    final dir = await _getMaterialsDirectory();
    final sanitizedName = fileName.replaceAll(RegExp(r'[^\w\.\-\u0600-\u06FF]'), '_');
    final targetFile = File('${dir.path}/$sanitizedName');

    final request = http.Request('GET', Uri.parse(url));
    final response = await request.send();

    if (response.statusCode != 200) {
      throw Exception('فشل تحميل الملف (رمز الحالة: ${response.statusCode})');
    }

    final totalBytes = response.contentLength ?? 0;
    int receivedBytes = 0;
    final sink = targetFile.openWrite();

    await for (final chunk in response.stream) {
      sink.add(chunk);
      receivedBytes += chunk.length;
      if (totalBytes > 0) {
        onProgress?.call(receivedBytes / totalBytes);
      }
    }

    await sink.flush();
    await sink.close();
    onProgress?.call(1.0);
    return targetFile;
  }

  Future<void> saveJsonCache(String cacheKey, List<Map<String, dynamic>> data) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('offline_cache_$cacheKey', jsonEncode(data));
    await prefs.setString(
      'offline_cache_time_$cacheKey',
      DateTime.now().toIso8601String(),
    );
  }

  Future<List<Map<String, dynamic>>> readJsonCache(String cacheKey) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('offline_cache_$cacheKey');
    if (raw == null || raw.isEmpty) return [];
    final decoded = jsonDecode(raw) as List<dynamic>;
    return decoded.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  Future<double> getUsedStorageInMB() async {
    final dir = await _getMaterialsDirectory();
    int totalBytes = 0;
    await for (final entity in dir.list(recursive: true, followLinks: false)) {
      if (entity is File) {
        totalBytes += await entity.length();
      }
    }
    return totalBytes / (1024 * 1024);
  }

  Future<void> deleteLocalMaterial(String fileName) async {
    final file = await getLocalMaterialFile(fileName);
    if (file != null && await file.exists()) {
      await file.delete();
    }
  }

  Future<void> clearAllLocalMaterials() async {
    final dir = await _getMaterialsDirectory();
    if (await dir.exists()) {
      await dir.delete(recursive: true);
      await dir.create(recursive: true);
    }
  }
}
