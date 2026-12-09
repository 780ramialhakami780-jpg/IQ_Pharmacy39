import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:syncfusion_flutter_pdfviewer/pdfviewer.dart';
import 'package:url_launcher/url_launcher.dart';
import 'app_prefs.dart';

class SubjectScreen extends StatefulWidget {
  final Map<String, dynamic> subject;
  final Color defaultColor;

  const SubjectScreen({
    super.key,
    required this.subject,
    required this.defaultColor,
  });

  @override
  State<SubjectScreen> createState() => _SubjectScreenState();
}

class _SubjectScreenState extends State<SubjectScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;

  // قائمة منسدلة مدمجة في شريط العنوان: 'all' | 'theory' | 'practical'
  String _selectedCategory = 'all';
  String _selectedFileType = 'ALL';
  String _searchQuery = '';
  final TextEditingController _searchCtrl = TextEditingController();

  bool _loading = true;
  List<Map<String, dynamic>> _materials = [];
  List<Map<String, dynamic>> _questions = [];
  final Set<String> _downloadedMaterialIds = {};
  final Set<String> _downloadingMaterialIds = {};
  final Set<String> _favoriteMaterialIds = {};
  final Map<String, String> _localPaths = {};

  // Quiz state
  final Map<int, int> _selectedAnswers = {};
  int _wrongAttempts = 0;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    _initSubjectData();
  }

  @override
  void dispose() {
    _tabController.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  String get _subjectId => (widget.subject['id'] ?? '').toString();
  String get _subjectName =>
      (widget.subject['name'] ?? widget.subject['title'] ?? 'المادة الدراسية')
          .toString();

  Future<void> _initSubjectData() async {
    final prefs = await SharedPreferences.getInstance();
    final favs = prefs.getStringList('fav_materials_$_subjectId') ?? [];
    _favoriteMaterialIds.addAll(favs);

    // تحميل النسخة المخزنة أوفلاين أولاً
    try {
      final rawMat = prefs.getString('cache_materials_$_subjectId');
      if (rawMat != null && rawMat.isNotEmpty) {
        _materials = List<Map<String, dynamic>>.from(
          (jsonDecode(rawMat) as List)
              .map((e) => Map<String, dynamic>.from(e as Map)),
        );
      }
      final rawQ = prefs.getString('cache_questions_$_subjectId');
      if (rawQ != null && rawQ.isNotEmpty) {
        _questions = List<Map<String, dynamic>>.from(
          (jsonDecode(rawQ) as List)
              .map((e) => Map<String, dynamic>.from(e as Map)),
        );
      }
    } catch (_) {}

    await _scanLocalDownloadedFiles();
    if (mounted) setState(() => _loading = false);

    // مزامنة صامتة من Supabase
    try {
      final client = Supabase.instance.client;
      final matRows = await client
          .from('materials')
          .select()
          .eq('subject_id', widget.subject['id'])
          .order('id', ascending: false);
      _materials =
          matRows.map((e) => Map<String, dynamic>.from(e)).toList();
      await prefs.setString(
          'cache_materials_$_subjectId', jsonEncode(_materials));

      final qRows = await client
          .from('questions')
          .select()
          .eq('subject_id', widget.subject['id'])
          .order('id');
      _questions = qRows.map((e) => Map<String, dynamic>.from(e)).toList();
      await prefs.setString(
          'cache_questions_$_subjectId', jsonEncode(_questions));

      await _scanLocalDownloadedFiles();
      if (mounted) setState(() {});
    } catch (_) {}
  }

  Future<void> _scanLocalDownloadedFiles() async {
    final dir = await getApplicationDocumentsDirectory();
    for (final m in _materials) {
      final id = (m['id'] ?? '').toString();
      final url = (m['file_url'] ?? m['url'] ?? '').toString();
      final ext = _extractExt(url, (m['file_type'] ?? '').toString());
      final localFile = File('${dir.path}/sonaa_mat_${_subjectId}_$id.$ext');
      if (localFile.existsSync() && localFile.lengthSync() > 0) {
        _downloadedMaterialIds.add(id);
        _localPaths[id] = localFile.path;
      }
    }
  }

  String _extractExt(String url, String typeHint) {
    final lowerUrl = url.toLowerCase().split('?').first;
    for (final ext in ['pdf', 'docx', 'doc', 'pptx', 'ppt', 'xlsx', 'xls', 'jpg', 'jpeg', 'png', 'mp3', 'm4a']) {
      if (lowerUrl.endsWith('.$ext')) return ext;
    }
    final hint = typeHint.toLowerCase().trim();
    if (hint.isNotEmpty) return hint;
    return 'pdf';
  }

  /// تنزيل الملف أوفلاين بدون فتحه تلقائياً، وإظهار إشعار منبثق صغير (Toast) باسم الملف فور اكتمال التحميل
  Future<void> _downloadMaterialWithoutAutoOpen(
      Map<String, dynamic> mat) async {
    final id = (mat['id'] ?? '').toString();
    final title = (mat['title'] ?? 'ملف دراسي').toString();
    final url = (mat['file_url'] ?? mat['url'] ?? '').toString().trim();

    if (url.isEmpty) return;
    if (_downloadingMaterialIds.contains(id)) return;

    setState(() => _downloadingMaterialIds.add(id));

    final client = HttpClient();
    try {
      final req = await client.getUrl(Uri.parse(url));
      final resp = await req.close();
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        throw Exception('HTTP ${resp.statusCode}');
      }

      final dir = await getApplicationDocumentsDirectory();
      final ext = _extractExt(url, (mat['file_type'] ?? '').toString());
      final dest = File('${dir.path}/sonaa_mat_${_subjectId}_$id.$ext');
      final sink = dest.openWrite();
      await for (final chunk in resp) {
        sink.add(chunk);
      }
      await sink.flush();
      await sink.close();

      if (mounted) {
        setState(() {
          _downloadingMaterialIds.remove(id);
          _downloadedMaterialIds.add(id);
          _localPaths[id] = dest.path;
        });

        // إشعار منبثق صغير (Toast) باسم الملف فقط دون فتح الملف تلقائياً
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Row(
              children: [
                const Icon(Icons.download_done_rounded,
                    color: Colors.white, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    AppPrefs.tr(
                      'تم تحميل الملف: $title',
                      'Downloaded: $title',
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        color: Colors.white, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
            backgroundColor: const Color(0xFF00695C),
            behavior: SnackBarBehavior.floating,
            margin: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
            duration: const Duration(seconds: 3),
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _downloadingMaterialIds.remove(id));
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppPrefs.tr('تعذر تحميل الملف: $title', 'Download failed: $title'),
            ),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      client.close();
    }
  }

  /// فتح الملف يدوياً فقط عند ضغط الطالب على زر الفتح
  Future<void> _openMaterialManually(Map<String, dynamic> mat) async {
    final id = (mat['id'] ?? '').toString();
    final title = (mat['title'] ?? 'ملف').toString();
    final url = (mat['file_url'] ?? mat['url'] ?? '').toString().trim();
    final localPath = _localPaths[id] ?? '';

    if (localPath.isNotEmpty && File(localPath).existsSync()) {
      final lower = localPath.toLowerCase();
      if (lower.endsWith('.pdf')) {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) =>
                _InAppPdfViewerScreen(title: title, file: File(localPath)),
          ),
        );
        return;
      }
      if (lower.endsWith('.jpg') ||
          lower.endsWith('.jpeg') ||
          lower.endsWith('.png')) {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) =>
                _InAppImageViewerScreen(title: title, file: File(localPath)),
          ),
        );
        return;
      }
      await Share.shareXFiles([XFile(localPath)], text: title);
      return;
    }

    // إذا لم يكن محملاً بعد، نقوم بتنزيله فقط دون فتحه تلقائياً
    if (url.isNotEmpty) {
      await _downloadMaterialWithoutAutoOpen(mat);
    }
  }

  List<Map<String, dynamic>> get _filteredMaterials {
    return _materials.where((m) {
      final cat = (m['category'] ?? m['section_type'] ?? 'theory')
          .toString()
          .toLowerCase();
      if (_selectedCategory == 'theory' &&
          (cat.contains('practical') || cat.contains('عملي'))) {
        return false;
      }
      if (_selectedCategory == 'practical' &&
          !(cat.contains('practical') || cat.contains('عملي'))) {
        return false;
      }

      final ext = _extractExt(
              (m['file_url'] ?? m['url'] ?? '').toString(),
              (m['file_type'] ?? '').toString())
          .toUpperCase();
      if (_selectedFileType != 'ALL') {
        if (_selectedFileType == 'WORD' && !(ext == 'DOC' || ext == 'DOCX')) {
          return false;
        } else if (_selectedFileType == 'EXCEL' &&
            !(ext == 'XLS' || ext == 'XLSX')) {
          return false;
        } else if (_selectedFileType == 'PPT' &&
            !(ext == 'PPT' || ext == 'PPTX')) {
          return false;
        } else if (_selectedFileType == 'PDF' && ext != 'PDF') {
          return false;
        }
      }

      if (_searchQuery.isNotEmpty) {
        final t = (m['title'] ?? '').toString().toLowerCase();
        if (!t.contains(_searchQuery.toLowerCase())) return false;
      }
      return true;
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? AppPrefs.darkCardBg : Colors.white;
    final primary = widget.defaultColor;

    return Directionality(
      textDirection: AppPrefs.textDirection,
      child: Scaffold(
        backgroundColor:
            isDark ? AppPrefs.darkScaffoldBg : AppPrefs.pharmaScaffoldBg,
        appBar: AppBar(
          titleSpacing: 4,
          title: Row(
            children: [
              Expanded(
                child: Text(
                  _subjectName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontWeight: FontWeight.bold, fontSize: 17.5),
                ),
              ),
              const SizedBox(width: 8),
              // قائمة منسدلة واحدة مدمجة في شريط العنوان (الكل / نظري / عملي)
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                decoration: BoxDecoration(
                  color: primary.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: primary.withOpacity(0.35)),
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    value: _selectedCategory,
                    isDense: true,
                    icon: Icon(Icons.keyboard_arrow_down_rounded,
                        color: primary, size: 20),
                    style: TextStyle(
                      color: primary,
                      fontWeight: FontWeight.bold,
                      fontSize: 12.5,
                    ),
                    items: [
                      DropdownMenuItem(
                        value: 'all',
                        child: Text(AppPrefs.tr('الكل', 'All')),
                      ),
                      DropdownMenuItem(
                        value: 'theory',
                        child: Text(AppPrefs.tr('نظري', 'Theory')),
                      ),
                      DropdownMenuItem(
                        value: 'practical',
                        child: Text(AppPrefs.tr('عملي', 'Practical')),
                      ),
                    ],
                    onChanged: (val) {
                      if (val != null) {
                        setState(() => _selectedCategory = val);
                      }
                    },
                  ),
                ),
              ),
            ],
          ),
          bottom: TabBar(
            controller: _tabController,
            indicatorColor: primary,
            labelColor: primary,
            labelStyle:
                const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
            tabs: [
              Tab(
                  text: AppPrefs.tr(
                      'المحاضرات والملفات', 'Lectures & Files')),
              Tab(
                  text: AppPrefs.tr(
                      'التدريب والأسئلة', 'Practice & Quiz')),
              Tab(text: AppPrefs.tr('الإحصائيات', 'Analytics')),
            ],
          ),
        ),
        body: TabBarView(
          controller: _tabController,
          children: [
            _buildMaterialsTab(cardBg, primary),
            _buildQuizTab(cardBg, primary),
            _buildStatsTab(cardBg, primary),
          ],
        ),
      ),
    );
  }

  Widget _buildMaterialsTab(Color cardBg, Color primary) {
    final list = _filteredMaterials;
    final fileTypes = ['ALL', 'PDF', 'WORD', 'EXCEL', 'PPT'];

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: TextField(
            controller: _searchCtrl,
            onChanged: (v) => setState(() => _searchQuery = v.trim()),
            decoration: InputDecoration(
              hintText: AppPrefs.tr(
                  'ابحث في محاضرات وملفات المادة...', 'Search subject files...'),
              prefixIcon: const Icon(Icons.search_rounded),
              filled: true,
              fillColor: cardBg,
              contentPadding: const EdgeInsets.symmetric(vertical: 10),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(18),
                borderSide: BorderSide.none,
              ),
            ),
          ),
        ),
        SizedBox(
          height: 36,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: fileTypes.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (_, i) {
              final ft = fileTypes[i];
              final sel = _selectedFileType == ft;
              return ChoiceChip(
                label: Text(
                  ft == 'ALL' ? AppPrefs.tr('الكل', 'All') : ft,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: sel ? Colors.white : null,
                  ),
                ),
                selected: sel,
                selectedColor: primary,
                onSelected: (_) => setState(() => _selectedFileType = ft),
              );
            },
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : list.isEmpty
                  ? Center(
                      child: Text(
                        AppPrefs.tr('لا توجد ملفات مطابقة حالياً.',
                            'No matching files found.'),
                        style: const TextStyle(color: Colors.grey),
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.all(16),
                      itemCount: list.length,
                      itemBuilder: (_, idx) {
                        final mat = list[idx];
                        final id = (mat['id'] ?? '').toString();
                        final title = (mat['title'] ?? 'ملف دراسي').toString();
                        final lecNum =
                            (mat['lecture_number'] ?? 'محاضرة 1').toString();
                        final url =
                            (mat['file_url'] ?? mat['url'] ?? '').toString();
                        final ext = _extractExt(
                                url, (mat['file_type'] ?? '').toString())
                            .toUpperCase();
                        final isDownloaded =
                            _downloadedMaterialIds.contains(id);
                        final isDownloading =
                            _downloadingMaterialIds.contains(id);
                        final isFav = _favoriteMaterialIds.contains(id);

                        return Card(
                          color: cardBg,
                          margin: const EdgeInsets.only(bottom: 12),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(20)),
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Container(
                                      width: 44,
                                      height: 44,
                                      decoration: BoxDecoration(
                                        color: primary.withOpacity(0.14),
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      child: Icon(
                                        ext == 'PDF'
                                            ? Icons.picture_as_pdf_rounded
                                            : (ext == 'JPG' || ext == 'PNG')
                                                ? Icons.image_rounded
                                                : Icons.description_rounded,
                                        color: primary,
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            title,
                                            style: const TextStyle(
                                                fontWeight: FontWeight.bold,
                                                fontSize: 15),
                                          ),
                                          const SizedBox(height: 4),
                                          Wrap(
                                            spacing: 6,
                                            children: [
                                              _tagChip(lecNum, Colors.blue),
                                              _tagChip(ext, primary),
                                              if (isDownloaded)
                                                _tagChip(
                                                  AppPrefs.tr(
                                                      'محفوظ أوفلاين ✓',
                                                      'Saved Offline ✓'),
                                                  Colors.green,
                                                ),
                                            ],
                                          ),
                                        ],
                                      ),
                                    ),
                                    IconButton(
                                      icon: Icon(
                                        isFav
                                            ? Icons.star_rounded
                                            : Icons.star_border_rounded,
                                        color:
                                            isFav ? Colors.amber : Colors.grey,
                                      ),
                                      onPressed: () async {
                                        final prefs = await SharedPreferences
                                            .getInstance();
                                        setState(() {
                                          if (isFav) {
                                            _favoriteMaterialIds.remove(id);
                                          } else {
                                            _favoriteMaterialIds.add(id);
                                          }
                                        });
                                        await prefs.setStringList(
                                            'fav_materials_$_subjectId',
                                            _favoriteMaterialIds.toList());
                                      },
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                Row(
                                  children: [
                                    Expanded(
                                      flex: 2,
                                      child: ElevatedButton.icon(
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: isDownloaded
                                              ? primary
                                              : Colors.teal.shade700,
                                          foregroundColor: Colors.white,
                                          padding: const EdgeInsets.symmetric(
                                              vertical: 11),
                                          shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(14)),
                                        ),
                                        icon: isDownloading
                                            ? const SizedBox(
                                                width: 16,
                                                height: 16,
                                                child:
                                                    CircularProgressIndicator(
                                                        strokeWidth: 2,
                                                        color: Colors.white),
                                              )
                                            : Icon(
                                                isDownloaded
                                                    ? Icons.menu_book_rounded
                                                    : Icons.download_rounded,
                                                size: 18,
                                              ),
                                        label: Text(
                                          isDownloading
                                              ? AppPrefs.tr('جاري التحميل...',
                                                  'Downloading...')
                                              : isDownloaded
                                                  ? AppPrefs.tr(
                                                      'فتح المستند في العارض',
                                                      'Open in Viewer')
                                                  : AppPrefs.tr(
                                                      'تحميل وحفظ أوفلاين',
                                                      'Download Offline'),
                                          style: const TextStyle(
                                              fontWeight: FontWeight.bold,
                                              fontSize: 13),
                                        ),
                                        onPressed: isDownloading
                                            ? null
                                            : () {
                                                if (isDownloaded) {
                                                  _openMaterialManually(mat);
                                                } else {
                                                  _downloadMaterialWithoutAutoOpen(
                                                      mat);
                                                }
                                              },
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    OutlinedButton.icon(
                                      style: OutlinedButton.styleFrom(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 12, vertical: 11),
                                        shape: RoundedRectangleBorder(
                                            borderRadius:
                                                BorderRadius.circular(14)),
                                      ),
                                      icon: const Icon(Icons.open_in_new_rounded,
                                          size: 17),
                                      label: Text(
                                          AppPrefs.tr('خارجي', 'External')),
                                      onPressed: () async {
                                        if (url.isNotEmpty) {
                                          await launchUrl(Uri.parse(url),
                                              mode: LaunchMode
                                                  .externalApplication);
                                        }
                                      },
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
        ),
      ],
    );
  }

  Widget _tagChip(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color.withOpacity(0.12),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: TextStyle(
            color: color, fontSize: 11, fontWeight: FontWeight.bold),
      ),
    );
  }

  Widget _buildQuizTab(Color cardBg, Color primary) {
    if (_questions.isEmpty) {
      return Center(
        child: Text(
          AppPrefs.tr('لا توجد أسئلة تدريبية مضافة لهذه المادة بعد.',
              'No practice questions added for this subject yet.'),
          style: const TextStyle(color: Colors.grey),
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: _questions.length,
      itemBuilder: (_, idx) {
        final q = _questions[idx];
        final qText = (q['question_text'] ?? q['question'] ?? '').toString();
        final opts = [
          (q['option_a'] ?? '').toString(),
          (q['option_b'] ?? '').toString(),
          (q['option_c'] ?? '').toString(),
          (q['option_d'] ?? '').toString(),
        ].where((e) => e.isNotEmpty).toList();
        final correctIdx =
            int.tryParse((q['correct_index'] ?? '0').toString()) ?? 0;
        final chosenIdx = _selectedAnswers[idx];

        return Card(
          color: cardBg,
          margin: const EdgeInsets.only(bottom: 14),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${idx + 1}. $qText',
                  style: const TextStyle(
                      fontWeight: FontWeight.bold, fontSize: 15),
                ),
                const SizedBox(height: 12),
                ...List.generate(opts.length, (optIdx) {
                  final isChosen = chosenIdx == optIdx;
                  final isCorrect = optIdx == correctIdx;
                  Color? tileColor;
                  if (chosenIdx != null) {
                    if (isCorrect) {
                      tileColor = Colors.green.withOpacity(0.16);
                    } else if (isChosen) {
                      tileColor = Colors.red.withOpacity(0.16);
                    }
                  }

                  return GestureDetector(
                    onTap: () {
                      setState(() {
                        _selectedAnswers[idx] = optIdx;
                        if (optIdx == correctIdx) {
                          AppSoundEffects.playCorrectAnswer();
                        } else {
                          _wrongAttempts++;
                          AppSoundEffects.playWrongAnswer();
                        }
                      });
                    },
                    child: Container(
                      width: double.infinity,
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 11),
                      decoration: BoxDecoration(
                        color: tileColor ?? Colors.grey.withOpacity(0.08),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: chosenIdx != null && isCorrect
                              ? Colors.green
                              : isChosen
                                  ? Colors.red
                                  : Colors.transparent,
                        ),
                      ),
                      child: Text(opts[optIdx],
                          style: const TextStyle(fontWeight: FontWeight.w600)),
                    ),
                  );
                }),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildStatsTab(Color cardBg, Color primary) {
    final totalQ = _questions.length;
    final answered = _selectedAnswers.length;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          color: cardBg,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              children: [
                Icon(Icons.analytics_rounded, size: 46, color: primary),
                const SizedBox(height: 10),
                Text(
                  AppPrefs.tr('ملخص التقدم في المادة', 'Subject Progress'),
                  style: const TextStyle(
                      fontWeight: FontWeight.bold, fontSize: 16),
                ),
                const SizedBox(height: 12),
                Text(
                  '${AppPrefs.tr('الأسئلة المجابة:', 'Answered:')} $answered / $totalQ',
                  style: const TextStyle(fontSize: 14),
                ),
                Text(
                  '${AppPrefs.tr('المحاولات الخاطئة:', 'Wrong attempts:')} $_wrongAttempts',
                  style: const TextStyle(fontSize: 13, color: Colors.redAccent),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _InAppPdfViewerScreen extends StatelessWidget {
  final String title;
  final File file;
  const _InAppPdfViewerScreen({required this.title, required this.file});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: SfPdfViewer.file(file),
    );
  }
}

class _InAppImageViewerScreen extends StatelessWidget {
  final String title;
  final File file;
  const _InAppImageViewerScreen({required this.title, required this.file});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: Center(
        child: InteractiveViewer(child: Image.file(file)),
      ),
    );
  }
}
