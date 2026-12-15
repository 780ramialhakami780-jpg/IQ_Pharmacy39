import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../app_prefs.dart';
import '../subject_screen.dart';
import 'home_screen.dart';

class LevelArchiveManager {
  static const String _archiveKeyPrefix = 'archived_level_';

  static Future<File> exportFullLevelArchive({
    required int levelNumber,
    required List<Map<String, dynamic>> subjects,
    required Map<String, List<Map<String, dynamic>>> materialsBySubject,
    required Map<String, List<Map<String, dynamic>>> questionsBySubject,
    required Map<String, List<Map<String, dynamic>>> referencesBySubject,
  }) async {
    final prefs = await SharedPreferences.getInstance();

    final Map<String, List<Map<String, dynamic>>> resolvedMats =
        Map.from(materialsBySubject);
    final Map<String, List<Map<String, dynamic>>> resolvedQs =
        Map.from(questionsBySubject);
    final Map<String, String> offlinePaths = {};

    for (final s in subjects) {
      final sid = (s['id'] ?? '').toString();
      if (sid.isEmpty) continue;

      if (!resolvedMats.containsKey(sid) || resolvedMats[sid]!.isEmpty) {
        try {
          final rawM = jsonDecode(prefs.getString('cache_materials_$sid') ?? '[]') as List;
          resolvedMats[sid] = rawM.map((e) => Map<String, dynamic>.from(e as Map)).toList();
        } catch (_) {
          resolvedMats[sid] = [];
        }
      }

      if (!resolvedQs.containsKey(sid) || resolvedQs[sid]!.isEmpty) {
        try {
          final rawQ = jsonDecode(prefs.getString('cache_questions_$sid') ?? '[]') as List;
          resolvedQs[sid] = rawQ.map((e) => Map<String, dynamic>.from(e as Map)).toList();
        } catch (_) {
          resolvedQs[sid] = [];
        }
      }

      try {
        final rawPaths = jsonDecode(prefs.getString('offline_files_map_$sid') ?? '{}') as Map<String, dynamic>;
        rawPaths.forEach((k, v) {
          if (v.toString().isNotEmpty && File(v.toString()).existsSync()) {
            offlinePaths[k] = v.toString();
          }
        });
      } catch (_) {}
    }

    final archiveBundle = {
      'level_number': levelNumber,
      'level_label': AppPrefs.activeLevelLabel,
      'exported_at': DateTime.now().toIso8601String(),
      'batch': 'دفعة 39 صيدلة (صناع الدواء)',
      'subjects': subjects,
      'materials': resolvedMats,
      'questions': resolvedQs,
      'references': referencesBySubject,
      'offline_paths': offlinePaths,
    };

    final dir = await getApplicationDocumentsDirectory();
    final file =
        File('${dir.path}/Sonaa_AlDawa_Level${levelNumber}_Archive.json');
    await file.writeAsString(jsonEncode(archiveBundle));

    await prefs.setString(
        '$_archiveKeyPrefix$levelNumber', jsonEncode(archiveBundle));
    final existingLevels = prefs.getStringList('archived_levels_list') ?? [];
    if (!existingLevels.contains(levelNumber.toString())) {
      existingLevels.add(levelNumber.toString());
      await prefs.setStringList('archived_levels_list', existingLevels);
    }

    return file;
  }

  static Future<void> importLevelArchiveFile(File jsonFile) async {
    final raw = await jsonFile.readAsString();
    final Map<String, dynamic> data = jsonDecode(raw);
    final int levelNum = (data['level_number'] as num?)?.toInt() ?? 1;

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('$_archiveKeyPrefix$levelNum', raw);

    final existingLevels = prefs.getStringList('archived_levels_list') ?? [];
    if (!existingLevels.contains(levelNum.toString())) {
      existingLevels.add(levelNum.toString());
      await prefs.setStringList('archived_levels_list', existingLevels);
    }
  }

  static Future<Map<String, dynamic>?> getArchivedLevel(int levelNumber) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('$_archiveKeyPrefix$levelNumber');
    if (raw == null || raw.isEmpty) return null;
    return Map<String, dynamic>.from(jsonDecode(raw));
  }

  static Future<List<Map<String, dynamic>>> getAllArchivedLevels() async {
    final prefs = await SharedPreferences.getInstance();
    final list = prefs.getStringList('archived_levels_list') ?? [];
    final out = <Map<String, dynamic>>[];
    for (final item in list) {
      final numVal = int.tryParse(item);
      if (numVal != null) {
        final data = await getArchivedLevel(numVal);
        if (data != null) out.add(data);
      }
    }
    out.sort((a, b) => ((a['level_number'] as num?)?.toInt() ?? 0)
        .compareTo((b['level_number'] as num?)?.toInt() ?? 0));
    return out;
  }

  static Future<void> deleteArchivedLevel(int levelNumber) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('$_archiveKeyPrefix$levelNumber');
    final existingLevels = prefs.getStringList('archived_levels_list') ?? [];
    existingLevels.remove(levelNumber.toString());
    await prefs.setStringList('archived_levels_list', existingLevels);
  }
}

/// عارض المستندات الموحد - يوجّه أي ملف إلى العارض العام المتكامل WpsStyleDocumentViewerScreen
class UnifiedDocumentViewerScreen extends StatelessWidget {
  final String title;
  final String filePath;
  final String fileUrl;

  const UnifiedDocumentViewerScreen({
    super.key,
    required this.title,
    required this.filePath,
    this.fileUrl = '',
  });

  @override
  Widget build(BuildContext context) {
    final source = filePath.isNotEmpty ? filePath : fileUrl;
    final dot = source.lastIndexOf('.');
    final ext = (dot != -1 && dot < source.length - 1)
        ? source.substring(dot + 1).split('?').first.toLowerCase()
        : 'pdf';

    return WpsStyleDocumentViewerScreen(
      title: title,
      extension: ext,
      fileUrl: fileUrl,
      localFilePath: filePath.isNotEmpty ? filePath : null,
      accentColor: AppPrefs.pharmaPrimary,
    );
  }
}

/// شاشة أرشيف المستويات والمواد الكاملة (تعمل أوفلاين 100%)
class LevelsArchiveScreen extends StatefulWidget {
  final List<Map<String, dynamic>> currentSubjects;
  const LevelsArchiveScreen({super.key, required this.currentSubjects});

  @override
  State<LevelsArchiveScreen> createState() => _LevelsArchiveScreenState();
}

class _LevelsArchiveScreenState extends State<LevelsArchiveScreen> {
  List<Map<String, dynamic>> _archives = [];
  bool _loading = true;
  bool _archivingNow = false;

  @override
  void initState() {
    super.initState();
    _loadArchives();
  }

  Future<void> _loadArchives() async {
    setState(() => _loading = true);
    final items = await LevelArchiveManager.getAllArchivedLevels();
    if (mounted) {
      setState(() {
        _archives = items;
        _loading = false;
      });
    }
  }

  int _detectLevelNumber() {
    final lbl = AppPrefs.activeLevelLabel;
    if (lbl.contains('الخامس')) return 5;
    if (lbl.contains('الرابع')) return 4;
    if (lbl.contains('الثالث')) return 3;
    if (lbl.contains('الثاني')) return 2;
    return 1;
  }

  Future<void> _archiveCurrentLevel() async {
    setState(() => _archivingNow = true);
    final lvl = _detectLevelNumber();
    await LevelArchiveManager.exportFullLevelArchive(
      levelNumber: lvl,
      subjects: widget.currentSubjects,
      materialsBySubject: {},
      questionsBySubject: {},
      referencesBySubject: {},
    );
    if (mounted) {
      setState(() => _archivingNow = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            AppPrefs.tr(
              '✅ تم حفظ وأرشفة ${AppPrefs.activeLevelLabel} بجميع مواده وملفاته أوفلاين.',
              '✅ Archived ${AppPrefs.activeLevelLabel} offline successfully.',
            ),
          ),
          backgroundColor: Colors.green,
        ),
      );
      _loadArchives();
    }
  }

  Future<void> _importArchiveJson() async {
    final res = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['json'],
    );
    if (res != null && res.files.single.path != null) {
      await LevelArchiveManager.importLevelArchiveFile(File(res.files.single.path!));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('✅ تم استيراد أرشيف المستوى بنجاح'),
            backgroundColor: Colors.green,
          ),
        );
        _loadArchives();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? AppPrefs.darkCardBg : Colors.white;
    final primary = AppPrefs.primaryColor;

    return Directionality(
      textDirection: AppPrefs.textDirection,
      child: Scaffold(
        backgroundColor: AppPrefs.activeScaffoldBg,
        appBar: AppBar(
          title: Text(
            AppPrefs.tr('أرشيف المستويات والمواد', 'Levels & Materials Archive'),
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
          ),
          actions: [
            IconButton(
              tooltip: 'استيراد أرشيف (.json)',
              icon: const Icon(Icons.file_open_rounded),
              onPressed: _importArchiveJson,
            ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFF0A2E2A), Color(0xFF0F4C45)],
                ),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.inventory_2_rounded, color: Colors.tealAccent, size: 26),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          AppPrefs.activeLevelLabel,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 15.5,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'احفظ نسخة كاملة من مواد المستوى الحالي بملفاتها وأسئلتها ومراجعها لتبقى متاحة أوفلاين في جميع الأعوام القادمة.',
                    style: TextStyle(color: Colors.white70, fontSize: 12.5, height: 1.5),
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    height: 46,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.tealAccent,
                        foregroundColor: Colors.black,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      icon: _archivingNow
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.archive_rounded),
                      label: Text(
                        AppPrefs.tr('حفظ وأرشفة المستوى الحالي الآن', 'Archive Current Level Now'),
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      onPressed: _archivingNow ? null : _archiveCurrentLevel,
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 20),
            Text(
              AppPrefs.tr('المستويات المحفوظة في الأرشيف', 'Saved Level Archives'),
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
            ),
            const SizedBox(height: 10),

            if (_loading)
              const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator()))
            else if (_archives.isEmpty)
              Container(
                padding: const EdgeInsets.all(28),
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: const Column(
                  children: [
                    Icon(Icons.folder_off_rounded, size: 46, color: Colors.grey),
                    SizedBox(height: 10),
                    Text(
                      'لا توجد مستويات مؤرشفة بعد.\nاضغط على زر الأرشفة بالأعلى لحفظ المستوى الحالي.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.grey, height: 1.5),
                    ),
                  ],
                ),
              )
            else
              ..._archives.map((arc) {
                final lvlNum = (arc['level_number'] as num?)?.toInt() ?? 1;
                final label = (arc['level_label'] ?? 'المستوى $lvlNum').toString();
                final subs = (arc['subjects'] as List?) ?? [];
                final exportedAt = (arc['exported_at'] ?? '').toString().split('T').first;

                return Card(
                  color: cardBg,
                  margin: const EdgeInsets.only(bottom: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    leading: CircleAvatar(
                      backgroundColor: primary.withOpacity(0.14),
                      child: const Icon(Icons.folder_special_rounded, color: primary),
                    ),
                    title: Text(label, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                    subtitle: Text('المواد: ${subs.length} • تاريخ الحفظ: $exportedAt'),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: 'مشاركة ملف الأرشيف',
                          icon: const Icon(Icons.share_rounded, color: primary),
                          onPressed: () async {
                            final dir = await getApplicationDocumentsDirectory();
                            final file = File('${dir.path}/Sonaa_AlDawa_Level${lvlNum}_Archive.json');
                            if (!file.existsSync()) {
                              await file.writeAsString(jsonEncode(arc));
                            }
                            await Share.shareXFiles([XFile(file.path)], text: 'أرشيف $label - صناع الدواء');
                          },
                        ),
                        IconButton(
                          tooltip: 'حذف الأرشيف',
                          icon: const Icon(Icons.delete_outline_rounded, color: Colors.redAccent),
                          onPressed: () async {
                            await LevelArchiveManager.deleteArchivedLevel(lvlNum);
                            _loadArchives();
                          },
                        ),
                      ],
                    ),
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => _ArchivedLevelDetailScreen(archiveData: arc),
                        ),
                      );
                    },
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }
}

class _ArchivedLevelDetailScreen extends StatelessWidget {
  final Map<String, dynamic> archiveData;
  const _ArchivedLevelDetailScreen({required this.archiveData});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? AppPrefs.darkCardBg : Colors.white;
    final label = (archiveData['level_label'] ?? 'أرشيف المستوى').toString();
    final subjects = (archiveData['subjects'] as List?)
            ?.map((e) => Map<String, dynamic>.from(e as Map))
            .toList() ??
        [];
    final materialsMap = Map<String, dynamic>.from((archiveData['materials'] as Map?) ?? {});
    final offlinePaths = Map<String, dynamic>.from((archiveData['offline_paths'] as Map?) ?? {});

    return Directionality(
      textDirection: AppPrefs.textDirection,
      child: Scaffold(
        backgroundColor: AppPrefs.activeScaffoldBg,
        appBar: AppBar(title: Text(label)),
        body: subjects.isEmpty
            ? const Center(child: Text('لا توجد مواد في هذا الأرشيف'))
            : ListView.builder(
                padding: const EdgeInsets.all(16),
                itemCount: subjects.length,
                itemBuilder: (_, idx) {
                  final sub = subjects[idx];
                  final sid = (sub['id'] ?? '').toString();
                  final sName = AppLocalizer.localizeSubjectName(sub);
                  final vis = AppPrefs.subjectVisuals(sName);
                  final mats = (materialsMap[sid] as List?)
                          ?.map((e) => Map<String, dynamic>.from(e as Map))
                          .toList() ??
                      [];

                  return Card(
                    color: cardBg,
                    margin: const EdgeInsets.only(bottom: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                    child: ExpansionTile(
                      leading: CircleAvatar(
                        backgroundColor: vis.color.withOpacity(0.14),
                        child: Icon(vis.icon, color: vis.color),
                      ),
                      title: Text(sName, style: const TextStyle(fontWeight: FontWeight.bold)),
                      subtitle: Text('عدد الملفات المؤرشفة: ${mats.length}'),
                      children: mats.isEmpty
                          ? [
                              const Padding(
                                padding: EdgeInsets.all(14),
                                child: Text('لا توجد ملفات مؤرشفة لهذه المادة', style: TextStyle(color: Colors.grey)),
                              )
                            ]
                          : mats.map((m) {
                              final mid = (m['id'] ?? m['title']).toString();
                              final mTitle = (m['title'] ?? '').toString();
                              final mUrl = (m['file_url'] ?? '').toString();
                              final localPath = (offlinePaths[mid] ?? '').toString();
                              final fType = (m['file_type'] ?? 'pdf').toString().toLowerCase();

                              return ListTile(
                                leading: Icon(Icons.description_rounded, color: vis.color),
                                title: Text(mTitle, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
                                subtitle: Text(localPath.isNotEmpty ? 'متاح أوفلاين ✓' : fType.toUpperCase()),
                                trailing: const Icon(Icons.auto_stories_rounded, color: AppPrefs.pharmaPrimary),
                                onTap: () {
                                  WpsStyleDocumentViewerScreen.openAnyFile(
                                    context,
                                    title: mTitle,
                                    extension: fType,
                                    fileUrl: mUrl,
                                    localFilePath: localPath.isNotEmpty ? localPath : null,
                                    accentColor: vis.color,
                                  );
                                },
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
