import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'app_prefs.dart';

class StartupManager {
  static Future<void> checkOnStartup(BuildContext context) async {
    // تهيئة بدء التشغيل
  }

  static Future<void> showExitDialog(BuildContext context) async {
    final accent = Theme.of(context).colorScheme.primary;
    final cardBg = Theme.of(context).cardColor;

    final shouldExit = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: cardBg,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Row(
          children: [
            Icon(Icons.exit_to_app_rounded, color: accent),
            const SizedBox(width: 8),
            Text(
              AppPrefs.tr('تأكيد الخروج من التطبيق', 'Confirm Exit'),
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
          ],
        ),
        content: Text(
          AppPrefs.tr(
            'هل تريد إغلاق تطبيق IQ_Pharmacy39 نهائياً؟',
            'Do you want to completely close IQ_Pharmacy39?',
          ),
          style: const TextStyle(fontSize: 13.5),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(AppPrefs.tr('بقاء', 'Stay')),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.redAccent,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(
              AppPrefs.tr('خروج نهائي', 'Exit Now'),
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );

    if (shouldExit == true) {
      await SystemNavigator.pop();
      if (!kIsWeb) {
        exit(0);
      }
    }
  }
}
