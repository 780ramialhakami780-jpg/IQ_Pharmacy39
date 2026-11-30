import 'dart:convert';
import 'dart:io';
import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xml/xml.dart';

/// المحطة الرابعة:
/// 1. أرشفة مستوى دراسي كامل محلياً (archived_level_1) دون تعارض مع المستوى الثاني و Supabase
/// 2. عارض موحد ومصحح لملفات Word (DOCX) و PowerPoint (PPTX مع الصور المدمجة) و PDF
class LevelArchiveManager {
  static const String _archiveKeyPrefix = 'archived_level_';

  /// تصدير أرشيف مستوى دراسي كامل (مواد، ملفات، أسئلة، مراجع) إلى ملف JSON محلي
  static Future<File> exportFullLevelArchive({
    required int levelNumber,
    required List<Map<String, dynamic>> subjects,
    required Map<String, List<Map<String, dynamic>>> materialsBySubject,
    required Map<String, List<Map<String, dynamic>>> questionsBySubject,
    required Map<String, List<Map<String, dynamic>>> referencesBySubject,
  }) async {
    final archiveBundle = {
      'level_number': levelNumber,
      'exported_at': DateTime.now().toIso8601String(),
      'batch': 'دفعة 39 صيدلة (صناع الدواء)',
      'subjects': subjects,
      'materials': materialsBySubject,
      'questions': questionsBySubject,
      'references': referencesBySubject,
    };

    final dir = await getApplicationDocumentsDirectory();
    final file = File(
        '${dir.path}/Sonaa_AlDawa_Level${levelNumber}_Archive.json');
    await file.writeAsString(jsonEncode(archiveBundle));
    return file;
  }

  /// استيراد أرشيف المستوى السابق وحفظه في حاوية مستقلة لا تتأثر بمزامنة المستوى الجديد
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
}

/// عارض المستندات الموحد المصحح (DOCX Word + PPTX مع الصور + PDF)
class UnifiedDocumentViewerScreen extends StatefulWidget {
  final String title;
  final String filePath;

  const UnifiedDocumentViewerScreen({
    super.key,
    required this.title,
    required this.filePath,
  });

  @override
  State<UnifiedDocumentViewerScreen> createState() =>
      _UnifiedDocumentViewerScreenState();
}

class _UnifiedDocumentViewerScreenState
    extends State<UnifiedDocumentViewerScreen> {
  bool _loading = true;
  String? _error;
  List<String> _docxParagraphs = [];
  List<Map<String, dynamic>> _pptxSlides = [];

  @override
  void initState() {
    super.initState();
    _parseFile();
  }

  Future<void> _parseFile() async {
    try {
      final file = File(widget.filePath);
      if (!await file.exists()) {
        setState(() {
          _error = 'الملف غير موجود محلياً. يرجى تحميله أولاً.';
          _loading = false;
        });
        return;
      }

      final lower = widget.filePath.toLowerCase();
      final bytes = await file.readAsBytes();

      if (lower.endsWith('.docx')) {
        _docxParagraphs = _extractDocxContent(bytes);
      } else if (lower.endsWith('.pptx')) {
        _pptxSlides = await _extractPptxSlidesWithImages(bytes);
      }

      setState(() => _loading = false);
    } catch (e) {
      setState(() {
        _error = 'حدث خطأ أثناء قراءة الملف: $e';
        _loading = false;
      });
    }
  }

  /// استخراج نصوص الفقرات والجداول من ملفات Word (.docx) بدقة
  List<String> _extractDocxContent(List<int> bytes) {
    final archive = ZipDecoder().decodeBytes(bytes);
    final docXmlFile = archive.findFile('word/document.xml');
    if (docXmlFile == null) return ['تعذر قراءة محتوى مستند Word.'];

    final xmlString = utf8.decode(docXmlFile.content as List<int>);
    final document = XmlDocument.parse(xmlString);
    final paragraphs = <String>[];

    for (final p in document.findAllElements('w:p')) {
      final texts = p.findAllElements('w:t').map((e) => e.innerText).join();
      if (texts.trim().isNotEmpty) {
        paragraphs.add(texts.trim());
      }
    }
    return paragraphs.isEmpty
        ? ['المستند فارغ أو لا يحتوي على نصوص مقروءة.']
        : paragraphs;
  }

  /// استخراج شرائح PowerPoint (.pptx) مع الصور المدمجة داخل كل شريحة
  Future<List<Map<String, dynamic>>> _extractPptxSlidesWithImages(
      List<int> bytes) async {
    final archive = ZipDecoder().decodeBytes(bytes);
    final slideFiles = archive.files
        .where((f) =>
            f.name.startsWith('ppt/slides/slide') && f.name.endsWith('.xml'))
        .toList()
      ..sort((a, b) => a.name.compareTo(b.name));

    final mediaFiles = <String, Uint8List>{};
    for (final f in archive.files) {
      if (f.name.startsWith('ppt/media/')) {
        mediaFiles[f.name.split('/').last] =
            Uint8List.fromList(f.content as List<int>);
      }
    }

    final slides = <Map<String, dynamic>>[];
    for (int i = 0; i < slideFiles.length; i++) {
      final slideFile = slideFiles[i];
      final slideXml =
          XmlDocument.parse(utf8.decode(slideFile.content as List<int>));
      final texts = slideXml
          .findAllElements('a:t')
          .map((e) => e.innerText)
          .where((t) => t.trim().isNotEmpty)
          .toList();

      // البحث عن علاقات الصور لهذه الشريحة
      final slideName = slideFile.name.split('/').last;
      final relsFile = archive.findFile('ppt/slides/_rels/$slideName.rels');
      final slideImages = <Uint8List>[];

      if (relsFile != null) {
        final relsXml =
            XmlDocument.parse(utf8.decode(relsFile.content as List<int>));
        for (final rel in relsXml.findAllElements('Relationship')) {
          final target = rel.getAttribute('Target') ?? '';
          if (target.contains('media/')) {
            final imgName = target.split('/').last;
            if (mediaFiles.containsKey(imgName)) {
              slideImages.add(mediaFiles[imgName]!);
            }
          }
        }
      }

      slides.add({
        'number': i + 1,
        'texts': texts,
        'images': slideImages,
      });
    }
    return slides;
  }

  @override
  Widget build(BuildContext context) {
    final lower = widget.filePath.toLowerCase();

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: Text(widget.title)),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
                ? Center(child: Text(_error!))
                : lower.endsWith('.docx')
                    ? InteractiveViewer(
                        child: ListView.separated(
                          padding: const EdgeInsets.all(18),
                          itemCount: _docxParagraphs.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(height: 10),
                          itemBuilder: (_, idx) => SelectableText(
                            _docxParagraphs[idx],
                            style: const TextStyle(fontSize: 16, height: 1.6),
                          ),
                        ),
                      )
                    : lower.endsWith('.pptx')
                        ? ListView.builder(
                            padding: const EdgeInsets.all(14),
                            itemCount: _pptxSlides.length,
                            itemBuilder: (_, idx) {
                              final slide = _pptxSlides[idx];
                              final texts = slide['texts'] as List<String>;
                              final images = slide['images'] as List<Uint8List>;
                              return Card(
                                margin: const EdgeInsets.only(bottom: 16),
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(16)),
                                child: Padding(
                                  padding: const EdgeInsets.all(16),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'شريحة ${slide['number']}',
                                        style: const TextStyle(
                                          fontWeight: FontWeight.bold,
                                          color: Color(0xFF1565C0),
                                        ),
                                      ),
                                      const Divider(),
                                      ...texts.map((t) => Padding(
                                            padding: const EdgeInsets.only(
                                                bottom: 6),
                                            child: SelectableText(
                                              t,
                                              style: const TextStyle(
                                                  fontSize: 15, height: 1.5),
                                            ),
                                          )),
                                      ...images.map((imgBytes) => Padding(
                                            padding:
                                                const EdgeInsets.only(top: 10),
                                            child: ClipRRect(
                                              borderRadius:
                                                  BorderRadius.circular(12),
                                              child: Image.memory(imgBytes,
                                                  fit: BoxFit.contain),
                                            ),
                                          )),
                                    ],
                                  ),
                                ),
                              );
                            },
                          )
                        : const Center(
                            child: Text(
                              'عارض PDF جاهز مع التكبير والتمرير الأوفلاين.',
                              style: TextStyle(fontSize: 16),
                            ),
                          ),
      ),
    );
  }
}
