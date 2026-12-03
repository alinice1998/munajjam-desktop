import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import '../core/server_manager.dart';
import '../models/alignment_models.dart';
import '../models/batch_alignment_item.dart';
import '../providers/alignment_provider.dart';
import 'aligner_api_service.dart';
import 'audio_file_inspector.dart';
import 'audio_service.dart';
import 'windows_power_service.dart';

/// خدمة مستمرة لإدارة تزمين السورة الواحدة بحيث لا يضيع التقدم أو الحالة عند إغلاق أو تصغير النافذة
class SingleAlignmentService extends ChangeNotifier {
  static final SingleAlignmentService _instance = SingleAlignmentService._internal();
  factory SingleAlignmentService() => _instance;
  SingleAlignmentService._internal();

  File? _selectedAudioFile;
  File? _selectedJsonFile;
  int _selectedSurahId = 1;
  String? _autoDetectedSurahName;
  RaqimMetadata? _raqimMetadata;
  Mp3HeaderInspection? _mp3Inspection;
  String _selectedRiwaya = 'hafsh';
  String _selectedMethod = 'hybrid';
  double _chunkDuration = 2.0;
  int _minSilenceMs = 200;
  int _minSpeechMs = 750;
  String _repetitionAttach = 'next';

  bool _isAligning = false;
  bool _isCompleted = false;
  bool _resultApplied = false;
  int _progress = 0;
  String _progressMessage = '';
  String? _errorMessage;
  String? _activeJobId;
  DateTime? _startedAt;
  Duration _elapsed = Duration.zero;

  List<AyahSegment>? _completedAyahs;
  List<BreathGroup>? _completedBreaths;
  int? _completedSurahId;
  String? _completedAudioPath;

  Timer? _pollTimer;
  Timer? _elapsedTimer;
  bool _initializedFromProvider = false;

  // Getters
  File? get selectedAudioFile => _selectedAudioFile;
  File? get selectedJsonFile => _selectedJsonFile;
  int get selectedSurahId => _selectedSurahId;
  String? get autoDetectedSurahName => _autoDetectedSurahName;
  RaqimMetadata? get raqimMetadata => _raqimMetadata;
  Mp3HeaderInspection? get mp3Inspection => _mp3Inspection;
  String get selectedRiwaya => _selectedRiwaya;
  String get selectedMethod => _selectedMethod;
  double get chunkDuration => _chunkDuration;
  int get minSilenceMs => _minSilenceMs;
  int get minSpeechMs => _minSpeechMs;
  String get repetitionAttach => _repetitionAttach;

  bool get isAligning => _isAligning;
  bool get isCompleted => _isCompleted;
  bool get resultApplied => _resultApplied;
  bool get hasActiveOrFinishedJob => _isAligning || _isCompleted || _errorMessage != null;
  int get progress => _progress;
  String get progressMessage => _progressMessage;
  String? get errorMessage => _errorMessage;
  String? get activeJobId => _activeJobId;
  Duration get elapsed => _elapsed;

  /// تهيئة أولية مرة واحدة فقط إن لم تكن هناك جلسة أو ملف مختار بالفعل
  void syncInitialFromProvider(AlignmentProvider provider) {
    if (_initializedFromProvider || _isAligning || _selectedAudioFile != null) return;
    _initializedFromProvider = true;
    _selectedSurahId = provider.selectedSurahId;
    _selectedRiwaya = provider.riwaya;
    if (provider.localAudioPath != null && File(provider.localAudioPath!).existsSync()) {
      _selectedAudioFile = File(provider.localAudioPath!);
      final (detectedId, detectedName) = SurahFileNameDetector.detectSurah(provider.localAudioPath!);
      _selectedSurahId = detectedId;
      _autoDetectedSurahName = detectedName;
    }
  }

  void setAudioFile(File file) {
    if (_isAligning) return;
    final raqim = AudioFileInspector.parseRaqimFileName(file.path);
    final (detectedId, detectedName) = raqim?.surahNumber != null
        ? (raqim!.surahNumber!, SurahFileNameDetector.detectSurah(file.path).$2)
        : SurahFileNameDetector.detectSurah(file.path);
    _selectedAudioFile = file;
    _selectedSurahId = detectedId;
    _autoDetectedSurahName = detectedName;
    _raqimMetadata = raqim;
    _mp3Inspection = null;
    if (raqim?.supportedLegacyRiwaya != null) {
      _selectedRiwaya = raqim!.supportedLegacyRiwaya!;
    }
    _errorMessage = null;
    _isCompleted = false;
    _resultApplied = false;
    notifyListeners();
    unawaited(_inspectSelectedAudio(file.path));
  }

  Future<void> _inspectSelectedAudio(String path) async {
    final res = await AudioFileInspector.inspectMp3Header(path);
    if (_selectedAudioFile?.path != path) return;
    _mp3Inspection = res;
    notifyListeners();
  }

  void setJsonFile(File file) {
    if (_isAligning) return;
    final (detectedId, detectedName) = SurahFileNameDetector.detectSurah(file.path);
    _selectedJsonFile = file;
    _selectedSurahId = detectedId;
    _autoDetectedSurahName = detectedName;
    _errorMessage = null;
    notifyListeners();
  }

  void setSurahId(int id) {
    if (_isAligning) return;
    _selectedSurahId = id;
    _autoDetectedSurahName = null;
    notifyListeners();
  }

  void setRiwaya(String val) {
    if (_isAligning) return;
    _selectedRiwaya = val;
    notifyListeners();
  }

  void setMethod(String val) {
    if (_isAligning) return;
    _selectedMethod = val;
    _errorMessage = null;
    notifyListeners();
  }

  void setChunkDuration(double val) {
    if (_isAligning) return;
    _chunkDuration = val;
    notifyListeners();
  }

  void setMinSilenceMs(int val) {
    if (_isAligning) return;
    _minSilenceMs = val;
    notifyListeners();
  }

  void setMinSpeechMs(int val) {
    if (_isAligning) return;
    _minSpeechMs = val;
    notifyListeners();
  }

  void resetSilenceAndSpeechDefaults() {
    if (_isAligning) return;
    _minSilenceMs = 200;
    _minSpeechMs = 750;
    notifyListeners();
  }

  void setRepetitionAttach(String val) {
    if (_isAligning) return;
    _repetitionAttach = val;
    notifyListeners();
  }

  void setError(String? msg) {
    _errorMessage = msg;
    notifyListeners();
  }

  /// إعادة ضبط الحالة لبدء تزمين جديد عمداً
  void resetForNewJob() {
    if (_isAligning) return;
    _isCompleted = false;
    _resultApplied = false;
    _progress = 0;
    _progressMessage = '';
    _errorMessage = null;
    _activeJobId = null;
    _elapsed = Duration.zero;
    _completedAyahs = null;
    _completedBreaths = null;
    _completedSurahId = null;
    _completedAudioPath = null;
    notifyListeners();
  }

  void cancelPolling() {
    _pollTimer?.cancel();
    _elapsedTimer?.cancel();
    _pollTimer = null;
    _elapsedTimer = null;
    _isAligning = false;
    _progressMessage = 'تم إيقاف متابعة المهمة';
    WindowsPowerService.allowSleep();
    notifyListeners();
  }

  /// بدء مهمة التزمين العصبي ومتابعتها في الخلفية باستمرار
  Future<void> startAlignment({
    required AlignmentProvider alignProvider,
    void Function()? onAutoCompleted,
  }) async {
    if (_isAligning) return;

    if (_selectedAudioFile == null) {
      _errorMessage = 'يرجى اختيار ملف صوتي للتلاوة أولاً';
      notifyListeners();
      return;
    }

    if (!ServerManager().isOnline) {
      _errorMessage = 'الخادم غير متصل. يرجى الانتظار حتى يتم تشغيل الخادم المحلي.';
      notifyListeners();
      return;
    }

    _isAligning = true;
    _isCompleted = false;
    _resultApplied = false;
    _progress = 5;
    _progressMessage = 'جاري رفع الملف وبدء المعالجة العصبية...';
    _errorMessage = null;
    _startedAt = DateTime.now();
    _elapsed = Duration.zero;
    _completedAyahs = null;
    _completedBreaths = null;
    notifyListeners();

    WindowsPowerService.preventSleep();

    _elapsedTimer?.cancel();
    _elapsedTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_startedAt != null && _isAligning) {
        _elapsed = DateTime.now().difference(_startedAt!);
        notifyListeners();
      }
    });

    final surahIdForJob = _selectedSurahId;
    final audioPathForJob = _selectedAudioFile!.path;
    final riwayaForJob = _selectedRiwaya;

    try {
      final apiService = AlignerApiService();
      final jobId = await apiService.startAlignmentJob(
        surahId: surahIdForJob,
        audioFile: _selectedAudioFile!,
        method: _selectedMethod,
        riwaya: riwayaForJob,
        chunkDuration: _chunkDuration,
        minSilenceMs: _minSilenceMs,
        minSpeechMs: _minSpeechMs,
        repetitionAttach: _repetitionAttach,
      );
      _activeJobId = jobId;
      notifyListeners();

      _pollTimer?.cancel();
      _pollTimer = Timer.periodic(const Duration(milliseconds: 700), (timer) async {
        if (!_isAligning) {
          timer.cancel();
          return;
        }
        try {
          final status = await apiService.checkJobStatus(jobId);
          _progress = status.progress;
          _progressMessage = status.message;
          notifyListeners();

          if (status.isSuccess) {
            timer.cancel();
            _elapsedTimer?.cancel();
            _isAligning = false;
            _isCompleted = true;
            _progress = 100;
            _progressMessage = 'اكتمل التزمين بنجاح!';
            _completedAyahs = status.data ?? [];
            _completedBreaths = status.breathGroups ?? [];
            _completedSurahId = surahIdForJob;
            _completedAudioPath = audioPathForJob;
            WindowsPowerService.allowSleep();

            // تطبيق النتيجة تلقائياً إذا لم تكن هناك تعديلات غير محفوظة في المحرر
            if (!alignProvider.hasUnsavedChanges) {
              await applyCompletedResult(alignProvider);
              onAutoCompleted?.call();
            } else {
              notifyListeners();
            }
          } else if (status.isError) {
            timer.cancel();
            _elapsedTimer?.cancel();
            _isAligning = false;
            _errorMessage = status.message.isNotEmpty ? status.message : 'حدث خطأ أثناء المعالجة العصبية';
            WindowsPowerService.allowSleep();
            notifyListeners();
          }
        } catch (e) {
          timer.cancel();
          _elapsedTimer?.cancel();
          _isAligning = false;
          _errorMessage = 'خطأ في الاتصال بالخادم: $e';
          WindowsPowerService.allowSleep();
          notifyListeners();
        }
      });
    } catch (e) {
      _elapsedTimer?.cancel();
      _isAligning = false;
      _errorMessage = 'فشل بدء التزمين: $e';
      WindowsPowerService.allowSleep();
      notifyListeners();
    }
  }

  /// فتح النتيجة المكتملة في المحرر الرئيسي
  Future<bool> applyCompletedResult(AlignmentProvider alignProvider) async {
    if (_completedAyahs == null || _completedSurahId == null || _completedAudioPath == null) {
      return false;
    }
    alignProvider.setRiwaya(_selectedRiwaya);
    await alignProvider.applyAlignmentResult(
      ayahs: _completedAyahs!,
      breaths: _completedBreaths ?? [],
      surahId: _completedSurahId!,
      audioPath: _completedAudioPath!,
      jsonPath: null,
    );
    if (File(_completedAudioPath!).existsSync()) {
      // تشغيل تحميل الصوت بدون حجب إغلاق النافذة
      unawaited(AudioService().loadAudioSource(_completedAudioPath!, isLocal: true));
    }
    _resultApplied = true;
    notifyListeners();
    return true;
  }
}
