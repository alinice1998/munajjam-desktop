import 'dart:async';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import '../../core/localization/app_locale.dart';
import '../../core/server_manager.dart';
import '../../core/theme/app_theme.dart';
import '../../models/surah_model.dart';
import '../../providers/alignment_provider.dart';
import '../../services/audio_service.dart';
import '../../services/single_alignment_service.dart';

class HybridAlignmentModal extends StatefulWidget {
  final String localeCode;

  const HybridAlignmentModal({super.key, this.localeCode = 'ar'});

  /// فتح النافذة مع منع الإغلاق العرضي عند النقر خارجها
  static Future<void> show(BuildContext context, {String localeCode = 'ar'}) {
    return showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => HybridAlignmentModal(localeCode: localeCode),
    );
  }

  @override
  State<HybridAlignmentModal> createState() => _HybridAlignmentModalState();
}

class _HybridAlignmentModalState extends State<HybridAlignmentModal> {
  final SingleAlignmentService _service = SingleAlignmentService();

  @override
  void initState() {
    super.initState();
    final alignProvider = context.read<AlignmentProvider>();
    _service.syncInitialFromProvider(alignProvider);
    _service.addListener(_onServiceChanged);
  }

  @override
  void dispose() {
    _service.removeListener(_onServiceChanged);
    super.dispose();
  }

  void _onServiceChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _pickAudioFile() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['mp3', 'wav', 'm4a', 'aac', 'ogg'],
    );

    if (result != null && result.files.single.path != null) {
      _service.setAudioFile(File(result.files.single.path!));
    }
  }

  Future<void> _pickJsonFile() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['json'],
    );

    if (result != null && result.files.single.path != null) {
      _service.setJsonFile(File(result.files.single.path!));
    }
  }

  Future<void> _startAlignment() async {
    final alignProvider = context.read<AlignmentProvider>();

    if (_service.selectedMethod == 'json_file') {
      if (_service.selectedJsonFile == null) {
        _service.setError('يرجى اختيار ملف التزمين (JSON) أولاً');
        return;
      }
      try {
        final jsonFile = _service.selectedJsonFile!;
        final jsonString = await jsonFile.readAsString();
        final audioPath = _service.selectedAudioFile?.path;
        final success = await alignProvider.importAlignmentFromJson(
          jsonString: jsonString,
          audioPath: audioPath,
          jsonPath: jsonFile.path,
          overrideSurahId: _service.selectedSurahId,
        );

        if (mounted) {
          if (success) {
            Navigator.pop(context);
            if (audioPath != null && File(audioPath).existsSync()) {
              unawaited(AudioService().loadAudioSource(audioPath, isLocal: true));
            }
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('تم استيراد التزمين بنجاح من: ${jsonFile.path.split(Platform.pathSeparator).last}'),
                backgroundColor: AppColors.primaryEmerald,
              ),
            );
          } else {
            _service.setError('تعذر فك ملف التزمين. يرجى التأكد من صحة صيغة الـ JSON');
          }
        }
      } catch (e) {
        _service.setError('خطأ أثناء قراءة ملف JSON: $e');
      }
      return;
    }

    await _service.startAlignment(
      alignProvider: alignProvider,
      onAutoCompleted: () {
        if (mounted) {
          Navigator.pop(context);
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('اكتمل التزمين الهجين بنجاح وتم فتحه في المحرر!'),
              backgroundColor: AppColors.primaryEmerald,
            ),
          );
        }
      },
    );
  }

  String _formatElapsed(Duration d) {
    final m = d.inMinutes.toString().padLeft(2, '0');
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final isRTL = widget.localeCode == 'ar';
    final serverManager = ServerManager();
    final isAligning = _service.isAligning;
    final selectedAudioFile = _service.selectedAudioFile;
    final selectedJsonFile = _service.selectedJsonFile;
    final selectedSurahId = _service.selectedSurahId;
    final autoDetectedSurahName = _service.autoDetectedSurahName;
    final selectedRiwaya = _service.selectedRiwaya;
    final selectedMethod = _service.selectedMethod;

    return Directionality(
      textDirection: isRTL ? TextDirection.rtl : TextDirection.ltr,
      child: Dialog(
        backgroundColor: AppColors.surfaceCard,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: AppColors.glassBorder),
        ),
        child: Container(
          width: 680,
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.90,
          ),
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header
              Row(
                textDirection: isRTL ? TextDirection.rtl : TextDirection.ltr,
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppColors.primaryEmerald.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Icons.auto_awesome, color: AppColors.primaryEmerald, size: 20),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          AppLocale.get(context, 'modalTitle', localeCode: widget.localeCode),
                          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                        ),
                        if (isAligning)
                          Text(
                            'المعالجة مستمرة حتى عند تصغير النافذة (${_service.progress}%)',
                            style: const TextStyle(fontSize: 11, color: AppColors.primaryEmerald),
                          ),
                      ],
                    ),
                  ),
                  if (isAligning)
                    Tooltip(
                      message: 'تصغير للخلفية (تستمر المعالجة ويمكنك العودة إليها من الشريط العلوي)',
                      child: Material(
                        color: AppColors.glassCard,
                        borderRadius: BorderRadius.circular(10),
                        child: InkWell(
                          onTap: () => Navigator.pop(context),
                          borderRadius: BorderRadius.circular(10),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: AppColors.glassBorder),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.picture_in_picture_alt_rounded, size: 15, color: AppColors.primaryTeal),
                                SizedBox(width: 6),
                                Text(
                                  'تصغير للخلفية',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.textPrimary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  const SizedBox(width: 6),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    tooltip: isAligning ? 'إخفاء النافذة مؤقتاً (المعالجة مستمرة)' : 'إغلاق',
                    icon: const Icon(Icons.close, size: 18),
                  ),
                ],
              ),

              const SizedBox(height: 12),

              // Server Status Tag (with 1-click Start button if server is off)
              ValueListenableBuilder<bool>(
                valueListenable: serverManager.isOnlineNotifier,
                builder: (context, online, _) {
                  return ValueListenableBuilder<bool>(
                    valueListenable: serverManager.isStartingNotifier,
                    builder: (context, starting, _) {
                      final Color statusColor = online
                          ? AppColors.scoreHigh
                          : (starting ? AppColors.warningAmber : AppColors.textSecondary);
                      return Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: statusColor.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: statusColor.withValues(alpha: 0.35),
                          ),
                        ),
                        child: Row(
                          textDirection: isRTL ? TextDirection.rtl : TextDirection.ltr,
                          children: [
                            if (starting)
                              const SizedBox(
                                width: 15,
                                height: 15,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  valueColor: AlwaysStoppedAnimation<Color>(AppColors.warningAmber),
                                ),
                              )
                            else
                              Icon(
                                online ? Icons.check_circle_outline : Icons.power_settings_new_rounded,
                                color: statusColor,
                                size: 16,
                              ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                online
                                    ? 'الخادم المحلي متصل وجاهز للمعالجة العصبية'
                                    : (starting
                                        ? 'جاري تشغيل خادم الذكاء الاصطناعي وتحميل النماذج...'
                                        : 'الخادم متوقف (وضع المراجعة الخفيف) — شغّله للبدء بالتزمين'),
                                style: TextStyle(
                                  fontSize: 12,
                                  color: online ? AppColors.scoreHigh : (starting ? AppColors.warningAmber : AppColors.textPrimary),
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            if (!online && !starting)
                              ElevatedButton.icon(
                                onPressed: () => serverManager.initAndStartServer(),
                                icon: const Icon(Icons.play_arrow_rounded, size: 15),
                                label: const Text('تشغيل الخادم', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: AppColors.primaryEmerald,
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                  minimumSize: Size.zero,
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                ),
                              ),
                            if (_service.isCompleted && !isAligning)
                              TextButton.icon(
                                onPressed: () => _service.resetForNewJob(),
                                icon: const Icon(Icons.refresh_rounded, size: 14, color: AppColors.accentCyan),
                                label: const Text('تزمين جديد', style: TextStyle(fontSize: 11, color: AppColors.accentCyan)),
                                style: TextButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                  minimumSize: Size.zero,
                                ),
                              ),
                          ],
                        ),
                      );
                    },
                  );
                },
              ),

              const SizedBox(height: 12),

              // Scrollable Settings Body
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // 1. Audio File Picker
                      InkWell(
                        onTap: isAligning ? null : _pickAudioFile,
                        borderRadius: BorderRadius.circular(12),
                        child: Container(
                          padding: const EdgeInsets.all(18),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceDark,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: selectedAudioFile != null ? AppColors.primaryEmerald : AppColors.glassBorder,
                              style: BorderStyle.solid,
                            ),
                          ),
                          child: Column(
                            children: [
                              Icon(
                                selectedAudioFile != null ? Icons.audio_file_rounded : Icons.cloud_upload_outlined,
                                color: selectedAudioFile != null ? AppColors.primaryEmerald : AppColors.textMuted,
                                size: 34,
                              ),
                              const SizedBox(height: 8),
                              Text(
                                selectedAudioFile != null
                                    ? selectedAudioFile.path.split(Platform.pathSeparator).last
                                    : AppLocale.get(context, 'dragOrBrowse', localeCode: widget.localeCode),
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: selectedAudioFile != null ? FontWeight.bold : FontWeight.normal,
                                  color: selectedAudioFile != null ? Colors.white : AppColors.textSecondary,
                                ),
                              ),
                              if (autoDetectedSurahName != null) ...[
                                const SizedBox(height: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: AppColors.primaryEmerald.withValues(alpha: 0.15),
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(
                                      color: AppColors.primaryEmerald.withValues(alpha: 0.35),
                                      width: 0.8,
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(Icons.auto_awesome, size: 12, color: AppColors.primaryEmerald),
                                      const SizedBox(width: 5),
                                      Text(
                                        'تم التعرف على السورة تلقائياً: $autoDetectedSurahName (رقم $selectedSurahId)',
                                        style: const TextStyle(
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.bold,
                                          color: AppColors.primaryEmerald,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                              if (_service.raqimMetadata != null &&
                                  (_service.raqimMetadata!.reciterCode != null ||
                                      _service.raqimMetadata!.canonicalRiwayah != null)) ...[
                                const SizedBox(height: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: AppColors.accentCyan.withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(color: AppColors.accentCyan.withValues(alpha: 0.35), width: 0.8),
                                  ),
                                  child: Text(
                                    [
                                      'معيار رقيم',
                                      if (_service.raqimMetadata!.reciterCode != null)
                                        'القارئ: ${_service.raqimMetadata!.reciterCode}',
                                      if (_service.raqimMetadata!.canonicalRiwayah != null)
                                        'الرواية: ${_service.raqimMetadata!.canonicalRiwayah}',
                                      if (_service.raqimMetadata!.bitrateKbps != null)
                                        '${_service.raqimMetadata!.bitrateKbps}kbps',
                                    ].join(' • '),
                                    style: const TextStyle(fontSize: 10.5, color: AppColors.accentCyan, fontWeight: FontWeight.w600),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),

                      if (_service.mp3Inspection?.hasWarning == true) ...[
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                          decoration: BoxDecoration(
                            color: AppColors.warningAmber.withValues(alpha: 0.11),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: AppColors.warningAmber.withValues(alpha: 0.4)),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            textDirection: isRTL ? TextDirection.rtl : TextDirection.ltr,
                            children: [
                              const Icon(Icons.warning_amber_rounded, size: 17, color: AppColors.warningAmber),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      _service.mp3Inspection!.warningTitleAr,
                                      style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: AppColors.warningAmber),
                                    ),
                                    const SizedBox(height: 3),
                                    const Text(
                                      'التزمين داخل منجّم دقيق، لكن المتصفحات والمشغّلات قد تُظهر ترحيلًا. يُنصح بالتزمين على WAV ثم التحويل برقيم 2 أو إضافة الترويسة.',
                                      style: TextStyle(fontSize: 10.5, color: AppColors.textSecondary, height: 1.4),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],

                      const SizedBox(height: 14),

                      // 2. Surah & Riwaya Selectors
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    const Text('السورة', style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                                    if (autoDetectedSurahName != null) ...[
                                      const SizedBox(width: 6),
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                        decoration: BoxDecoration(
                                          color: AppColors.primaryEmerald.withValues(alpha: 0.15),
                                          borderRadius: BorderRadius.circular(4),
                                          border: Border.all(color: AppColors.primaryEmerald.withValues(alpha: 0.3), width: 0.8),
                                        ),
                                        child: const Text(
                                          'تم التعرف تلقائياً',
                                          style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.bold, color: AppColors.primaryEmerald),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 12),
                                  decoration: BoxDecoration(
                                    color: AppColors.surfaceDark,
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(color: AppColors.glassBorder),
                                  ),
                                  child: DropdownButtonHideUnderline(
                                    child: DropdownButton<int>(
                                      value: selectedSurahId,
                                      isExpanded: true,
                                      dropdownColor: AppColors.surfaceCard,
                                      style: GoogleFonts.tajawal(
                                        fontSize: 13,
                                        color: AppColors.textPrimary,
                                        fontWeight: FontWeight.w500,
                                      ),
                                      items: allSurahsList.map((s) {
                                        return DropdownMenuItem<int>(
                                          value: s.id,
                                          child: Text(
                                            '${s.id}. ${s.nameArabic}',
                                            style: GoogleFonts.tajawal(fontSize: 13, color: AppColors.textPrimary),
                                          ),
                                        );
                                      }).toList(),
                                      onChanged: isAligning
                                          ? null
                                          : (val) {
                                              if (val != null) _service.setSurahId(val);
                                            },
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text('الرواية', style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                                const SizedBox(height: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 12),
                                  decoration: BoxDecoration(
                                    color: AppColors.surfaceDark,
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(color: AppColors.glassBorder),
                                  ),
                                  child: DropdownButtonHideUnderline(
                                    child: DropdownButton<String>(
                                      value: selectedRiwaya,
                                      isExpanded: true,
                                      dropdownColor: AppColors.surfaceCard,
                                      style: GoogleFonts.tajawal(
                                        fontSize: 13,
                                        color: AppColors.textPrimary,
                                        fontWeight: FontWeight.w500,
                                      ),
                                      items: [
                                        DropdownMenuItem(
                                          value: 'hafsh',
                                          child: Text(
                                            'حفص عن عاصم',
                                            style: GoogleFonts.tajawal(fontSize: 13, color: AppColors.textPrimary),
                                          ),
                                        ),
                                        DropdownMenuItem(
                                          value: 'warsh',
                                          child: Text(
                                            'ورش عن نافع',
                                            style: GoogleFonts.tajawal(fontSize: 13, color: AppColors.textPrimary),
                                          ),
                                        ),
                                      ],
                                      onChanged: isAligning
                                          ? null
                                          : (val) {
                                              if (val != null) _service.setRiwaya(val);
                                            },
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),

                      const SizedBox(height: 14),

                      // 3. Engine Method Choice
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('محرك التزمين والذكاء الاصطناعي', style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                          const SizedBox(height: 8),
                          _buildEngineOption(
                            id: 'hybrid',
                            title: 'المحرك الهجين فائق الدقة (مُنجّم v2)',
                            subtitle: 'دمج ثلاثي: تقطيع الأنفاس العصبي recitation-segmenter-v2 + Zipformer v3 + التدقيق المجهري Wav2Vec2',
                            icon: Icons.auto_awesome_rounded,
                            badgeText: 'الافتراضي (موصى به)',
                            badgeColor: AppColors.primaryEmerald,
                          ),
                          const SizedBox(height: 6),
                          _buildEngineOption(
                            id: 'hybrid_fuzzy',
                            title: 'المحرك التجريبي الذكي (الضبابي Fuzzy)',
                            subtitle: 'تقطيع الأنفاس العصبي + تفريغ حر ومطابقة تقريبية مرنة (للتعامل الفائق مع تلاوات التحقيق الصعبة والتكرار)',
                            icon: Icons.psychology_alt_rounded,
                            badgeText: 'تجريبي',
                            badgeColor: AppColors.repetitionPurple,
                          ),
                          const SizedBox(height: 6),
                          _buildEngineOption(
                            id: 'zipformer',
                            title: 'محرك Zipformer الكلاسيكي (فائق السرعة)',
                            subtitle: 'تزمين مباشر وخفيف بنموذج Zipformer v3 فقط، يعمل بكفاءة على أي معالج CPU دون الحاجة لكرت شاشة',
                            icon: Icons.bolt_rounded,
                            badgeText: 'خفيف CPU',
                            badgeColor: AppColors.accentCyan,
                          ),
                          const SizedBox(height: 6),
                          _buildEngineOption(
                            id: 'json_file',
                            title: 'استيراد من ملف JSON جاهز',
                            subtitle: 'تحميل تزمين تم استخراجه مسبقاً ومعاينته مباشرة في المحرر دون تشغيل نماذج الذكاء الاصطناعي',
                            icon: Icons.file_present_rounded,
                            badgeText: 'تزمين سابق',
                            badgeColor: AppColors.accentGold,
                          ),
                        ],
                      ),

                      if (selectedMethod == 'json_file') ...[
                        const SizedBox(height: 14),
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceDark,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: AppColors.primaryEmerald.withValues(alpha: 0.5)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('ملف التوقيتات الجاهز (JSON):', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: AppColors.textPrimary)),
                              const SizedBox(height: 8),
                              InkWell(
                                onTap: isAligning ? null : _pickJsonFile,
                                borderRadius: BorderRadius.circular(8),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                  decoration: BoxDecoration(
                                    color: AppColors.surfaceCard,
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(color: AppColors.glassBorder),
                                  ),
                                  child: Row(
                                    children: [
                                      const Icon(Icons.description_outlined, color: AppColors.primaryEmerald, size: 20),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          selectedJsonFile != null
                                              ? selectedJsonFile.path.split(Platform.pathSeparator).last
                                              : 'اضغط لاختيار ملف JSON...',
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: selectedJsonFile != null ? AppColors.textPrimary : AppColors.textSecondary,
                                            fontWeight: selectedJsonFile != null ? FontWeight.bold : FontWeight.normal,
                                          ),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                      const Icon(Icons.folder_open_rounded, color: AppColors.textSecondary, size: 18),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],

                      const SizedBox(height: 14),

                      // 4. Recitation Segmentation Settings
                      if (selectedMethod == 'hybrid' || selectedMethod == 'hybrid_fuzzy') ...[
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceDark,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: AppColors.glassBorder),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  const Row(
                                    children: [
                                      Icon(Icons.air_rounded, size: 16, color: AppColors.primaryEmerald),
                                      SizedBox(width: 6),
                                      Text(
                                        'إعدادات تقطيع الأنفاس والوقف (recitation-segmenter-v2)',
                                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
                                      ),
                                    ],
                                  ),
                                  InkWell(
                                    onTap: isAligning ? null : () => _service.resetSilenceAndSpeechDefaults(),
                                    borderRadius: BorderRadius.circular(6),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: Colors.white.withValues(alpha: 0.05),
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: const Row(
                                        children: [
                                          Icon(Icons.replay_rounded, size: 12, color: AppColors.textMuted),
                                          SizedBox(width: 4),
                                          Text('استعادة الافتراضي', style: TextStyle(fontSize: 10, color: AppColors.textMuted)),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),

                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  const Text(
                                    'أدنى مدة للسكوت / الوقف (Min Silence Duration)',
                                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
                                  ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: AppColors.primaryEmerald.withValues(alpha: 0.15),
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border.all(color: AppColors.primaryEmerald.withValues(alpha: 0.3)),
                                    ),
                                    child: Text(
                                      '${_service.minSilenceMs} ms',
                                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppColors.primaryEmerald),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 2),
                              const Text(
                                'القيم الأقل = تقسيم أكثر. أنقص القيمة للقراء ذوي الوقفات السريعة.',
                                style: TextStyle(fontSize: 10, color: AppColors.textMuted),
                              ),
                              SliderTheme(
                                data: SliderTheme.of(context).copyWith(
                                  activeTrackColor: AppColors.primaryEmerald,
                                  inactiveTrackColor: Colors.white.withValues(alpha: 0.1),
                                  thumbColor: AppColors.primaryEmerald,
                                  overlayColor: AppColors.primaryEmerald.withValues(alpha: 0.2),
                                  trackHeight: 3,
                                ),
                                child: Slider(
                                  value: _service.minSilenceMs.toDouble(),
                                  min: 25.0,
                                  max: 1000.0,
                                  divisions: 39,
                                  label: '${_service.minSilenceMs} ms',
                                  onChanged: isAligning ? null : (val) => _service.setMinSilenceMs(val.round()),
                                ),
                              ),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  _buildSilenceChip('50ms', 50),
                                  _buildSilenceChip('100ms', 100),
                                  _buildSilenceChip('150ms', 150),
                                  _buildSilenceChip('200ms (افتراضي)', 200),
                                  _buildSilenceChip('300ms', 300),
                                  _buildSilenceChip('500ms', 500),
                                ],
                              ),

                              const SizedBox(height: 12),

                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  const Text(
                                    'أدنى مدة للنَّفَس / الكلام (Min Speech Duration)',
                                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
                                  ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: AppColors.primaryTeal.withValues(alpha: 0.15),
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border.all(color: AppColors.primaryTeal.withValues(alpha: 0.3)),
                                    ),
                                    child: Text(
                                      '${_service.minSpeechMs} ms',
                                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppColors.primaryTeal),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 2),
                              const Text(
                                'تُستبعد المقاطع الأقصر لفلترة أصوات الشهيق والتشويش ومنع التحديدات الوهمية.',
                                style: TextStyle(fontSize: 10, color: AppColors.textMuted),
                              ),
                              SliderTheme(
                                data: SliderTheme.of(context).copyWith(
                                  activeTrackColor: AppColors.primaryTeal,
                                  inactiveTrackColor: Colors.white.withValues(alpha: 0.1),
                                  thumbColor: AppColors.primaryTeal,
                                  overlayColor: AppColors.primaryTeal.withValues(alpha: 0.2),
                                  trackHeight: 3,
                                ),
                                child: Slider(
                                  value: _service.minSpeechMs.toDouble(),
                                  min: 200.0,
                                  max: 2000.0,
                                  divisions: 36,
                                  label: '${_service.minSpeechMs} ms',
                                  onChanged: isAligning ? null : (val) => _service.setMinSpeechMs(val.round()),
                                ),
                              ),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  _buildSpeechChip('400ms', 400),
                                  _buildSpeechChip('500ms', 500),
                                  _buildSpeechChip('750ms (افتراضي)', 750),
                                  _buildSpeechChip('1000ms', 1000),
                                  _buildSpeechChip('1500ms', 1500),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),
                      ],

                      // 5. Customizable Chunk Duration Setting
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceDark,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: AppColors.glassBorder),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                const Row(
                                  children: [
                                    Icon(Icons.tune_rounded, size: 16, color: AppColors.primaryTeal),
                                    SizedBox(width: 6),
                                    Text(
                                      'طول نافذة المعالجة العصبية (Chunk Duration)',
                                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
                                    ),
                                  ],
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: AppColors.primaryEmerald.withValues(alpha: 0.15),
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(color: AppColors.primaryEmerald.withValues(alpha: 0.3)),
                                  ),
                                  child: Text(
                                    '${_service.chunkDuration.toStringAsFixed(1)} ثانية',
                                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppColors.primaryEmerald),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            SliderTheme(
                              data: SliderTheme.of(context).copyWith(
                                activeTrackColor: AppColors.primaryEmerald,
                                inactiveTrackColor: Colors.white.withValues(alpha: 0.1),
                                thumbColor: AppColors.primaryEmerald,
                                overlayColor: AppColors.primaryEmerald.withValues(alpha: 0.2),
                                trackHeight: 3,
                              ),
                              child: Slider(
                                value: _service.chunkDuration,
                                min: 0.5,
                                max: 10.0,
                                divisions: 19,
                                label: '${_service.chunkDuration.toStringAsFixed(1)}s',
                                onChanged: isAligning ? null : (val) => _service.setChunkDuration(val),
                              ),
                            ),
                            const SizedBox(height: 4),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                _buildPresetChip('0.5s', 0.5),
                                _buildPresetChip('1.0s', 1.0),
                                _buildPresetChip('2.0s (افتراضي)', 2.0),
                                _buildPresetChip('5.0s', 5.0),
                                _buildPresetChip('10.0s', 10.0),
                              ],
                            ),
                          ],
                        ),
                      ),

                      const SizedBox(height: 14),

                      // 6. Repetition Placement Settings
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceDark,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: AppColors.glassBorder),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Row(
                              children: [
                                Icon(Icons.repeat_rounded, size: 16, color: AppColors.repetitionPurple),
                                SizedBox(width: 6),
                                Text(
                                  'توزيع تكرار الوقف والابتداء بين مقاطع الأنفاس',
                                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                Expanded(
                                  child: InkWell(
                                    onTap: isAligning ? null : () => _service.setRepetitionAttach('next'),
                                    borderRadius: BorderRadius.circular(8),
                                    child: AnimatedContainer(
                                      duration: const Duration(milliseconds: 150),
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                                      decoration: BoxDecoration(
                                        color: _service.repetitionAttach == 'next'
                                            ? AppColors.repetitionPurple.withValues(alpha: 0.18)
                                            : Colors.white.withValues(alpha: 0.04),
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(
                                          color: _service.repetitionAttach == 'next'
                                              ? AppColors.repetitionPurple
                                              : Colors.transparent,
                                          width: 1.5,
                                        ),
                                      ),
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              Icon(
                                                _service.repetitionAttach == 'next'
                                                    ? Icons.radio_button_checked_rounded
                                                    : Icons.radio_button_unchecked_rounded,
                                                size: 14,
                                                color: _service.repetitionAttach == 'next'
                                                    ? AppColors.repetitionPurple
                                                    : AppColors.textMuted,
                                              ),
                                              const SizedBox(width: 6),
                                              const Flexible(
                                                child: Text(
                                                  'ضم الإعادة للتالي (موصى به)',
                                                  style: TextStyle(
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.bold,
                                                    color: AppColors.textPrimary,
                                                  ),
                                                  overflow: TextOverflow.ellipsis,
                                                ),
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 4),
                                          const Text(
                                            'التكرار الأول في السابق، والثاني في التالي كاملاً دون قطش',
                                            style: TextStyle(fontSize: 9.5, color: AppColors.textMuted),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: InkWell(
                                    onTap: isAligning ? null : () => _service.setRepetitionAttach('prev'),
                                    borderRadius: BorderRadius.circular(8),
                                    child: AnimatedContainer(
                                      duration: const Duration(milliseconds: 150),
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                                      decoration: BoxDecoration(
                                        color: _service.repetitionAttach == 'prev'
                                            ? AppColors.repetitionPurple.withValues(alpha: 0.18)
                                            : Colors.white.withValues(alpha: 0.04),
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(
                                          color: _service.repetitionAttach == 'prev'
                                              ? AppColors.repetitionPurple
                                              : Colors.transparent,
                                          width: 1.5,
                                        ),
                                      ),
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              Icon(
                                                _service.repetitionAttach == 'prev'
                                                    ? Icons.radio_button_checked_rounded
                                                    : Icons.radio_button_unchecked_rounded,
                                                size: 14,
                                                color: _service.repetitionAttach == 'prev'
                                                    ? AppColors.repetitionPurple
                                                    : AppColors.textMuted,
                                              ),
                                              const SizedBox(width: 6),
                                              const Flexible(
                                                child: Text(
                                                  'ضم الإعادة للسابق',
                                                  style: TextStyle(
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.bold,
                                                    color: AppColors.textPrimary,
                                                  ),
                                                  overflow: TextOverflow.ellipsis,
                                                ),
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 4),
                                          const Text(
                                            'المقطع السابق يمتد للإعادة، والتالي يبدأ بعدها في وادي الطاقة',
                                            style: TextStyle(fontSize: 9.5, color: AppColors.textMuted),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 14),

              // Progress Bar Display
              if (isAligning) ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.primaryEmerald.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppColors.primaryEmerald.withValues(alpha: 0.3)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              _service.progressMessage,
                              style: const TextStyle(fontSize: 12, color: AppColors.primaryEmerald, fontWeight: FontWeight.w600),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '${_formatElapsed(_service.elapsed)}  •  ${_service.progress}%',
                            style: const TextStyle(fontSize: 12, fontFamily: 'monospace', fontWeight: FontWeight.bold, color: AppColors.primaryEmerald),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: LinearProgressIndicator(
                          value: _service.progress / 100.0,
                          backgroundColor: Colors.white.withValues(alpha: 0.1),
                          valueColor: const AlwaysStoppedAnimation<Color>(AppColors.primaryEmerald),
                          minHeight: 8,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
              ],

              // Completed Banner (persists when modal reopened after completion)
              if (_service.isCompleted && !isAligning) ...[
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: AppColors.scoreHigh.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppColors.scoreHigh.withValues(alpha: 0.4)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.check_circle_rounded, color: AppColors.scoreHigh, size: 18),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'اكتمل تزمين سورة ${getSurahById(_service.selectedSurahId).nameArabic} في ${_formatElapsed(_service.elapsed)}',
                          style: const TextStyle(fontSize: 12, color: AppColors.scoreHigh, fontWeight: FontWeight.bold),
                        ),
                      ),
                      ElevatedButton.icon(
                        onPressed: () async {
                          final alignProvider = context.read<AlignmentProvider>();
                          await _service.applyCompletedResult(alignProvider);
                          if (context.mounted) {
                            Navigator.pop(context);
                          }
                        },
                        icon: const Icon(Icons.open_in_new_rounded, size: 14, color: Colors.white),
                        label: const Text('فتح بالمحرر', style: TextStyle(fontSize: 11.5, color: Colors.white)),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.primaryEmerald,
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          minimumSize: Size.zero,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
              ],

              if (_service.errorMessage != null) ...[
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.dangerRed.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: AppColors.dangerRed.withValues(alpha: 0.3)),
                  ),
                  child: Text(
                    _service.errorMessage!,
                    style: const TextStyle(fontSize: 12, color: AppColors.dangerRed),
                  ),
                ),
                const SizedBox(height: 12),
              ],

              // Action Row
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: isAligning ? null : _startAlignment,
                      icon: isAligning
                          ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                          : const Icon(Icons.play_arrow_rounded, color: Colors.white),
                      label: Text(
                        isAligning ? 'جاري المعالجة العصبية (${_service.progress}%)...' : AppLocale.get(context, 'startAlignment', localeCode: widget.localeCode),
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primaryEmerald,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                  ),
                  if (isAligning) ...[
                    const SizedBox(width: 10),
                    OutlinedButton.icon(
                      onPressed: () => _service.cancelPolling(),
                      icon: const Icon(Icons.stop_circle_outlined, size: 16, color: AppColors.dangerRed),
                      label: const Text('إيقاف المتابعة', style: TextStyle(color: AppColors.dangerRed, fontSize: 12)),
                      style: OutlinedButton.styleFrom(
                        side: BorderSide(color: AppColors.dangerRed.withValues(alpha: 0.5)),
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEngineOption({
    required String id,
    required String title,
    required String subtitle,
    required IconData icon,
    String? badgeText,
    Color? badgeColor,
  }) {
    final isSelected = _service.selectedMethod == id;
    final effectiveBadgeColor = badgeColor ?? AppColors.primaryEmerald;

    return InkWell(
      onTap: _service.isAligning ? null : () => _service.setMethod(id),
      borderRadius: BorderRadius.circular(10),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: isSelected ? AppColors.primaryEmerald.withValues(alpha: 0.12) : AppColors.surfaceDark,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: isSelected ? AppColors.primaryEmerald : AppColors.glassBorder,
            width: isSelected ? 1.5 : 1.0,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: isSelected ? AppColors.primaryEmerald.withValues(alpha: 0.2) : Colors.white.withValues(alpha: 0.05),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(
                icon,
                color: isSelected ? AppColors.primaryEmerald : AppColors.textMuted,
                size: 19,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: isSelected ? Colors.white : AppColors.textPrimary,
                        ),
                      ),
                      if (badgeText != null) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                          decoration: BoxDecoration(
                            color: effectiveBadgeColor.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(color: effectiveBadgeColor.withValues(alpha: 0.4), width: 0.8),
                          ),
                          child: Text(
                            badgeText,
                            style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w600,
                              color: effectiveBadgeColor,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 10,
                      color: isSelected ? AppColors.textSecondary : AppColors.textMuted,
                      height: 1.25,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Icon(
              isSelected ? Icons.radio_button_checked_rounded : Icons.radio_button_unchecked_rounded,
              size: 18,
              color: isSelected ? AppColors.primaryEmerald : AppColors.textMuted.withValues(alpha: 0.4),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPresetChip(String label, double val) {
    final isSelected = (_service.chunkDuration - val).abs() < 0.05;
    return InkWell(
      onTap: _service.isAligning ? null : () => _service.setChunkDuration(val),
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: isSelected ? AppColors.primaryEmerald.withValues(alpha: 0.2) : Colors.white.withValues(alpha: 0.04),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: isSelected ? AppColors.primaryEmerald : AppColors.glassBorder, width: 1),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 10,
            color: isSelected ? AppColors.primaryEmerald : AppColors.textMuted,
            fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
          ),
        ),
      ),
    );
  }

  Widget _buildSilenceChip(String label, int val) {
    final isSelected = _service.minSilenceMs == val;
    return InkWell(
      onTap: _service.isAligning ? null : () => _service.setMinSilenceMs(val),
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
        decoration: BoxDecoration(
          color: isSelected ? AppColors.primaryEmerald.withValues(alpha: 0.2) : Colors.white.withValues(alpha: 0.04),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: isSelected ? AppColors.primaryEmerald : AppColors.glassBorder, width: 1),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 10,
            color: isSelected ? AppColors.primaryEmerald : AppColors.textMuted,
            fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
          ),
        ),
      ),
    );
  }

  Widget _buildSpeechChip(String label, int val) {
    final isSelected = _service.minSpeechMs == val;
    return InkWell(
      onTap: _service.isAligning ? null : () => _service.setMinSpeechMs(val),
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
        decoration: BoxDecoration(
          color: isSelected ? AppColors.primaryTeal.withValues(alpha: 0.2) : Colors.white.withValues(alpha: 0.04),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: isSelected ? AppColors.primaryTeal : AppColors.glassBorder, width: 1),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 10,
            color: isSelected ? AppColors.primaryTeal : AppColors.textMuted,
            fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
          ),
        ),
      ),
    );
  }
}
