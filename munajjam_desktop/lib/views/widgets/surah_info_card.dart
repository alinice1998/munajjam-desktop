import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import '../../core/localization/app_locale.dart';
import '../../core/theme/app_theme.dart';
import '../../models/batch_alignment_item.dart';
import '../../providers/alignment_provider.dart';
import '../../services/audio_service.dart';
import '../../services/batch_alignment_service.dart';

class SurahInfoCard extends StatefulWidget {
  final String localeCode;

  const SurahInfoCard({super.key, this.localeCode = 'ar'});

  @override
  State<SurahInfoCard> createState() => _SurahInfoCardState();
}

class _SurahInfoCardState extends State<SurahInfoCard> {
  final BatchAlignmentService _batchService = BatchAlignmentService();

  @override
  void initState() {
    super.initState();
    _batchService.addListener(_onBatchChanged);
  }

  @override
  void dispose() {
    _batchService.removeListener(_onBatchChanged);
    super.dispose();
  }

  void _onBatchChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _switchToBatchItem(BuildContext context, BatchAlignmentItem item) async {
    final alignProvider = context.read<AlignmentProvider>();
    if (item.surahId == alignProvider.selectedSurahId && item.outputJsonPath == alignProvider.currentJsonPath) {
      return;
    }

    // تنبيه لطيف إذا كانت هناك تعديلات غير محفوظة قبل مغادرة السورة الحالية
    if (alignProvider.hasUnsavedChanges) {
      final choice = await showDialog<String>(
        context: context,
        builder: (ctx) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            backgroundColor: AppColors.surfaceCard,
            title: const Text('تعديلات غير محفوظة', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
            content: Text('لديك تعديلات غير محفوظة على سورة ${alignProvider.currentSurah.nameArabic}. هل تريد حفظها قبل الانتقال إلى سورة ${item.surahName}؟'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, 'cancel'), child: const Text('إلغاء')),
              TextButton(
                onPressed: () => Navigator.pop(ctx, 'discard'),
                child: const Text('تجاهل والانتقال', style: TextStyle(color: AppColors.dangerRed)),
              ),
              if (alignProvider.currentJsonPath != null)
                ElevatedButton(
                  onPressed: () => Navigator.pop(ctx, 'save'),
                  style: ElevatedButton.styleFrom(backgroundColor: AppColors.primaryEmerald),
                  child: const Text('حفظ والانتقال', style: TextStyle(color: Colors.white)),
                ),
            ],
          ),
        ),
      );
      if (choice == null || choice == 'cancel') return;
      if (choice == 'save') {
        await alignProvider.saveInPlace();
      }
    }

    if (item.outputJsonPath == null || !File(item.outputJsonPath!).existsSync()) return;
    try {
      final jsonString = await File(item.outputJsonPath!).readAsString();
      final ok = await alignProvider.importAlignmentFromJson(
        jsonString: jsonString,
        audioPath: item.audioPath,
        jsonPath: item.outputJsonPath,
        khatmaName: _batchService.khatmaDisplayName,
        overrideSurahId: item.surahId,
      );
      if (ok) {
        if (File(item.audioPath).existsSync()) {
          unawaited(AudioService().loadAudioSource(item.audioPath, isLocal: true));
        }
      } else if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(alignProvider.lastImportError ?? 'فشل فتح سورة ${item.surahName}'),
            backgroundColor: AppColors.dangerRed,
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('خطأ أثناء تبديل السورة: $e'), backgroundColor: AppColors.dangerRed),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final alignProvider = context.watch<AlignmentProvider>();
    final surah = alignProvider.currentSurah;
    final isRTL = widget.localeCode == 'ar';
    final avgSim = alignProvider.averageSimilarity;
    final previewable = _batchService.previewableItems;
    final hasKhatmaSwitcher = previewable.length > 1;
    final currentMatchesBatch = previewable.any((i) => i.surahId == surah.id);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.glassCard,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.glassBorder),
      ),
      child: Row(
        textDirection: isRTL ? TextDirection.rtl : TextDirection.ltr,
        children: [
          // Surah Number Badge
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  AppColors.primaryEmerald.withValues(alpha: 0.3),
                  AppColors.primaryTeal.withValues(alpha: 0.1),
                ],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.primaryEmerald.withValues(alpha: 0.4)),
            ),
            alignment: Alignment.center,
            child: Text(
              '${surah.id}',
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.bold,
                color: Colors.white,
              ),
            ),
          ),

          const SizedBox(width: 14),

          // Surah Name + Active Khatma/Reciter Context
          Column(
            crossAxisAlignment: isRTL ? CrossAxisAlignment.start : CrossAxisAlignment.end,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    isRTL ? surah.nameArabic : surah.nameTransliteration,
                    style: GoogleFonts.amiri(
                      fontSize: 21,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                  if (alignProvider.khatmaName != null && alignProvider.khatmaName!.isNotEmpty) ...[
                    const SizedBox(width: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: AppColors.accentCyan.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: AppColors.accentCyan.withValues(alpha: 0.35)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.folder_special_rounded, size: 12, color: AppColors.accentCyan),
                          const SizedBox(width: 4),
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 200),
                            child: Text(
                              alignProvider.khatmaName!,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: AppColors.accentCyan),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    isRTL ? surah.nameTransliteration : surah.nameArabic,
                    style: const TextStyle(fontSize: 11.5, color: AppColors.textSecondary),
                  ),
                  if (alignProvider.lastIntegrityNote != null) ...[
                    const SizedBox(width: 10),
                    Text(
                      '• ${alignProvider.lastIntegrityNote!}',
                      style: TextStyle(
                        fontSize: 10.5,
                        color: alignProvider.lastIntegrityNote!.contains('تنبيه')
                            ? AppColors.warningAmber
                            : AppColors.scoreHigh,
                      ),
                    ),
                  ],
                  if (alignProvider.mp3HeaderInspection?.hasWarning == true) ...[
                    const SizedBox(width: 8),
                    Tooltip(
                      message: alignProvider.mp3HeaderInspection!.warningTitleAr,
                      child: InkWell(
                        onTap: () {
                          final info = alignProvider.mp3HeaderInspection!;
                          showDialog(
                            context: context,
                            builder: (ctx) => Directionality(
                              textDirection: TextDirection.rtl,
                              child: AlertDialog(
                                backgroundColor: AppColors.surfaceCard,
                                title: Row(
                                  children: [
                                    const Icon(Icons.warning_amber_rounded, color: AppColors.warningAmber, size: 20),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        info.warningTitleAr,
                                        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Colors.white),
                                      ),
                                    ),
                                  ],
                                ),
                                content: Text(
                                  info.warningDetailsAr,
                                  style: const TextStyle(fontSize: 12.5, height: 1.6, color: AppColors.textSecondary),
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () => Navigator.pop(ctx),
                                    child: const Text('فهمت'),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                        borderRadius: BorderRadius.circular(6),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: AppColors.warningAmber.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: AppColors.warningAmber.withValues(alpha: 0.45)),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.warning_amber_rounded, size: 12, color: AppColors.warningAmber),
                              SizedBox(width: 4),
                              Text(
                                'MP3 بلا ترويسة طول',
                                style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: AppColors.warningAmber),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),

          const SizedBox(width: 16),

          // Quick Surah Switcher for Active Khatma (التنقل السريع بين سور الختمة دون فتح نافذة الدفعات)
          if (hasKhatmaSwitcher) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              decoration: BoxDecoration(
                color: AppColors.surfaceDark,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppColors.primaryEmerald.withValues(alpha: 0.35)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Tooltip(
                    message: 'السورة السابقة في الختمة',
                    child: InkWell(
                      onTap: () {
                        final prev = _batchService.getPrevPreviewableItem(surah.id);
                        if (prev != null) _switchToBatchItem(context, prev);
                      },
                      borderRadius: BorderRadius.circular(6),
                      child: const Padding(
                        padding: EdgeInsets.all(4),
                        child: Icon(Icons.chevron_right_rounded, size: 18, color: AppColors.primaryEmerald),
                      ),
                    ),
                  ),
                  DropdownButtonHideUnderline(
                    child: DropdownButton<int>(
                      value: currentMatchesBatch ? surah.id : previewable.first.surahId,
                      isDense: true,
                      dropdownColor: AppColors.surfaceCard,
                      style: GoogleFonts.tajawal(fontSize: 12, color: Colors.white, fontWeight: FontWeight.w600),
                      items: previewable.map((item) {
                        return DropdownMenuItem<int>(
                          value: item.surahId,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text('${item.surahId}. ${item.surahName}'),
                              if (item.isReviewed) ...[
                                const SizedBox(width: 6),
                                const Icon(Icons.check_circle_rounded, size: 12, color: AppColors.scoreHigh),
                              ],
                            ],
                          ),
                        );
                      }).toList(),
                      onChanged: (targetId) {
                        if (targetId == null) return;
                        final match = previewable.firstWhere((i) => i.surahId == targetId);
                        _switchToBatchItem(context, match);
                      },
                    ),
                  ),
                  Tooltip(
                    message: 'السورة التالية في الختمة',
                    child: InkWell(
                      onTap: () {
                        final next = _batchService.getNextPreviewableItem(surah.id);
                        if (next != null) _switchToBatchItem(context, next);
                      },
                      borderRadius: BorderRadius.circular(6),
                      child: const Padding(
                        padding: EdgeInsets.all(4),
                        child: Icon(Icons.chevron_left_rounded, size: 18, color: AppColors.primaryEmerald),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],

          const Spacer(),

          // Stats: Ayahs, Breaths, Avg Similarity
          Row(
            mainAxisSize: MainAxisSize.min,
            textDirection: isRTL ? TextDirection.rtl : TextDirection.ltr,
            children: [
              Text(
                '${alignProvider.segments.length} ${AppLocale.get(context, 'ayahs', localeCode: widget.localeCode)} • ${alignProvider.breathGroups.length} ${AppLocale.get(context, 'breaths', localeCode: widget.localeCode)}',
                style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
              ),
              const SizedBox(width: 10),
              if (alignProvider.segments.isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: avgSim >= 0.95
                        ? AppColors.scoreHigh.withValues(alpha: 0.15)
                        : AppColors.scoreMed.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: avgSim >= 0.95
                          ? AppColors.scoreHigh.withValues(alpha: 0.4)
                          : AppColors.scoreMed.withValues(alpha: 0.4),
                    ),
                  ),
                  child: Text(
                    '${(avgSim * 100).toStringAsFixed(1)}% ${AppLocale.get(context, 'avg', localeCode: widget.localeCode)}',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: avgSim >= 0.95 ? AppColors.scoreHigh : AppColors.scoreMed,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
