import 'package:flutter/material.dart';
import 'app_prefs.dart';

class CourseItem {
  final TextEditingController name;
  double hours;
  final TextEditingController grade;

  CourseItem(String defaultName, this.hours)
      : name = TextEditingController(text: defaultName),
        grade = TextEditingController();
}

class GpaScreen extends StatefulWidget {
  const GpaScreen({super.key});

  @override
  State<GpaScreen> createState() => _GpaScreenState();
}

class _GpaScreenState extends State<GpaScreen> {
  final List<CourseItem> _courses = [
    CourseItem('', 3.0),
    CourseItem('', 3.0),
    CourseItem('', 3.0),
    CourseItem('', 2.0),
  ];

  final _prevGpaCtrl = TextEditingController();
  final _prevHoursCtrl = TextEditingController();

  double _semesterGpa = 0.0;
  double _cumulativeGpa = 0.0;
  double _totalSemesterHours = 0.0;

  void _calculate() {
    double totalPoints = 0;
    double totalHours = 0;

    for (final c in _courses) {
      final grade = double.tryParse(c.grade.text.trim());
      if (grade != null && grade >= 0 && grade <= 100) {
        totalPoints += grade * c.hours;
        totalHours += c.hours;
      }
    }

    final semGpa = totalHours > 0 ? totalPoints / totalHours : 0.0;
    final prevGpa = double.tryParse(_prevGpaCtrl.text.trim()) ?? 0.0;
    final prevHours = double.tryParse(_prevHoursCtrl.text.trim()) ?? 0.0;

    double cumGpa = semGpa;
    if (prevHours > 0 && prevGpa > 0) {
      cumGpa = ((prevGpa * prevHours) + totalPoints) / (prevHours + totalHours);
    }

    setState(() {
      _totalSemesterHours = totalHours;
      _semesterGpa = semGpa;
      _cumulativeGpa = cumGpa;
    });
  }

  String _getEstimate(double avg) {
    if (avg == 0) return '-';
    if (avg >= 90) return AppPrefs.tr('ممتاز', 'Excellent');
    if (avg >= 80) return AppPrefs.tr('جيد جداً', 'Very Good');
    if (avg >= 65) return AppPrefs.tr('جيد', 'Good');
    if (avg >= 50) return AppPrefs.tr('مقبول', 'Pass');
    return AppPrefs.tr('راسب', 'Fail');
  }

  @override
  Widget build(BuildContext context) {
    final primary = AppPrefs.primaryColor;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Directionality(
      textDirection: AppPrefs.textDirection,
      child: Scaffold(
        backgroundColor: AppPrefs.activeScaffoldBg,
        appBar: AppBar(
          title: Text(AppPrefs.tr('حاسبة المعدل الفصلي والتراكمي', 'Semester & Cumulative GPA')),
          actions: [
            IconButton(
              icon: const Icon(Icons.add_circle_outline),
              tooltip: AppPrefs.tr('إضافة مادة', 'Add Course'),
              onPressed: () {
                setState(() {
                  _courses.add(CourseItem('', 2.0));
                });
              },
            ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: isDark ? AppPrefs.activeCardBg : const Color(0xFF0F2926),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: primary.withOpacity(0.5)),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  Column(
                    children: [
                      Text(AppPrefs.tr('المعدل الفصلي', 'Semester GPA'),
                          style: const TextStyle(color: Colors.white70, fontSize: 12)),
                      const SizedBox(height: 4),
                      Text(
                        '${_semesterGpa.toStringAsFixed(2)}%',
                        style: const TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.bold,
                            color: Colors.tealAccent),
                      ),
                      Text(_getEstimate(_semesterGpa),
                          style: const TextStyle(fontSize: 12, color: Colors.white)),
                    ],
                  ),
                  Container(width: 1, height: 45, color: Colors.white24),
                  Column(
                    children: [
                      Text(AppPrefs.tr('المعدل التراكمي', 'Cumulative GPA'),
                          style: const TextStyle(color: Colors.white70, fontSize: 12)),
                      const SizedBox(height: 4),
                      Text(
                        '${_cumulativeGpa.toStringAsFixed(2)}%',
                        style: const TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.bold,
                            color: Colors.amberAccent),
                      ),
                      Text('${AppPrefs.tr('الساعات:', 'Hours:')} ${_totalSemesterHours.toInt()}',
                          style: const TextStyle(fontSize: 12, color: Colors.white)),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            ExpansionTile(
              title: Text(
                  AppPrefs.tr('إضافة المعدل التراكمي السابق (اختياري)',
                      'Add Previous Cumulative GPA (Optional)'),
                  style: const TextStyle(fontSize: 14)),
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _prevGpaCtrl,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          onChanged: (_) => _calculate(),
                          decoration: InputDecoration(
                            labelText: AppPrefs.tr('المعدل السابق (%)', 'Previous GPA (%)'),
                            border: const OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: _prevHoursCtrl,
                          keyboardType: TextInputType.number,
                          onChanged: (_) => _calculate(),
                          decoration: InputDecoration(
                            labelText: AppPrefs.tr('الساعات المنجزة سابقاً', 'Completed Hours'),
                            border: const OutlineInputBorder(),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            ...List.generate(_courses.length, (index) {
              final item = _courses[index];
              return Card(
                color: AppPrefs.activeCardBg,
                margin: const EdgeInsets.only(bottom: 10),
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: TextField(
                          controller: item.name,
                          decoration: InputDecoration(
                            labelText: '${AppPrefs.tr('المادة', 'Course')} ${index + 1}',
                            border: const OutlineInputBorder(),
                            contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      DropdownButton<double>(
                        value: item.hours,
                        items: [
                          DropdownMenuItem(value: 1.0, child: Text(AppPrefs.tr('1 س', '1 hr'))),
                          DropdownMenuItem(value: 2.0, child: Text(AppPrefs.tr('2 س', '2 hrs'))),
                          DropdownMenuItem(value: 3.0, child: Text(AppPrefs.tr('3 س', '3 hrs'))),
                          DropdownMenuItem(value: 4.0, child: Text(AppPrefs.tr('4 س', '4 hrs'))),
                        ],
                        onChanged: (val) {
                          if (val != null) {
                            setState(() => item.hours = val);
                            _calculate();
                          }
                        },
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 2,
                        child: TextField(
                          controller: item.grade,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          onChanged: (_) => _calculate(),
                          decoration: InputDecoration(
                            labelText: AppPrefs.tr('الدرجة', 'Grade'),
                            border: const OutlineInputBorder(),
                            contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          ),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.delete_outline, color: Colors.redAccent, size: 20),
                        onPressed: () {
                          setState(() => _courses.removeAt(index));
                          _calculate();
                        },
                      ),
                    ],
                  ),
                ),
              );
            }),
          ],
        ),
      ),
    );
  }
}
