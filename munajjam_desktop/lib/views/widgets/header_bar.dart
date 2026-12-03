import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';
import '../../core/localization/app_locale.dart';
import '../../core/theme/app_theme.dart';
import '../../providers/alignment_provider.dart';
import '../../services/audio_service.dart';
import '../../services/batch_alignment_service.dart';
import '../../services/qa_notes_service.dart';
import '../../services/single_alignment_service.dart';
import 'batch_alignment_modal.dart';
import 'config_modal.dart';
import 'hybrid_alignment_modal.dart';
import 'qa_notes_modal.dart';
import 'surah_selector_modal.dart';

class HeaderBar extends StatefulWidget {
  final VoidCallback? onLanguageToggle;
  final String currentLocale;

  const HeaderBar({
    super.key,
    this.onLanguageToggle,
    this.currentLocale = 'ar',
  });

  /// دالة مساعدة مشتركة للحفظ المباشر (Ctrl+S) أو التصدير باسم موحّد
  static Future<void> handleQuickSave(BuildContext context, AlignmentProvider alignProvider) async {
    if (alignProvider.segments.isEmpty) return;

    if (alignProvider.currentJsonPath != null && alignProvider.currentJsonPath!.isNotEmpty) {
      final ok = await alignProvider.saveInPlace();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              ok
                  ? 'تم حفظ التعديلات مباشرةً في: ${p.basename(alignProvider.currentJsonPath!)} ✓'
                  : 'فشل الحفظ المباشر في الملف الأصلي',
            ),
            backgroundColor: ok ? AppColors.primaryEmerald : AppColors.dangerRed,
          ),
        );
      }
      return;
    }

    await handleExportAs(context, alignProvider, mode: 'marqoom');
  }

  /// تصدير باسم جديد مع الحفاظ على الاسم القياسي الموحّد وخيارات صيغة مرقوم (كاملة أو مضغوطة)
  static Future<void> handleExportAs(
    BuildContext context,
    AlignmentProvider alignProvider, {
    String mode = 'marqoom', // marqoom | compact
  }) async {
    if (alignProvider.segments.isEmpty) return;

    await alignProvider.ensureAudioSha256();

    final String jsonString;
    final String dialogTitle;
    final String defaultFileName = alignProvider.getDefaultExportFileName();

    if (mode == 'compact') {
      jsonString = alignProvider.generateExportJson(minified: true);
      dialogTitle = 'تصدير JSON مضغوط للإنتاج (Compact)';
    } else {
      jsonString = alignProvider.generateExportJson();
      dialogTitle = 'تصدير ملف التوقيتات JSON (صيغة مرقوم)';
    }

    final initialDir = alignProvider.currentJsonPath != null
        ? p.dirname(alignProvider.currentJsonPath!)
        : null;

    final outputFile = await FilePicker.platform.saveFile(
      dialogTitle: dialogTitle,
      fileName: defaultFileName,
      initialDirectory: initialDir,
      type: FileType.custom,
      allowedExtensions: ['json'],
    );

    if (outputFile != null) {
      await File(outputFile).writeAsString(jsonString, encoding: utf8);
      if (mode == 'marqoom') {
        alignProvider.markSavedToPath(outputFile);
      }
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('تم حفظ الملف بنجاح (شامل تعديلاتك اليدوية): ${p.basename(outputFile)}'),
            backgroundColor: AppColors.primaryEmerald,
          ),
        );
      }
    }
  }

  @override
  State<HeaderBar> createState() => _HeaderBarState();
}

class _HeaderBarState extends State<HeaderBar> {
  final SingleAlignmentService _singleService = SingleAlignmentService();
  final BatchAlignmentService _batchService = BatchAlignmentService();
  final QaNotesService _notesService = QaNotesService();

  @override
  void initState() {
    super.initState();
    _singleService.addListener(_onServiceChanged);
    _batchService.addListener(_onServiceChanged);
    _notesService.addListener(_onServiceChanged);
  }

  @override
  void dispose() {
    _singleService.removeListener(_onServiceChanged);
    _batchService.removeListener(_onServiceChanged);
    _notesService.removeListener(_onServiceChanged);
    super.dispose();
  }

  void _onServiceChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _handleCloseOrSwitchSession(BuildContext context, AlignmentProvider alignProvider) async {
    if (alignProvider.hasUnsavedChanges) {
      final res = await showDialog<String>(
        context: context,
        builder: (ctx) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            backgroundColor: AppColors.surfaceCard,
            title: const Text('إغلاق الجلسة الحالية', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
            content: const Text('لديك تعديلات غير محفوظة. هل تريد حفظها قبل إغلاق الجلسة؟'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, 'cancel'), child: const Text('إلغاء')),
              TextButton(
                onPressed: () => Navigator.pop(ctx, 'discard'),
                child: const Text('إغلاق بدون حفظ', style: TextStyle(color: AppColors.dangerRed)),
              ),
              ElevatedButton(
                onPressed: () => Navigator.pop(ctx, 'save'),
                style: ElevatedButton.styleFrom(backgroundColor: AppColors.primaryEmerald),
                child: const Text('حفظ وإغلاق', style: TextStyle(color: Colors.white)),
              ),
            ],
          ),
        ),
      );
      if (res == null || res == 'cancel') return;
      if (res == 'save' && context.mounted) {
        await HeaderBar.handleQuickSave(context, alignProvider);
      }
    }
    await alignProvider.clearSession();
  }

  Future<void> _handleImportJson(BuildContext context, AlignmentProvider alignProvider) async {
    final result = await FilePicker.platform.pickFiles(
      dialogTitle: 'اختر ملف التزمين (JSON)',
      type: FileType.custom,
      allowedExtensions: ['json'],
    );

    if (result == null || result.files.single.path == null) return;
    final filePath = result.files.single.path!;
    final file = File(filePath);
    final jsonString = await file.readAsString();

    final jsonDir = p.dirname(filePath);
    final initialAudioDir =
        p.basename(jsonDir).toLowerCase() == 'alignments'
            ? p.dirname(jsonDir)
            : jsonDir;

    String? pickedAudioPath;
    final audioResult = await FilePicker.platform.pickFiles(
      dialogTitle: 'اختر الملف الصوتي المقابل لملف التزمين (أو إلغاء للاحتفاظ بالصوت الحالي إن كان لنفس السورة)',
      initialDirectory: initialAudioDir,
      type: FileType.custom,
      allowedExtensions: ['mp3', 'wav', 'm4a', 'aac', 'ogg', 'flac', 'opus'],
    );
    if (audioResult != null && audioResult.files.single.path != null) {
      pickedAudioPath = audioResult.files.single.path!;
    }

    final success = await alignProvider.importAlignmentFromJson(
      jsonString: jsonString,
      audioPath: pickedAudioPath,
      jsonPath: filePath,
    );

    final loadedAudioPath = alignProvider.localAudioPath;
    if (success && loadedAudioPath != null && File(loadedAudioPath).existsSync()) {
      unawaited(AudioService().loadAudioSource(loadedAudioPath, isLocal: true));
    }

    if (context.mounted) {
      if (success) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'تم استيراد: ${p.basename(filePath)} (${alignProvider.lastIntegrityNote ?? "بنجاح"})',
            ),
            backgroundColor: AppColors.primaryEmerald,
          ),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              alignProvider.lastImportError ?? 'تعذر فك ملف التزمين. يرجى التأكد من صحة صيغة الـ JSON',
            ),
            backgroundColor: AppColors.dangerRed,
          ),
        );
      }
    }
  }

  Widget _buildToolbarDivider() {
    return Container(
      width: 1,
      height: 20,
      margin: const EdgeInsets.symmetric(horizontal: 8),
      color: AppColors.glassBorder,
    );
  }

  Widget _buildToolbarButton({
    required VoidCallback onTap,
    required Widget child,
    String? tooltip,
    Color? backgroundColor,
    Gradient? gradient,
    Color? borderColor,
    List<BoxShadow>? boxShadow,
    EdgeInsetsGeometry padding = const EdgeInsets.symmetric(horizontal: 11),
  }) {
    final btn = Container(
      height: 34,
      decoration: BoxDecoration(
        color: gradient == null ? (backgroundColor ?? AppColors.glassCard) : null,
        gradient: gradient,
        borderRadius: BorderRadius.circular(9),
        border: gradient == null
            ? Border.all(color: borderColor ?? AppColors.glassBorder)
            : null,
        boxShadow: boxShadow,
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(9),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(9),
          child: Padding(
            padding: padding,
            child: Center(child: child),
          ),
        ),
      ),
    );
    return tooltip != null ? Tooltip(message: tooltip, child: btn) : btn;
  }

  Widget _buildSegmentAction({
    required VoidCallback onTap,
    required IconData icon,
    required Color iconColor,
    required String label,
    String? tooltip,
    Color? backgroundColor,
    Color? textColor,
    BorderRadius? borderRadius,
  }) {
    final child = Material(
      color: backgroundColor ?? Colors.transparent,
      borderRadius: borderRadius ?? BorderRadius.zero,
      child: InkWell(
        onTap: onTap,
        borderRadius: borderRadius ?? BorderRadius.zero,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 15, color: iconColor),
              const SizedBox(width: 5),
              Text(
                label,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: textColor ?? AppColors.textPrimary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return tooltip != null ? Tooltip(message: tooltip, child: child) : child;
  }

  @override
  Widget build(BuildContext context) {
    final alignProvider = context.watch<AlignmentProvider>();
    final isRTL = widget.currentLocale == 'ar';
    final audioFileName = alignProvider.localAudioPath?.split(RegExp(r'[\\/]')).last;
    final hasSegments = alignProvider.segments.isNotEmpty;
    final singleRunning = _singleService.isAligning;
    final singleDonePending = _singleService.isCompleted && !_singleService.resultApplied;
    final batchRunning = _batchService.isRunning;
    final batchPercent = (_batchService.overallProgress * 100).toInt();
    final notesCount = _notesService.unresolvedCount;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.surfaceDark.withValues(alpha: 0.85),
        border: const Border(
          bottom: BorderSide(color: AppColors.glassBorder, width: 1),
        ),
      ),
      child: Row(
        textDirection: isRTL ? TextDirection.rtl : TextDirection.ltr,
        children: [
          // Left: App Logo, Title, Active Session Badge & Close Session Button
          Row(
            mainAxisSize: MainAxisSize.min,
            textDirection: isRTL ? TextDirection.rtl : TextDirection.ltr,
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      AppColors.primaryEmerald.withValues(alpha: 0.25),
                      AppColors.primaryTeal.withValues(alpha: 0.15),
                    ],
                  ),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.primaryEmerald.withValues(alpha: 0.4)),
                ),
                child: const Icon(Icons.waves_rounded, color: AppColors.primaryEmerald, size: 20),
              ),
              const SizedBox(width: 10),
              Text(
                AppLocale.get(context, 'appTitle', localeCode: widget.currentLocale),
                style: const TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.bold,
                  color: AppColors.textPrimary,
                  letterSpacing: 0.2,
                ),
              ),

              if (audioFileName != null || hasSegments) ...[
                const SizedBox(width: 10),
                Tooltip(
                  message: [
                    if (alignProvider.khatmaName != null) 'الختمة: ${alignProvider.khatmaName}',
                    if (alignProvider.localAudioPath != null) 'الصوت: ${alignProvider.localAudioPath}',
                    if (alignProvider.currentJsonPath != null) 'ملف التزمين: ${alignProvider.currentJsonPath}',
                  ].join('\n'),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                    decoration: BoxDecoration(
                      color: AppColors.primaryEmerald.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: AppColors.primaryEmerald.withValues(alpha: 0.3)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.audiotrack_rounded, color: AppColors.primaryEmerald, size: 13),
                        const SizedBox(width: 5),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 150),
                          child: Text(
                            alignProvider.khatmaName ?? audioFileName ?? alignProvider.currentSurah.nameArabic,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: AppColors.primaryEmerald,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Tooltip(
                          message: 'إغلاق الجلسة الحالية / تبديل المصحف دون إغلاق البرنامج',
                          child: InkWell(
                            onTap: () => _handleCloseOrSwitchSession(context, alignProvider),
                            borderRadius: BorderRadius.circular(10),
                            child: const Icon(Icons.close_rounded, size: 14, color: AppColors.textSecondary),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),

          const SizedBox(width: 12),

          // Right: Organized Desktop Toolbar (3 logical groups, uniform 34px height)
          Expanded(
            child: Align(
              alignment: isRTL ? Alignment.centerLeft : Alignment.centerRight,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  textDirection: isRTL ? TextDirection.rtl : TextDirection.ltr,
                  children: [
                    // ── Group 1: AI Alignment (Primary + Secondary) ──
                    _buildToolbarButton(
                      onTap: () => HybridAlignmentModal.show(context, localeCode: widget.currentLocale),
                      tooltip: AppLocale.get(context, 'aiAlignment', localeCode: widget.currentLocale),
                      gradient: LinearGradient(
                        colors: singleRunning
                            ? const [Color(0xFFD97706), Color(0xFFF59E0B)]
                            : const [Color(0xFF059669), Color(0xFF0D9488), Color(0xFF10B981)],
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: (singleRunning ? AppColors.warningAmber : AppColors.primaryEmerald).withValues(alpha: 0.22),
                          blurRadius: 8,
                          offset: const Offset(0, 2),
                        ),
                      ],
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (singleRunning)
                            const SizedBox(
                              width: 13,
                              height: 13,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                            )
                          else
                            Icon(
                              singleDonePending ? Icons.check_circle_rounded : Icons.auto_awesome_rounded,
                              color: Colors.white,
                              size: 15,
                            ),
                          const SizedBox(width: 6),
                          Text(
                            singleRunning
                                ? (isRTL ? 'جاري التزمين (${_singleService.progress}%)' : 'Aligning (${_singleService.progress}%)')
                                : (singleDonePending
                                    ? (isRTL ? 'اكتمل التزمين ✓' : 'Done ✓')
                                    : (isRTL ? 'تزمين سورة' : 'Align Surah')),
                            style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(width: 6),

                    _buildToolbarButton(
                      onTap: () => BatchAlignmentModal.show(context, localeCode: widget.currentLocale),
                      tooltip: AppLocale.get(context, 'batchAlignment', localeCode: widget.currentLocale),
                      gradient: batchRunning
                          ? const LinearGradient(colors: [Color(0xFF0284C7), Color(0xFF0EA5E9)])
                          : null,
                      backgroundColor: AppColors.accentCyan.withValues(alpha: 0.12),
                      borderColor: AppColors.accentCyan.withValues(alpha: 0.42),
                      padding: const EdgeInsets.symmetric(horizontal: 11),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (batchRunning)
                            const SizedBox(
                              width: 13,
                              height: 13,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                            )
                          else
                            const Icon(Icons.playlist_play_rounded, color: AppColors.accentCyan, size: 16),
                          const SizedBox(width: 5),
                          Text(
                            batchRunning
                                ? (isRTL ? 'الختمة ($batchPercent%)' : 'Batch ($batchPercent%)')
                                : (isRTL ? 'تزمين ختمة' : 'Batch Align'),
                            style: TextStyle(
                              color: batchRunning ? Colors.white : AppColors.textPrimary,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),

                    _buildToolbarDivider(),

                    // ── Group 2: Unified File Actions Cluster (Save | Import | Export ▾) ──
                    Container(
                      height: 34,
                      decoration: BoxDecoration(
                        color: AppColors.glassCard,
                        borderRadius: BorderRadius.circular(9),
                        border: Border.all(
                          color: alignProvider.hasUnsavedChanges
                              ? AppColors.warningAmber.withValues(alpha: 0.65)
                              : AppColors.glassBorder,
                        ),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(8.5),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          textDirection: isRTL ? TextDirection.rtl : TextDirection.ltr,
                          children: [
                            if (hasSegments) ...[
                              _buildSegmentAction(
                                onTap: () => HeaderBar.handleQuickSave(context, alignProvider),
                                icon: alignProvider.hasUnsavedChanges ? Icons.save_rounded : Icons.save_outlined,
                                iconColor: alignProvider.hasUnsavedChanges ? Colors.black : AppColors.primaryEmerald,
                                label: alignProvider.hasUnsavedChanges
                                    ? (isRTL ? 'حفظ *' : 'Save *')
                                    : (isRTL ? 'حفظ' : 'Save'),
                                backgroundColor: alignProvider.hasUnsavedChanges ? AppColors.warningAmber : null,
                                textColor: alignProvider.hasUnsavedChanges ? Colors.black : AppColors.textPrimary,
                                tooltip: alignProvider.currentJsonPath != null
                                    ? 'حفظ مباشر فوق الملف الأصلي (Ctrl+S):\n${alignProvider.currentJsonPath}'
                                    : 'حفظ ملف التوقيتات JSON (Ctrl+S)',
                              ),
                              Container(width: 1, height: 18, color: AppColors.glassBorder),
                            ],
                            _buildSegmentAction(
                              onTap: () => _handleImportJson(context, alignProvider),
                              icon: Icons.file_open_rounded,
                              iconColor: AppColors.primaryEmerald,
                              label: isRTL ? 'استيراد' : 'Import',
                              tooltip: AppLocale.get(context, 'importJson', localeCode: widget.currentLocale),
                            ),
                            if (hasSegments) ...[
                              Container(width: 1, height: 18, color: AppColors.glassBorder),
                              PopupMenuButton<String>(
                                tooltip: 'خيارات التصدير (صيغة مرقوم الكاملة / Compact)',
                                color: AppColors.surfaceCard,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  side: const BorderSide(color: AppColors.glassBorder),
                                ),
                                onSelected: (mode) => HeaderBar.handleExportAs(context, alignProvider, mode: mode),
                                itemBuilder: (ctx) => const [
                                  PopupMenuItem(
                                    value: 'marqoom',
                                    child: Row(
                                      children: [
                                        Icon(Icons.file_download_rounded, size: 16, color: AppColors.primaryEmerald),
                                        SizedBox(width: 8),
                                        Text('تصدير باسم... (صيغة مرقوم الكاملة)'),
                                      ],
                                    ),
                                  ),
                                  PopupMenuItem(
                                    value: 'compact',
                                    child: Row(
                                      children: [
                                        Icon(Icons.compress_rounded, size: 16, color: AppColors.accentCyan),
                                        SizedBox(width: 8),
                                        Text('تصدير مضغوط للإنتاج (Compact JSON)'),
                                      ],
                                    ),
                                  ),
                                ],
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 10),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(Icons.file_download_rounded, color: AppColors.primaryTeal, size: 15),
                                      const SizedBox(width: 5),
                                      Text(
                                        isRTL ? 'تصدير' : 'Export',
                                        style: const TextStyle(color: AppColors.textPrimary, fontSize: 11.5, fontWeight: FontWeight.w600),
                                      ),
                                      const Icon(Icons.arrow_drop_down_rounded, color: AppColors.textSecondary, size: 16),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),

                    _buildToolbarDivider(),

                    // ── Group 3: Surah Context, QA Notes & Compact Utilities ──
                    _buildToolbarButton(
                      onTap: () {
                        showDialog(
                          context: context,
                          builder: (ctx) => SurahSelectorModal(localeCode: widget.currentLocale),
                        );
                      },
                      tooltip: isRTL ? 'تبديل السورة' : 'Select Surah',
                      padding: const EdgeInsets.symmetric(horizontal: 9),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                            decoration: BoxDecoration(
                              color: AppColors.primaryEmerald.withValues(alpha: 0.2),
                              borderRadius: BorderRadius.circular(5),
                            ),
                            child: Text(
                              '${alignProvider.selectedSurahId}',
                              style: const TextStyle(
                                color: AppColors.primaryEmerald,
                                fontSize: 10.5,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            isRTL ? alignProvider.currentSurah.nameArabic : alignProvider.currentSurah.nameTransliteration,
                            style: const TextStyle(color: AppColors.textPrimary, fontSize: 11.5, fontWeight: FontWeight.w600),
                          ),
                          const SizedBox(width: 2),
                          const Icon(Icons.arrow_drop_down_rounded, size: 15, color: AppColors.textSecondary),
                        ],
                      ),
                    ),

                    const SizedBox(width: 6),

                    _buildToolbarButton(
                      onTap: () => QaNotesModal.show(context, localeCode: widget.currentLocale),
                      tooltip: 'ملاحظات وعلامات مراجعة الختمة',
                      borderColor: notesCount > 0 ? AppColors.warningAmber.withValues(alpha: 0.45) : AppColors.glassBorder,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.bookmarks_rounded,
                            color: notesCount > 0 ? AppColors.warningAmber : AppColors.textSecondary,
                            size: 14,
                          ),
                          const SizedBox(width: 5),
                          Text(
                            notesCount > 0
                                ? (isRTL ? 'ملاحظات ($notesCount)' : 'Notes ($notesCount)')
                                : (isRTL ? 'ملاحظات' : 'Notes'),
                            style: TextStyle(
                              color: notesCount > 0 ? AppColors.warningAmber : AppColors.textPrimary,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(width: 6),

                    // Compact Settings Icon Button
                    _buildToolbarButton(
                      onTap: () {
                        showDialog(
                          context: context,
                          builder: (ctx) => ConfigModal(localeCode: widget.currentLocale),
                        );
                      },
                      tooltip: AppLocale.get(context, 'settings', localeCode: widget.currentLocale),
                      padding: const EdgeInsets.symmetric(horizontal: 9),
                      child: const Icon(Icons.tune_rounded, color: AppColors.textSecondary, size: 16),
                    ),

                    // Compact Language Toggle Button
                    if (widget.onLanguageToggle != null) ...[
                      const SizedBox(width: 6),
                      _buildToolbarButton(
                        onTap: widget.onLanguageToggle!,
                        tooltip: widget.currentLocale == 'ar' ? 'Switch to English' : 'التبديل إلى العربية',
                        padding: const EdgeInsets.symmetric(horizontal: 9),
                        child: Text(
                          widget.currentLocale == 'ar' ? 'EN' : 'ع',
                          style: const TextStyle(
                            color: AppColors.primaryTeal,
                            fontSize: 11.5,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
