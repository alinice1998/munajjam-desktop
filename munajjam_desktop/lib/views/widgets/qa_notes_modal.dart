import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import '../../core/theme/app_theme.dart';
import '../../models/alignment_models.dart';
import '../../providers/alignment_provider.dart';
import '../../services/audio_service.dart';
import '../../services/batch_alignment_service.dart';
import '../../services/qa_notes_service.dart';

class QaNotesModal extends StatefulWidget {
  final String localeCode;

  const QaNotesModal({super.key, this.localeCode = 'ar'});

  static Future<void> show(BuildContext context, {String localeCode = 'ar'}) {
    return showDialog<void>(
      context: context,
      builder: (ctx) => QaNotesModal(localeCode: localeCode),
    );
  }

  @override
  State<QaNotesModal> createState() => _QaNotesModalState();
}

class _QaNotesModalState extends State<QaNotesModal> {
  final QaNotesService _notesService = QaNotesService();
  String _filter = 'all'; // all | unresolved | recurring | single

  @override
  void initState() {
    super.initState();
    _notesService.addListener(_onChanged);
  }

  @override
  void dispose() {
    _notesService.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _navigateToNote(QaNoteItem item) async {
    final alignProvider = context.read<AlignmentProvider>();
    if (alignProvider.selectedSurahId == item.surahId && alignProvider.segments.isNotEmpty) {
      Navigator.pop(context);
      alignProvider.jumpToAyahNumber(item.ayahNumber);
      AudioService().seek(item.timestamp);
      return;
    }

    // محاولة فتح السورة من الختمة المحملة في BatchAlignmentService
    final batch = BatchAlignmentService();
    final match = batch.previewableItems.where((b) => b.surahId == item.surahId).toList();
    if (match.isNotEmpty && match.first.outputJsonPath != null) {
      final bItem = match.first;
      final jsonStr = await File(bItem.outputJsonPath!).readAsString();
      await alignProvider.importAlignmentFromJson(
        jsonString: jsonStr,
        audioPath: bItem.audioPath,
        jsonPath: bItem.outputJsonPath,
        khatmaName: batch.khatmaDisplayName,
        overrideSurahId: bItem.surahId,
      );
      if (mounted) Navigator.pop(context);
      if (File(bItem.audioPath).existsSync()) {
        await AudioService().loadAudioSource(bItem.audioPath, isLocal: true);
      }
      alignProvider.jumpToAyahNumber(item.ayahNumber);
      AudioService().seek(item.timestamp);
    } else if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('افتح سورة ${item.surahName} أولاً للانتقال إلى الآية ${item.ayahNumber}'),
          backgroundColor: AppColors.warningAmber,
        ),
      );
    }
  }

  void _showAddCurrentNoteDialog() {
    final alignProvider = context.read<AlignmentProvider>();
    final curIdx = alignProvider.currentSegmentIndex ?? 0;
    final hasSeg = alignProvider.segments.isNotEmpty && curIdx < alignProvider.segments.length;
    final ayahNum = hasSeg ? alignProvider.segments[curIdx].ayahNumber : 1;
    final ts = hasSeg ? alignProvider.segments[curIdx].start : AudioService().currentSeconds;

    final ctrl = TextEditingController();
    String tag = 'recurring';
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            backgroundColor: AppColors.surfaceCard,
            title: Text('إضافة ملاحظة — ${alignProvider.currentSurah.nameArabic} : آية $ayahNum', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
            content: SizedBox(
              width: 420,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      ChoiceChip(
                        label: const Text('خطأ متكرر', style: TextStyle(fontSize: 11)),
                        selected: tag == 'recurring',
                        selectedColor: AppColors.dangerRed.withValues(alpha: 0.3),
                        onSelected: (_) => setDlg(() => tag = 'recurring'),
                      ),
                      const SizedBox(width: 8),
                      ChoiceChip(
                        label: const Text('حالة فردية', style: TextStyle(fontSize: 11)),
                        selected: tag == 'single',
                        selectedColor: AppColors.warningAmber.withValues(alpha: 0.3),
                        onSelected: (_) => setDlg(() => tag = 'single'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: ctrl,
                    maxLines: 3,
                    autofocus: true,
                    decoration: const InputDecoration(
                      hintText: 'اكتب تفاصيل الملاحظة...',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
              ElevatedButton(
                onPressed: () async {
                  await _notesService.addNote(
                    surahId: alignProvider.selectedSurahId,
                    ayahNumber: ayahNum,
                    timestamp: ts,
                    tag: tag,
                    note: ctrl.text,
                  );
                  if (ctx.mounted) Navigator.pop(ctx);
                },
                style: ElevatedButton.styleFrom(backgroundColor: AppColors.primaryEmerald),
                child: const Text('حفظ', style: TextStyle(color: Colors.white)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isRTL = widget.localeCode == 'ar';
    final all = _notesService.notes;
    final filtered = all.where((n) {
      if (_filter == 'unresolved') return !n.isResolved;
      if (_filter == 'recurring') return n.tag == 'recurring';
      if (_filter == 'single') return n.tag == 'single';
      return true;
    }).toList();

    return Directionality(
      textDirection: isRTL ? TextDirection.rtl : TextDirection.ltr,
      child: Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        child: Container(
          width: 720,
          height: 620,
          decoration: BoxDecoration(
            color: AppColors.surfaceCard,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.warningAmber.withValues(alpha: 0.35), width: 1.5),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                decoration: BoxDecoration(
                  color: AppColors.surfaceDark.withValues(alpha: 0.85),
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(15)),
                  border: Border(bottom: BorderSide(color: AppColors.glassBorder.withValues(alpha: 0.5))),
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: AppColors.warningAmber.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(Icons.bookmarks_rounded, color: AppColors.warningAmber, size: 20),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'ملاحظات وعلامات مراجعة الختمة (${all.length})',
                            style: GoogleFonts.cairo(fontSize: 15.5, fontWeight: FontWeight.bold, color: Colors.white),
                          ),
                          const Text(
                            'تُحفظ تلقائياً في ملف qa_notes.json داخل المجلد الأب للختمة (خارج alignments/)',
                            style: TextStyle(fontSize: 11, color: AppColors.textMuted),
                          ),
                        ],
                      ),
                    ),
                    ElevatedButton.icon(
                      onPressed: _showAddCurrentNoteDialog,
                      icon: const Icon(Icons.add_rounded, size: 15, color: Colors.white),
                      label: const Text('ملاحظة للآية الحالية', style: TextStyle(fontSize: 11, color: Colors.white)),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primaryEmerald,
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton(
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close_rounded, color: AppColors.textSecondary, size: 20),
                    ),
                  ],
                ),
              ),

              // Filter Chips
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                child: Row(
                  children: [
                    _buildFilterChip('all', 'الكل (${all.length})'),
                    const SizedBox(width: 6),
                    _buildFilterChip('unresolved', 'غير محلولة (${_notesService.unresolvedCount})'),
                    const SizedBox(width: 6),
                    _buildFilterChip('recurring', 'أخطاء متكررة'),
                    const SizedBox(width: 6),
                    _buildFilterChip('single', 'حالات فردية'),
                  ],
                ),
              ),

              const Divider(height: 1, color: AppColors.glassBorder),

              // Notes List
              Expanded(
                child: filtered.isEmpty
                    ? const Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.bookmark_border_rounded, size: 46, color: AppColors.textMuted),
                            SizedBox(height: 10),
                            Text('لا توجد ملاحظات مراجعة مسجلة بعد', style: TextStyle(color: AppColors.textSecondary, fontSize: 13)),
                            SizedBox(height: 4),
                            Text('يمكنك إضافة ملاحظة من بطاقة أي آية أو بالنقر بالزر الأيمن على الموجة', style: TextStyle(color: AppColors.textMuted, fontSize: 11)),
                          ],
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.all(14),
                        itemCount: filtered.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (context, idx) {
                          final item = filtered[idx];
                          final tagColor = item.tag == 'recurring' ? AppColors.dangerRed : AppColors.warningAmber;
                          return Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: item.isResolved
                                  ? AppColors.scoreHigh.withValues(alpha: 0.06)
                                  : AppColors.surfaceDark.withValues(alpha: 0.7),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: item.isResolved
                                    ? AppColors.scoreHigh.withValues(alpha: 0.35)
                                    : tagColor.withValues(alpha: 0.3),
                              ),
                            ),
                            child: Row(
                              children: [
                                Checkbox(
                                  value: item.isResolved,
                                  activeColor: AppColors.scoreHigh,
                                  onChanged: (_) => _notesService.toggleResolved(item.id),
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                            decoration: BoxDecoration(
                                              color: AppColors.primaryEmerald.withValues(alpha: 0.15),
                                              borderRadius: BorderRadius.circular(5),
                                            ),
                                            child: Text(
                                              '${item.surahId}. ${item.surahName} • آية ${item.ayahNumber}',
                                              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppColors.primaryEmerald),
                                            ),
                                          ),
                                          const SizedBox(width: 6),
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                            decoration: BoxDecoration(
                                              color: tagColor.withValues(alpha: 0.15),
                                              borderRadius: BorderRadius.circular(5),
                                            ),
                                            child: Text(
                                              item.tag == 'recurring' ? 'خطأ متكرر' : 'حالة فردية',
                                              style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: tagColor),
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Text(
                                            '${item.timestamp.toStringAsFixed(2)}s',
                                            style: const TextStyle(fontSize: 10.5, fontFamily: 'monospace', color: AppColors.textMuted),
                                          ),
                                        ],
                                      ),
                                      if (item.note.isNotEmpty) ...[
                                        const SizedBox(height: 6),
                                        Text(
                                          item.note,
                                          style: TextStyle(
                                            fontSize: 12.5,
                                            color: item.isResolved ? AppColors.textMuted : Colors.white,
                                            decoration: item.isResolved ? TextDecoration.lineThrough : null,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                ElevatedButton.icon(
                                  onPressed: () => _navigateToNote(item),
                                  icon: const Icon(Icons.near_me_rounded, size: 14, color: Colors.white),
                                  label: const Text('انتقال', style: TextStyle(fontSize: 11, color: Colors.white)),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: AppColors.primaryEmerald,
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                    minimumSize: Size.zero,
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                  ),
                                ),
                                IconButton(
                                  onPressed: () => _notesService.deleteNote(item.id),
                                  icon: const Icon(Icons.delete_outline_rounded, size: 16, color: AppColors.dangerRed),
                                  tooltip: 'حذف الملاحظة',
                                ),
                              ],
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFilterChip(String id, String label) {
    final sel = _filter == id;
    return InkWell(
      onTap: () => setState(() => _filter = id),
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: sel ? AppColors.primaryEmerald.withValues(alpha: 0.2) : AppColors.surfaceDark,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: sel ? AppColors.primaryEmerald : AppColors.glassBorder),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: sel ? FontWeight.bold : FontWeight.normal,
            color: sel ? AppColors.primaryEmerald : AppColors.textSecondary,
          ),
        ),
      ),
    );
  }
}
