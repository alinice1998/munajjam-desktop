import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import '../models/alignment_models.dart';
import '../models/surah_model.dart';
import '../services/audio_file_inspector.dart';
import '../services/audio_service.dart';
import '../services/batch_alignment_service.dart';
import '../services/quran_data_service.dart';
import '../services/quran_metadata.dart';

class AlignmentProvider extends ChangeNotifier {
  int _selectedSurahId = 1;
  String _reciterName = '';
  String _riwaya = 'hafsh';
  String? _alignmentRiwaya;
  AlignmentGranularity _activeGranularity = AlignmentGranularity.ayah;

  double _ayahReviewThreshold = 0.95;
  double _breathReviewThreshold = 0.95;
  double _wordReviewThreshold = 0.90;

  AlignmentProvider() {
    _loadReviewThresholds();
  }

  Future<void> _loadReviewThresholds() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _ayahReviewThreshold = prefs.getDouble('ayah_review_threshold') ?? 0.95;
      _breathReviewThreshold = prefs.getDouble('breath_review_threshold') ?? 0.95;
      _wordReviewThreshold = prefs.getDouble('word_review_threshold') ?? 0.90;
      notifyListeners();
    } catch (_) {}
  }

  Future<void> _saveReviewThresholds() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble('ayah_review_threshold', _ayahReviewThreshold);
      await prefs.setDouble('breath_review_threshold', _breathReviewThreshold);
      await prefs.setDouble('word_review_threshold', _wordReviewThreshold);
    } catch (_) {}
  }

  double get ayahReviewThreshold => _ayahReviewThreshold;
  double get breathReviewThreshold => _breathReviewThreshold;
  double get wordReviewThreshold => _wordReviewThreshold;

  double getThresholdForGranularity(AlignmentGranularity granularity) {
    switch (granularity) {
      case AlignmentGranularity.ayah:
        return _ayahReviewThreshold;
      case AlignmentGranularity.breath:
        return _breathReviewThreshold;
      case AlignmentGranularity.word:
        return _wordReviewThreshold;
    }
  }

  void setAyahReviewThreshold(double val) {
    _ayahReviewThreshold = val.clamp(0.50, 1.0);
    _saveReviewThresholds();
    notifyListeners();
  }

  void setBreathReviewThreshold(double val) {
    _breathReviewThreshold = val.clamp(0.50, 1.0);
    _saveReviewThresholds();
    notifyListeners();
  }

  void setWordReviewThreshold(double val) {
    _wordReviewThreshold = val.clamp(0.50, 1.0);
    _saveReviewThresholds();
    notifyListeners();
  }

  void setThresholdForGranularity(AlignmentGranularity granularity, double val) {
    switch (granularity) {
      case AlignmentGranularity.ayah:
        setAyahReviewThreshold(val);
        break;
      case AlignmentGranularity.breath:
        setBreathReviewThreshold(val);
        break;
      case AlignmentGranularity.word:
        setWordReviewThreshold(val);
        break;
    }
  }

  List<AyahSegment> _segments = [];
  List<BreathGroup> _breathGroups = [];
  List<AyahSegment> _originalSegments = [];
  List<BreathGroup> _originalBreathGroups = [];

  int? _currentSegmentIndex;
  int? _currentBreathIndex;
  String _saveStatus = 'idle'; // idle, unsaved, saving, saved, error
  bool _isLocalSession = false;
  String? _localAudioPath;
  String? _currentJsonPath;
  bool _hasUnsavedChanges = false;
  int _sessionRevision = 0;
  String? _khatmaName;
  String? _lastImportError;
  String? _lastIntegrityNote;
  String? _audioSha256;
  String? _reciterCode;
  String _madeBy = 'munajjam';
  String _timingMethod = 'tool';
  RaqimMetadata? _raqimMetadata;
  Mp3HeaderInspection? _mp3HeaderInspection;

  String _repetitionMode = 'visual'; // visual (show badges), final_take (skip repeated takes)

  // Getters
  int get selectedSurahId => _selectedSurahId;
  String get reciterName => _reciterName;
  String? get reciterCode => _reciterCode;
  String? get audioSha256 => _audioSha256;
  String get madeBy => _madeBy;
  String get timingMethod => _timingMethod;
  RaqimMetadata? get raqimMetadata => _raqimMetadata;
  Mp3HeaderInspection? get mp3HeaderInspection => _mp3HeaderInspection;
  String get riwaya => _riwaya;
  String get repetitionMode => _repetitionMode;
  AlignmentGranularity get activeGranularity => _activeGranularity;
  List<AyahSegment> get segments => _segments;
  List<BreathGroup> get breathGroups => _breathGroups;
  int? get currentSegmentIndex => _currentSegmentIndex;
  int? get currentBreathIndex => _currentBreathIndex;
  String get saveStatus => _saveStatus;
  bool get isLocalSession => _isLocalSession;
  String? get localAudioPath => _localAudioPath;
  String? get currentJsonPath => _currentJsonPath;
  bool get hasUnsavedChanges => _hasUnsavedChanges;
  int get sessionRevision => _sessionRevision;
  String? get khatmaName => _khatmaName;
  String? get lastImportError => _lastImportError;
  String? get lastIntegrityNote => _lastIntegrityNote;
  SurahInfo get currentSurah => getSurahById(_selectedSurahId);

  double get averageSimilarity {
    if (_segments.isEmpty) return 1.0;
    final total = _segments.fold<double>(0.0, (sum, item) => sum + item.similarity);
    return total / _segments.length;
  }

  /// جميع مواضع التكرار في السورة (كلمات أو أنفاس مكررة)
  List<double> get repetitionTimestamps {
    final list = <double>[];
    for (final seg in _segments) {
      for (final w in seg.words) {
        if (w.isRepetition) list.add(w.start);
      }
    }
    for (final bg in _breathGroups) {
      if (bg.isRepetition) list.add(bg.startTime);
    }
    final sorted = list.toSet().toList()..sort();
    return sorted;
  }

  /// تفاصيل جميع مواضع التكرار في السورة للعرض في النافذة التفاعلية
  List<RepetitionDetail> get detailedRepetitions {
    final list = <RepetitionDetail>[];
    int idx = 1;
    for (final seg in _segments) {
      for (final w in seg.words) {
        if (w.isRepetition) {
          list.add(RepetitionDetail(
            index: idx++,
            timestamp: w.start,
            endTime: w.end,
            text: w.word,
            ayahText: seg.text,
            ayahNumber: seg.ayahNumber,
            isWord: true,
            repetitionType: w.repetitionType,
          ));
        }
      }
    }
    for (final bg in _breathGroups) {
      if (bg.isRepetition) {
        int? ayahNum;
        String aText = bg.text;
        for (final seg in _segments) {
          if (bg.startTime >= seg.start - 0.1 && bg.startTime <= seg.end + 0.1) {
            ayahNum = seg.ayahNumber;
            aText = seg.text;
            break;
          }
        }
        list.add(RepetitionDetail(
          index: idx++,
          timestamp: bg.startTime,
          endTime: bg.endTime,
          text: bg.text.isNotEmpty ? bg.text : 'سكتة #${bg.groupIndex}',
          ayahText: aText,
          ayahNumber: ayahNum,
          isWord: false,
          repetitionType: bg.repetitionType,
        ));
      }
    }
    list.sort((a, b) => a.timestamp.compareTo(b.timestamp));
    return list;
  }

  /// جميع مواضع المراجعة/الخطأ المحتملة (دقة منخفضة) بحسب المستوى النشط (آيات أو أنفاس أو كلمات)
  List<double> get errorTimestamps {
    switch (_activeGranularity) {
      case AlignmentGranularity.ayah:
        return _segments
            .where((seg) => seg.similarity < _ayahReviewThreshold)
            .map((seg) => seg.start)
            .toList()..sort();
      case AlignmentGranularity.breath:
        return _breathGroups
            .where((bg) => bg.similarity < _breathReviewThreshold)
            .map((bg) => bg.startTime)
            .toList()..sort();
      case AlignmentGranularity.word:
        final list = <double>[];
        for (final seg in _segments) {
          for (final w in seg.words) {
            if (w.confidence < _wordReviewThreshold) {
              list.add(w.start);
            }
          }
        }
        return list.toSet().toList()..sort();
    }
  }

  /// مراجعة الآيات ذات الدقة الأقل من العتبة المحددة
  List<ReviewItemDetail> get ayahReviewItems {
    final list = <ReviewItemDetail>[];
    int idx = 1;
    for (final seg in _segments) {
      if (seg.similarity < _ayahReviewThreshold) {
        list.add(ReviewItemDetail(
          index: idx++,
          timestamp: seg.start,
          endTime: seg.end,
          text: seg.text,
          ayahText: seg.text,
          ayahNumber: seg.ayahNumber,
          score: seg.similarity,
          granularity: AlignmentGranularity.ayah,
        ));
      }
    }
    list.sort((a, b) => a.timestamp.compareTo(b.timestamp));
    return list;
  }

  /// مراجعة الأنفاس/السكتات ذات الدقة الأقل من العتبة المحددة
  List<ReviewItemDetail> get breathReviewItems {
    final list = <ReviewItemDetail>[];
    int idx = 1;
    for (int i = 0; i < _breathGroups.length; i++) {
      final bg = _breathGroups[i];
      if (bg.similarity < _breathReviewThreshold) {
        list.add(ReviewItemDetail(
          index: idx++,
          timestamp: bg.startTime,
          endTime: bg.endTime,
          text: bg.text.isNotEmpty ? bg.text : 'سكتة #${bg.groupIndex}',
          ayahText: bg.text,
          breathIndex: bg.groupIndex,
          score: bg.similarity,
          granularity: AlignmentGranularity.breath,
        ));
      }
    }
    list.sort((a, b) => a.timestamp.compareTo(b.timestamp));
    return list;
  }

  /// مراجعة الكلمات ذات الدقة الأقل من العتبة المحددة
  List<ReviewItemDetail> get wordReviewItems {
    final list = <ReviewItemDetail>[];
    int idx = 1;
    for (final seg in _segments) {
      for (final w in seg.words) {
        if (w.confidence < _wordReviewThreshold) {
          list.add(ReviewItemDetail(
            index: idx++,
            timestamp: w.start,
            endTime: w.end,
            text: w.word,
            ayahText: seg.text,
            ayahNumber: seg.ayahNumber,
            score: w.confidence,
            granularity: AlignmentGranularity.word,
          ));
        }
      }
    }
    list.sort((a, b) => a.timestamp.compareTo(b.timestamp));
    return list;
  }

  /// عناصر المراجعة النشطة بحسب المستوى النشط
  List<ReviewItemDetail> get activeReviewItems {
    switch (_activeGranularity) {
      case AlignmentGranularity.ayah:
        return ayahReviewItems;
      case AlignmentGranularity.breath:
        return breathReviewItems;
      case AlignmentGranularity.word:
        return wordReviewItems;
    }
  }

  /// تفاصيل جميع مواضع المراجعة وتدقيق الدقة
  List<ReviewItemDetail> get detailedReviewItems => activeReviewItems;

  double? getNextRepetition(double currentSec) {
    final reps = repetitionTimestamps;
    if (reps.isEmpty) return null;
    return reps.firstWhere((t) => t > currentSec + 0.1, orElse: () => reps.first);
  }

  double? getPrevRepetition(double currentSec) {
    final reps = repetitionTimestamps;
    if (reps.isEmpty) return null;
    return reps.lastWhere((t) => t < currentSec - 0.1, orElse: () => reps.last);
  }

  double? getNextError(double currentSec) {
    final errors = errorTimestamps;
    if (errors.isEmpty) return null;
    return errors.firstWhere((t) => t > currentSec + 0.1, orElse: () => errors.first);
  }

  double? getPrevError(double currentSec) {
    final errors = errorTimestamps;
    if (errors.isEmpty) return null;
    return errors.lastWhere((t) => t < currentSec - 0.1, orElse: () => errors.last);
  }

  void setSurahId(int id) {
    _selectedSurahId = id;
    notifyListeners();
  }

  void setReciterName(String name) {
    _reciterName = name;
    notifyListeners();
  }

  void setRiwaya(String riwaya) {
    _riwaya = riwaya;
    notifyListeners();
  }

  void setGranularity(AlignmentGranularity granularity) {
    _activeGranularity = granularity;
    notifyListeners();
  }

  void setRepetitionMode(String mode) {
    _repetitionMode = mode;
    notifyListeners();
  }

  void selectAyah(int index) {
    if (index >= 0 && index < _segments.length) {
      _currentSegmentIndex = index;
      final ayah = _segments[index];
      // Find corresponding breath group if any
      int? foundBreathIdx;
      for (int i = 0; i < _breathGroups.length; i++) {
        if (_breathGroups[i].startTime >= ayah.start - 0.05 && _breathGroups[i].startTime <= ayah.end + 0.05) {
          foundBreathIdx = i;
          break;
        }
      }
      _currentBreathIndex = foundBreathIdx;
      notifyListeners();
    }
  }

  void selectBreath(int index) {
    if (index >= 0 && index < _breathGroups.length) {
      _currentBreathIndex = index;
      final breath = _breathGroups[index];
      // Find corresponding ayah that covers this breath's start time
      int? foundAyahIdx;
      for (int i = 0; i < _segments.length; i++) {
        final seg = _segments[i];
        if (breath.startTime >= seg.start - 0.1 && breath.startTime <= seg.end + 0.1) {
          foundAyahIdx = i;
          break;
        }
      }

      // If not directly found inside an interval, find the closest ayah
      if (foundAyahIdx == null && _segments.isNotEmpty) {
        int bestIdx = 0;
        double minDiff = double.infinity;
        for (int i = 0; i < _segments.length; i++) {
          final diff = (breath.startTime - _segments[i].start).abs();
          if (diff < minDiff) {
            minDiff = diff;
            bestIdx = i;
          }
        }
        foundAyahIdx = bestIdx;
      }

      _currentSegmentIndex = foundAyahIdx;
      notifyListeners();
    }
  }

  void updateCurrentTime(double seconds) {
    int? newAyahIdx;
    for (int i = 0; i < _segments.length; i++) {
      final seg = _segments[i];
      final nextStart = (i < _segments.length - 1) ? _segments[i + 1].start : double.infinity;
      // An ayah is active if seconds is at/after its start, AND before the next ayah starts
      if (seconds >= seg.start - 0.01 && seconds < nextStart) {
        newAyahIdx = i;
        break;
      }
    }

    if (newAyahIdx == null && _segments.isNotEmpty) {
      if (seconds >= _segments.last.start - 0.01) {
        newAyahIdx = _segments.length - 1;
      }
    }

    int? newBreathIdx;
    for (int i = 0; i < _breathGroups.length; i++) {
      final bg = _breathGroups[i];
      final nextStart = (i < _breathGroups.length - 1) ? _breathGroups[i + 1].startTime : double.infinity;
      if (seconds >= bg.startTime - 0.01 && seconds < nextStart) {
        newBreathIdx = i;
        break;
      }
    }

    if (newBreathIdx == null && _breathGroups.isNotEmpty) {
      if (seconds >= _breathGroups.last.startTime - 0.01) {
        newBreathIdx = _breathGroups.length - 1;
      }
    }

    if (newAyahIdx != _currentSegmentIndex || newBreathIdx != _currentBreathIndex) {
      _currentSegmentIndex = newAyahIdx;
      _currentBreathIndex = newBreathIdx;
      notifyListeners();
    }
  }

  void navigatePrevious() {
    if (_activeGranularity == AlignmentGranularity.ayah) {
      if (_segments.isEmpty) return;
      final current = _currentSegmentIndex ?? 0;
      if (current > 0) {
        final target = current - 1;
        selectAyah(target);
        AudioService().seek(_segments[target].start);
      }
    } else if (_activeGranularity == AlignmentGranularity.breath) {
      if (_breathGroups.isEmpty) return;
      final current = _currentBreathIndex ?? 0;
      if (current > 0) {
        final target = current - 1;
        selectBreath(target);
        AudioService().seek(_breathGroups[target].startTime);
      }
    } else {
      _stepWordNavigation(forward: false);
    }
  }

  void navigateNext() {
    if (_activeGranularity == AlignmentGranularity.ayah) {
      if (_segments.isEmpty) return;
      final current = _currentSegmentIndex ?? -1;
      if (current < _segments.length - 1) {
        final target = current + 1;
        selectAyah(target);
        AudioService().seek(_segments[target].start);
      }
    } else if (_activeGranularity == AlignmentGranularity.breath) {
      if (_breathGroups.isEmpty) return;
      final current = _currentBreathIndex ?? -1;
      if (current < _breathGroups.length - 1) {
        final target = current + 1;
        selectBreath(target);
        AudioService().seek(_breathGroups[target].startTime);
      }
    } else {
      _stepWordNavigation(forward: true);
    }
  }

  void _stepWordNavigation({required bool forward}) {
    final curSec = AudioService().currentSeconds;
    final allWords = <({int ayahIdx, WordSegment word})>[];
    for (int a = 0; a < _segments.length; a++) {
      for (final w in _segments[a].words) {
        allWords.add((ayahIdx: a, word: w));
      }
    }
    if (allWords.isEmpty) return;

    if (forward) {
      for (final item in allWords) {
        if (item.word.start > curSec + 0.05) {
          selectAyah(item.ayahIdx);
          AudioService().seek(item.word.start);
          return;
        }
      }
    } else {
      for (int i = allWords.length - 1; i >= 0; i--) {
        final item = allWords[i];
        if (item.word.start < curSec - 0.1) {
          selectAyah(item.ayahIdx);
          AudioService().seek(item.word.start);
          return;
        }
      }
    }
  }

  void stepBackward() {
    final curSec = AudioService().currentSeconds;
    if (_activeGranularity == AlignmentGranularity.ayah) {
      if (_segments.isEmpty) return;
      int targetIdx = 0;
      for (int i = _segments.length - 1; i >= 0; i--) {
        if (_segments[i].start < curSec - 0.2) {
          targetIdx = i;
          break;
        }
      }
      selectAyah(targetIdx);
      AudioService().seek(_segments[targetIdx].start);
    } else if (_activeGranularity == AlignmentGranularity.breath) {
      if (_breathGroups.isEmpty) return;
      int targetIdx = 0;
      for (int i = _breathGroups.length - 1; i >= 0; i--) {
        if (_breathGroups[i].startTime < curSec - 0.2) {
          targetIdx = i;
          break;
        }
      }
      selectBreath(targetIdx);
      AudioService().seek(_breathGroups[targetIdx].startTime);
    } else {
      double? prevWordStart;
      int? foundAyahIdx;
      for (int a = 0; a < _segments.length; a++) {
        for (final w in _segments[a].words) {
          if (w.start < curSec - 0.15) {
            prevWordStart = w.start;
            foundAyahIdx = a;
          }
        }
      }
      if (prevWordStart != null) {
        if (foundAyahIdx != null) selectAyah(foundAyahIdx);
        AudioService().seek(prevWordStart);
      }
    }
  }

  void stepForward() {
    final curSec = AudioService().currentSeconds;
    if (_activeGranularity == AlignmentGranularity.ayah) {
      if (_segments.isEmpty) return;
      int targetIdx = _segments.length - 1;
      for (int i = 0; i < _segments.length; i++) {
        if (_segments[i].start > curSec + 0.1) {
          targetIdx = i;
          break;
        }
      }
      selectAyah(targetIdx);
      AudioService().seek(_segments[targetIdx].start);
    } else if (_activeGranularity == AlignmentGranularity.breath) {
      if (_breathGroups.isEmpty) return;
      int targetIdx = _breathGroups.length - 1;
      for (int i = 0; i < _breathGroups.length; i++) {
        if (_breathGroups[i].startTime > curSec + 0.1) {
          targetIdx = i;
          break;
        }
      }
      selectBreath(targetIdx);
      AudioService().seek(_breathGroups[targetIdx].startTime);
    } else {
      double? nextWordStart;
      int? foundAyahIdx;
      for (int a = 0; a < _segments.length; a++) {
        for (final w in _segments[a].words) {
          if (w.start > curSec + 0.1) {
            nextWordStart = w.start;
            foundAyahIdx = a;
            break;
          }
        }
        if (nextWordStart != null) break;
      }
      if (nextWordStart != null) {
        if (foundAyahIdx != null) selectAyah(foundAyahIdx);
        AudioService().seek(nextWordStart);
      }
    }
  }

  Future<void> clearSession() async {
    await AudioService().clearSession();
    _segments = [];
    _breathGroups = [];
    _originalSegments = [];
    _originalBreathGroups = [];
    _currentSegmentIndex = null;
    _currentBreathIndex = null;
    _localAudioPath = null;
    _currentJsonPath = null;
    _hasUnsavedChanges = false;
    _saveStatus = 'idle';
    _reciterName = '';
    _reciterCode = null;
    _audioSha256 = null;
    _madeBy = 'munajjam';
    _timingMethod = 'tool';
    _raqimMetadata = null;
    _mp3HeaderInspection = null;
    _khatmaName = null;
    _lastIntegrityNote = null;
    _sessionRevision++;
    notifyListeners();
  }

  /// القفز المباشر إلى رقم آية محدد مع مزامنة القنوات الثلاث
  AyahSegment? jumpToAyahNumber(int ayahNumber) {
    final idx = _segments.indexWhere((s) => s.ayahNumber == ayahNumber);
    if (idx == -1) return null;
    selectAyah(idx);
    AudioService().seek(_segments[idx].start);
    return _segments[idx];
  }

  /// القفز المباشر إلى رقم سكتة محدد مع مزامنة القنوات الثلاث
  BreathGroup? jumpToBreathNumber(int groupIndex) {
    final idx = _breathGroups.indexWhere((b) => b.groupIndex == groupIndex);
    if (idx == -1) return null;
    selectBreath(idx);
    AudioService().seek(_breathGroups[idx].startTime);
    return _breathGroups[idx];
  }

  /// إلغاء وسم التكرار الكاذب (Dismiss False Positive) وتحديث حالة الحفظ
  bool dismissRepetition(RepetitionDetail item) {
    bool changed = false;
    if (item.isWord) {
      for (int i = 0; i < _segments.length; i++) {
        final seg = _segments[i];
        if (item.ayahNumber != null && seg.ayahNumber != item.ayahNumber) continue;
        final updatedWords = List<WordSegment>.from(seg.words);
        bool segChanged = false;
        for (int w = 0; w < updatedWords.length; w++) {
          final word = updatedWords[w];
          if (word.isRepetition && (word.start - item.timestamp).abs() < 0.08) {
            updatedWords[w] = word.copyWith(isRepetition: false, repetitionType: null);
            segChanged = true;
            changed = true;
          }
        }
        if (segChanged) {
          _segments[i] = seg.copyWith(words: updatedWords);
        }
      }
      // تحديث الكلمة المطابقة داخل breathGroups كذلك
      for (int i = 0; i < _breathGroups.length; i++) {
        final bg = _breathGroups[i];
        for (int w = 0; w < bg.words.length; w++) {
          final bw = bg.words[w];
          if (bw.isRepetition && (bw.start - item.timestamp).abs() < 0.08) {
            bg.words[w] = bw.copyWith(isRepetition: false, repetitionType: null);
          }
        }
      }
    } else {
      for (int i = 0; i < _breathGroups.length; i++) {
        final bg = _breathGroups[i];
        if (bg.isRepetition && (bg.startTime - item.timestamp).abs() < 0.08) {
          bg.isRepetition = false;
          bg.repetitionType = null;
          changed = true;
        }
      }
    }

    if (changed) {
      _markUnsaved();
      notifyListeners();
    }
    return changed;
  }

  /// إلغاء وسم التكرار عند توقيت محدد (من قائمة النقر بالزر الأيمن على الموجة)
  bool dismissRepetitionAtTime(double clickSec) {
    bool changed = false;
    for (int i = 0; i < _breathGroups.length; i++) {
      final bg = _breathGroups[i];
      if (bg.isRepetition && clickSec >= bg.startTime - 0.05 && clickSec <= bg.endTime + 0.05) {
        bg.isRepetition = false;
        bg.repetitionType = null;
        changed = true;
      }
    }
    for (int i = 0; i < _segments.length; i++) {
      final seg = _segments[i];
      if (clickSec < seg.start - 0.05 || clickSec > seg.end + 0.05) continue;
      final updatedWords = List<WordSegment>.from(seg.words);
      bool segChanged = false;
      for (int w = 0; w < updatedWords.length; w++) {
        final word = updatedWords[w];
        if (word.isRepetition && clickSec >= word.start - 0.05 && clickSec <= word.end + 0.05) {
          updatedWords[w] = word.copyWith(isRepetition: false, repetitionType: null);
          segChanged = true;
          changed = true;
        }
      }
      if (segChanged) {
        _segments[i] = seg.copyWith(words: updatedWords);
      }
    }
    if (changed) {
      _markUnsaved();
      notifyListeners();
    }
    return changed;
  }

  /// فاحص سلامة الحدود الهيكلي التلقائي (Boundary QA Validator)
  List<BoundaryIssue> get boundaryIssues {
    final issues = <BoundaryIssue>[];
    if (_segments.isEmpty) return issues;

    final first = _segments.first;
    if (first.start > 3.0) {
      issues.add(BoundaryIssue(
        ayahNumber: first.ayahNumber,
        timestamp: first.start,
        type: BoundaryIssueType.nonZeroStart,
        titleAr: 'بداية متأخرة للآية الأولى',
        detailsAr: 'تبدأ الآية ${first.ayahNumber} عند ${first.start.toStringAsFixed(2)}s (قد يكون هناك استعاذة أو بسملة أو إزاحة).',
        isError: false,
      ));
    }

    for (int i = 0; i < _segments.length; i++) {
      final seg = _segments[i];
      if (seg.duration < 0.35) {
        issues.add(BoundaryIssue(
          ayahNumber: seg.ayahNumber,
          timestamp: seg.start,
          type: BoundaryIssueType.shortDuration,
          titleAr: 'مدة آية قصيرة بشكل شاذ',
          detailsAr: 'الآية ${seg.ayahNumber} مدتها ${seg.duration.toStringAsFixed(2)}s فقط (${seg.start.toStringAsFixed(2)}s - ${seg.end.toStringAsFixed(2)}s).',
          isError: true,
        ));
      }
      if (i < _segments.length - 1) {
        final next = _segments[i + 1];
        final diff = next.start - seg.end;
        if (diff < -0.02) {
          issues.add(BoundaryIssue(
            ayahNumber: next.ayahNumber,
            timestamp: next.start,
            type: BoundaryIssueType.overlap,
            titleAr: 'تداخل بين آيتين متتاليتين',
            detailsAr: 'تداخل بمقدار ${(-diff).toStringAsFixed(2)}s بين نهاية آية ${seg.ayahNumber} وبداية آية ${next.ayahNumber}.',
            isError: true,
          ));
        } else if (diff > 0.35) {
          issues.add(BoundaryIssue(
            ayahNumber: next.ayahNumber,
            timestamp: seg.end,
            type: BoundaryIssueType.gap,
            titleAr: 'فجوة زمنية بين آيتين',
            detailsAr: 'فجوة بمقدار ${diff.toStringAsFixed(2)}s بين نهاية آية ${seg.ayahNumber} وبداية آية ${next.ayahNumber}.',
            isError: false,
          ));
        }
      }
    }
    return issues;
  }

  /// إصلاح سريع لجميع التداخلات والفجوات بين حدود الآيات مع الحفاظ على تزامن الكلمات والسكتات
  int fixBoundaryOverlapsAndGaps() {
    int fixed = 0;
    for (int i = 0; i < _segments.length - 1; i++) {
      final diff = _segments[i + 1].start - _segments[i].end;
      if (diff < -0.005 || (diff > 0.005 && diff < 1.5)) {
        final mid = double.parse(((_segments[i].end + _segments[i + 1].start) / 2).toStringAsFixed(3));
        if (mid > _segments[i].start + 0.05 && mid < _segments[i + 1].end - 0.05) {
          updateAyahSegment(i, end: mid);
          updateAyahSegment(i + 1, start: mid);
          fixed++;
        }
      }
    }
    return fixed;
  }

  Future<void> applyAlignmentResult({
    required List<AyahSegment> ayahs,
    required List<BreathGroup> breaths,
    required int surahId,
    String? reciterName,
    String? reciterCode,
    String? audioSha256,
    String? madeBy,
    String? method,
    String? audioPath,
    String? jsonPath,
    String? khatmaName,
    bool preserveText = false,
  }) async {
    _alignmentRiwaya = _riwaya;
    _selectedSurahId = surahId;
    final raqim = audioPath != null ? AudioFileInspector.parseRaqimFileName(audioPath) : null;
    _raqimMetadata = raqim;
    _reciterCode = (reciterCode != null && reciterCode.trim().isNotEmpty)
        ? reciterCode.trim()
        : raqim?.reciterCode;
    _audioSha256 = (audioSha256 != null && audioSha256.trim().isNotEmpty)
        ? audioSha256.trim()
        : null;
    _madeBy = (madeBy != null && madeBy.trim().isNotEmpty) ? madeBy.trim() : 'munajjam';
    _timingMethod = (method != null && method.trim().isNotEmpty) ? method.trim() : 'tool';
    _mp3HeaderInspection = null;

    if (reciterName != null && reciterName.trim().isNotEmpty) {
      _reciterName = reciterName.trim();
    } else if (_reciterCode != null && _reciterCode!.isNotEmpty) {
      _reciterName = _reciterCode!;
    } else if (audioPath != null) {
      final name = audioPath.split(RegExp(r'[\\/]')).last;
      _reciterName = name.replaceAll(RegExp(r'\.[^.]+$'), '');
    }
    if (khatmaName != null) {
      _khatmaName = khatmaName;
    } else {
      _khatmaName = BatchAlignmentService().khatmaDisplayName;
    }
    _isLocalSession = true;
    _localAudioPath = audioPath;
    _currentJsonPath = jsonPath;
    _hasUnsavedChanges = false;
    _saveStatus = 'idle';

    // Merge Quran text
    final quranText = await QuranDataService().getSurahAyahs(
      surahId,
      riwaya: _riwaya,
    );
    _segments = preserveText
        ? ayahs
        : QuranDataService().mergeQuranTextIntoSegments(ayahs, quranText);

    // فحص سلامة النص (التحقق من عدد الآيات وعدم وجود فقد نصي)
    if (quranText.isNotEmpty) {
      if (_segments.length == quranText.length) {
        _lastIntegrityNote = 'سلامة النص: مكتمل (${_segments.length}/${quranText.length} آية — الفقد النصي: صفر)';
      } else {
        _lastIntegrityNote = 'تنبيه: عدد الآيات المحمّلة (${_segments.length}) يختلف عن عدد آيات السورة (${quranText.length})';
      }
    } else {
      _lastIntegrityNote = null;
    }

    if (breaths.isNotEmpty) {
      _breathGroups = breaths;
    } else {
      // Fallback breath groups from ayahs
      _breathGroups = _segments.asMap().entries.map((entry) {
        final s = entry.value;
        return BreathGroup(
          groupIndex: entry.key + 1,
          startTime: s.start,
          endTime: s.end,
          duration: s.end - s.start,
          text: s.text,
          words: s.words,
          ayahNumbers: [s.ayahNumber],
        );
      }).toList();
    }

    _originalSegments = _segments.map((s) => s.copyWith()).toList();
    _originalBreathGroups = _breathGroups.map((b) => b.copyWith()).toList();

    _currentSegmentIndex = _segments.isNotEmpty ? 0 : null;
    _currentBreathIndex = _breathGroups.isNotEmpty ? 0 : null;
    _sessionRevision++;
    final revision = _sessionRevision;
    notifyListeners();

    if (audioPath != null && audioPath.isNotEmpty) {
      unawaited(_inspectLocalAudioMetadata(audioPath, revision));
    }
  }

  /// فحص الملف الصوتي المحلي بالخلفية لحساب بصمة SHA256 وفحص ترويسة MP3
  Future<void> _inspectLocalAudioMetadata(String audioPath, int revision) async {
    final inspection = await AudioFileInspector.inspectMp3Header(audioPath);
    if (revision != _sessionRevision) return;
    _mp3HeaderInspection = inspection;
    notifyListeners();

    final sha = await AudioFileInspector.computeFileSha256(audioPath);
    if (revision != _sessionRevision) return;
    if (sha != null && sha.isNotEmpty) {
      _audioSha256 = sha;
      notifyListeners();
    }
  }

  /// ضمان حساب بصمة SHA256 قبل الحفظ أو التصدير إذا كان الملف الصوتي متاحاً محلياً
  Future<void> ensureAudioSha256() async {
    if (_audioSha256 != null && _audioSha256!.isNotEmpty) return;
    if (_localAudioPath == null || _localAudioPath!.isEmpty) return;
    final sha = await AudioFileInspector.computeFileSha256(_localAudioPath!);
    if (sha != null && sha.isNotEmpty) {
      _audioSha256 = sha;
    }
  }

  /// استيراد التزمين مباشرة من ملف JSON مع تحقق مسبق وتشخيص واضح للأخطاء
  Future<bool> importAlignmentFromJson({
    required String jsonString,
    String? audioPath,
    String? jsonPath,
    String? khatmaName,
    int? overrideSurahId,
  }) async {
    _lastImportError = null;
    if (jsonString.trim().isEmpty) {
      _lastImportError = 'ملف الـ JSON فارغ تماماً.';
      notifyListeners();
      return false;
    }

    final parsed = QuranDataService().parseAlignmentJson(
      jsonString,
      defaultSurahId: overrideSurahId ?? _selectedSurahId,
    );

    if (parsed == null) {
      _lastImportError = 'تعذر قراءة ملف التزمين. تأكد أن الملف ليس ملف manifest وأنه يحتوي على قائمة ayahs أو segments صالحة.';
      notifyListeners();
      return false;
    }
    final importedRiwaya = parsed['riwaya'] as String?;
    if (importedRiwaya != null) _riwaya = importedRiwaya;

    final ayahs = parsed['ayahs'] as List<AyahSegment>;
    if (ayahs.isEmpty) {
      _lastImportError = 'تم قراءة الملف لكنه لا يحتوي على أي آيات (0 آية — تم تجنب الفشل الصامت).';
      notifyListeners();
      return false;
    }
    final breaths = parsed['breathGroups'] as List<BreathGroup>;
    final surahId = parsed['surahId'] as int;
    final bool sameSurahAsOpen = surahId == _selectedSurahId;
    final String? effectiveAudioPath =
        audioPath ?? (sameSurahAsOpen ? _localAudioPath : null);
    if (effectiveAudioPath == null && _localAudioPath != null) {
      unawaited(AudioService().clearSession());
    }

    await applyAlignmentResult(
      ayahs: ayahs,
      breaths: breaths,
      surahId: surahId,
      reciterName: (parsed['reciter'] as String?) ??
          (sameSurahAsOpen && _reciterName.isNotEmpty ? _reciterName : null),
      reciterCode: parsed['reciterCode'] as String?,
      audioSha256: parsed['audioSha256'] as String?,
      madeBy: parsed['madeBy'] as String?,
      method: parsed['method'] as String?,
      audioPath: effectiveAudioPath,
      jsonPath: jsonPath,
      khatmaName: khatmaName,
      preserveText: true,
    );

    return true;
  }

  void updateAyahSegment(int index, {double? start, double? end, bool syncLinked = true}) {
    if (index < 0 || index >= _segments.length) return;
    final current = _segments[index];
    final oldStart = current.start;
    final oldEnd = current.end;
    final updatedStart = start != null ? double.parse(start.toStringAsFixed(3)) : current.start;
    final updatedEnd = end != null ? double.parse(end.toStringAsFixed(3)) : current.end;

    if (updatedEnd <= updatedStart) return;

    List<WordSegment> updatedWords = List<WordSegment>.from(current.words);
    if (syncLinked && updatedWords.isNotEmpty) {
      if (start != null) {
        updatedWords[0] = updatedWords[0].copyWith(start: updatedStart);
      }
      if (end != null) {
        updatedWords[updatedWords.length - 1] = updatedWords.last.copyWith(end: updatedEnd);
      }
    }

    _segments[index] = current.copyWith(
      start: updatedStart,
      end: updatedEnd,
      words: updatedWords,
    );

    // Sync corresponding breath groups
    if (syncLinked) {
      for (int i = 0; i < _breathGroups.length; i++) {
        final bg = _breathGroups[i];
        if (start != null && (bg.startTime - oldStart).abs() < 0.15) {
          bg.startTime = updatedStart;
          bg.duration = bg.endTime - bg.startTime;
          if (bg.words.isNotEmpty) {
            bg.words[0] = bg.words[0].copyWith(start: updatedStart);
          }
        }
        if (end != null && (bg.endTime - oldEnd).abs() < 0.15) {
          bg.endTime = updatedEnd;
          bg.duration = bg.endTime - bg.startTime;
          if (bg.words.isNotEmpty) {
            bg.words[bg.words.length - 1] = bg.words.last.copyWith(end: updatedEnd);
          }
        }
      }
    }

    _triggerSaveIndicator();
    notifyListeners();
  }

  void updateBreathGroup(int index, {double? start, double? end, bool syncLinked = true}) {
    if (index < 0 || index >= _breathGroups.length) return;
    final current = _breathGroups[index];
    final oldStart = current.startTime;
    final oldEnd = current.endTime;
    final updatedStart = start != null ? double.parse(start.toStringAsFixed(3)) : current.startTime;
    final updatedEnd = end != null ? double.parse(end.toStringAsFixed(3)) : current.endTime;

    if (updatedEnd <= updatedStart) return;

    List<WordSegment> updatedWords = List<WordSegment>.from(current.words);
    if (syncLinked && updatedWords.isNotEmpty) {
      if (start != null) {
        updatedWords[0] = updatedWords[0].copyWith(start: updatedStart);
      }
      if (end != null) {
        updatedWords[updatedWords.length - 1] = updatedWords.last.copyWith(end: updatedEnd);
      }
    }

    _breathGroups[index] = current.copyWith(
      startTime: updatedStart,
      endTime: updatedEnd,
      duration: updatedEnd - updatedStart,
      words: updatedWords,
    );

    // Sync corresponding ayah boundaries
    if (syncLinked) {
      for (int i = 0; i < _segments.length; i++) {
        final seg = _segments[i];
        if (start != null && (seg.start - oldStart).abs() < 0.15) {
          updateAyahSegment(i, start: updatedStart, syncLinked: false);
        }
        if (end != null && (seg.end - oldEnd).abs() < 0.15) {
          updateAyahSegment(i, end: updatedEnd, syncLinked: false);
        }
      }
    }

    _triggerSaveIndicator();
    notifyListeners();
  }

  void updateWordSegment(int ayahIndex, int wordIndex, {double? start, double? end, bool syncLinked = true}) {
    if (ayahIndex < 0 || ayahIndex >= _segments.length) return;
    final ayah = _segments[ayahIndex];
    if (wordIndex < 0 || wordIndex >= ayah.words.length) return;

    final word = ayah.words[wordIndex];
    final updatedStart = start != null ? double.parse(start.toStringAsFixed(3)) : word.start;
    final updatedEnd = end != null ? double.parse(end.toStringAsFixed(3)) : word.end;

    if (updatedEnd <= updatedStart) return;

    final updatedWords = List<WordSegment>.from(ayah.words);
    updatedWords[wordIndex] = word.copyWith(start: updatedStart, end: updatedEnd);

    double newAyahStart = ayah.start;
    double newAyahEnd = ayah.end;

    if (syncLinked) {
      if (wordIndex == 0 && start != null) {
        newAyahStart = updatedStart;
      }
      if (wordIndex == ayah.words.length - 1 && end != null) {
        newAyahEnd = updatedEnd;
      }
    }

    _segments[ayahIndex] = ayah.copyWith(
      start: newAyahStart,
      end: newAyahEnd,
      words: updatedWords,
    );

    // Sync matching word inside breathGroups
    if (syncLinked) {
      for (final bg in _breathGroups) {
        for (int w = 0; w < bg.words.length; w++) {
          final bw = bg.words[w];
          if (bw.word == word.word && (bw.start - word.start).abs() < 0.05) {
            bg.words[w] = bw.copyWith(start: updatedStart, end: updatedEnd);
            if (w == 0 && start != null) {
              bg.startTime = updatedStart;
              bg.duration = bg.endTime - bg.startTime;
            }
            if (w == bg.words.length - 1 && end != null) {
              bg.endTime = updatedEnd;
              bg.duration = bg.endTime - bg.startTime;
            }
          }
        }
      }
    }

    _triggerSaveIndicator();
    notifyListeners();
  }

  void splitBreath(int index, double splitTime) {
    if (index < 0 || index >= _breathGroups.length) return;
    final target = _breathGroups[index];
    if (splitTime <= target.startTime || splitTime >= target.endTime) return;

    final formattedSplit = double.parse(splitTime.toStringAsFixed(3));
    final wordsBefore = target.words.where((w) => w.end <= splitTime).toList();
    final wordsAfter = target.words.where((w) => w.end > splitTime).toList();

    final group1 = BreathGroup(
      groupIndex: target.groupIndex,
      startTime: target.startTime,
      endTime: formattedSplit,
      duration: formattedSplit - target.startTime,
      text: wordsBefore.map((w) => w.word).join(' '),
      words: wordsBefore,
      ayahNumbers: target.ayahNumbers,
    );

    final group2 = BreathGroup(
      groupIndex: target.groupIndex + 1,
      startTime: formattedSplit,
      endTime: target.endTime,
      duration: target.endTime - formattedSplit,
      text: wordsAfter.map((w) => w.word).join(' '),
      words: wordsAfter,
      ayahNumbers: target.ayahNumbers,
    );

    _breathGroups.removeAt(index);
    _breathGroups.insert(index, group2);
    _breathGroups.insert(index, group1);

    // Re-index
    for (int i = 0; i < _breathGroups.length; i++) {
      _breathGroups[i].groupIndex = i + 1;
    }

    _triggerSaveIndicator();
    notifyListeners();
  }

  void splitAyah(int index, double splitTime) {
    if (index < 0 || index >= _segments.length) return;
    final target = _segments[index];
    if (splitTime <= target.start || splitTime >= target.end) return;

    final formattedSplit = double.parse(splitTime.toStringAsFixed(3));
    final wordsBefore = target.words.where((w) => w.end <= splitTime).toList();
    final wordsAfter = target.words.where((w) => w.end > splitTime).toList();

    final seg1 = target.copyWith(
      end: formattedSplit,
      text: wordsBefore.isNotEmpty ? wordsBefore.map((w) => w.word).join(' ') : target.text,
      words: wordsBefore,
    );

    final seg2 = target.copyWith(
      start: formattedSplit,
      text: wordsAfter.isNotEmpty ? wordsAfter.map((w) => w.word).join(' ') : target.text,
      words: wordsAfter,
    );

    _segments.removeAt(index);
    _segments.insert(index, seg2);
    _segments.insert(index, seg1);

    _triggerSaveIndicator();
    notifyListeners();
  }

  /// نقل أقرب علامة تقسيم إلى موضع زمني محدد فورياً دون قطع التشغيل
  bool moveNearestMarkerTo(double targetTime) {
    if (targetTime < 0) return false;
    final formattedTime = double.parse(targetTime.toStringAsFixed(3));

    if (_activeGranularity == AlignmentGranularity.breath) {
      if (_breathGroups.isEmpty) return false;
      int bestIndex = -1;
      bool isStartOfFirst = false;
      bool isEndOfLast = false;
      double minDiff = double.infinity;

      final diffFirst = (formattedTime - _breathGroups.first.startTime).abs();
      if (diffFirst < minDiff) {
        minDiff = diffFirst;
        isStartOfFirst = true;
      }

      for (int i = 0; i < _breathGroups.length - 1; i++) {
        final boundary = (_breathGroups[i].endTime + _breathGroups[i + 1].startTime) / 2;
        final diff = (formattedTime - boundary).abs();
        if (diff < minDiff) {
          minDiff = diff;
          bestIndex = i;
          isStartOfFirst = false;
          isEndOfLast = false;
        }
      }

      final diffLast = (formattedTime - _breathGroups.last.endTime).abs();
      if (diffLast < minDiff) {
        minDiff = diffLast;
        bestIndex = _breathGroups.length - 1;
        isStartOfFirst = false;
        isEndOfLast = true;
      }

      if (isStartOfFirst) {
        if (formattedTime < _breathGroups.first.endTime - 0.05) {
          updateBreathGroup(0, start: formattedTime, syncLinked: true);
        }
      } else if (isEndOfLast) {
        if (formattedTime > _breathGroups.last.startTime + 0.05) {
          updateBreathGroup(_breathGroups.length - 1, end: formattedTime, syncLinked: true);
        }
      } else if (bestIndex >= 0 && bestIndex < _breathGroups.length - 1) {
        final prev = _breathGroups[bestIndex];
        final next = _breathGroups[bestIndex + 1];
        if (formattedTime > prev.startTime + 0.05 && formattedTime < next.endTime - 0.05) {
          updateBreathGroup(bestIndex, end: formattedTime, syncLinked: true);
          updateBreathGroup(bestIndex + 1, start: formattedTime, syncLinked: true);
        }
      }

      return true;
    } else if (_activeGranularity == AlignmentGranularity.ayah) {
      if (_segments.isEmpty) return false;
      int bestIndex = -1;
      bool isStartOfFirst = false;
      bool isEndOfLast = false;
      double minDiff = double.infinity;

      final diffFirst = (formattedTime - _segments.first.start).abs();
      if (diffFirst < minDiff) {
        minDiff = diffFirst;
        isStartOfFirst = true;
      }

      for (int i = 0; i < _segments.length - 1; i++) {
        final boundary = (_segments[i].end + _segments[i + 1].start) / 2;
        final diff = (formattedTime - boundary).abs();
        if (diff < minDiff) {
          minDiff = diff;
          bestIndex = i;
          isStartOfFirst = false;
          isEndOfLast = false;
        }
      }

      final diffLast = (formattedTime - _segments.last.end).abs();
      if (diffLast < minDiff) {
        minDiff = diffLast;
        bestIndex = _segments.length - 1;
        isStartOfFirst = false;
        isEndOfLast = true;
      }

      if (isStartOfFirst) {
        if (formattedTime < _segments.first.end - 0.05) {
          updateAyahSegment(0, start: formattedTime, syncLinked: true);
        }
      } else if (isEndOfLast) {
        if (formattedTime > _segments.last.start + 0.05) {
          updateAyahSegment(_segments.length - 1, end: formattedTime, syncLinked: true);
        }
      } else if (bestIndex >= 0 && bestIndex < _segments.length - 1) {
        final prev = _segments[bestIndex];
        final next = _segments[bestIndex + 1];
        if (formattedTime > prev.start + 0.05 && formattedTime < next.end - 0.05) {
          updateAyahSegment(bestIndex, end: formattedTime, syncLinked: true);
          updateAyahSegment(bestIndex + 1, start: formattedTime, syncLinked: true);
        }
      }

      return true;
    } else {
      int? foundAyahIdx;
      int? foundWordIdx;
      double minDiff = double.infinity;
      for (int a = 0; a < _segments.length; a++) {
        final words = _segments[a].words;
        for (int w = 0; w < words.length - 1; w++) {
          final boundary = (words[w].end + words[w + 1].start) / 2;
          final diff = (formattedTime - boundary).abs();
          if (diff < minDiff) {
            minDiff = diff;
            foundAyahIdx = a;
            foundWordIdx = w;
          }
        }
      }
      if (foundAyahIdx != null && foundWordIdx != null) {
        final ayah = _segments[foundAyahIdx];
        final words = ayah.words;
        final prev = words[foundWordIdx];
        final next = words[foundWordIdx + 1];
        if (formattedTime > prev.start + 0.02 && formattedTime < next.end - 0.02) {
          updateWordSegment(foundAyahIdx, foundWordIdx, end: formattedTime);
          updateWordSegment(foundAyahIdx, foundWordIdx + 1, start: formattedTime);
        }
      }
      _triggerSaveIndicator();
      notifyListeners();
      return true;
    }
  }

  /// إضافة علامة تقسيم جديدة عند موضع زمني محدد فورياً دون قطع التشغيل
  bool addNewMarkerAt(double targetTime) {
    if (targetTime <= 0) return false;
    final formattedTime = double.parse(targetTime.toStringAsFixed(3));

    if (_activeGranularity == AlignmentGranularity.breath) {
      if (_breathGroups.isEmpty) return false;
      for (int i = 0; i < _breathGroups.length; i++) {
        final bg = _breathGroups[i];
        if (formattedTime > bg.startTime + 0.08 && formattedTime < bg.endTime - 0.08) {
          splitBreath(i, formattedTime);
          return true;
        }
      }
      for (int i = 0; i < _breathGroups.length; i++) {
        final bg = _breathGroups[i];
        if (formattedTime >= bg.startTime && formattedTime <= bg.endTime) {
          splitBreath(i, formattedTime);
          return true;
        }
      }
      return false;
    } else if (_activeGranularity == AlignmentGranularity.ayah) {
      if (_segments.isEmpty) return false;
      for (int i = 0; i < _segments.length; i++) {
        final seg = _segments[i];
        if (formattedTime > seg.start + 0.08 && formattedTime < seg.end - 0.08) {
          splitAyah(i, formattedTime);
          return true;
        }
      }
      return false;
    } else {
      return false;
    }
  }

  void mergeBreathWithNext(int index) {
    if (index < 0 || index >= _breathGroups.length - 1) return;
    final current = _breathGroups[index];
    final next = _breathGroups[index + 1];

    final merged = BreathGroup(
      groupIndex: current.groupIndex,
      startTime: current.startTime,
      endTime: next.endTime,
      duration: next.endTime - current.startTime,
      text: '${current.text} ${next.text}'.trim(),
      words: [...current.words, ...next.words],
      ayahNumbers: {...current.ayahNumbers, ...next.ayahNumbers}.toList(),
    );

    _breathGroups.removeAt(index + 1);
    _breathGroups[index] = merged;

    for (int i = 0; i < _breathGroups.length; i++) {
      _breathGroups[i].groupIndex = i + 1;
    }

    _triggerSaveIndicator();
    notifyListeners();
  }

  void bridgeSilenceGaps() {
    for (int i = 0; i < _segments.length - 1; i++) {
      final gap = _segments[i + 1].start - _segments[i].end;
      if (gap > 0 && gap < 0.25) {
        final mid = (_segments[i].end + _segments[i + 1].start) / 2;
        _segments[i].end = double.parse(mid.toStringAsFixed(3));
        _segments[i + 1].start = double.parse(mid.toStringAsFixed(3));
      }
    }

    for (int i = 0; i < _breathGroups.length - 1; i++) {
      final gap = _breathGroups[i + 1].startTime - _breathGroups[i].endTime;
      if (gap > 0 && gap < 0.3) {
        final mid = (_breathGroups[i].endTime + _breathGroups[i + 1].startTime) / 2;
        _breathGroups[i].endTime = double.parse(mid.toStringAsFixed(3));
        _breathGroups[i + 1].startTime = double.parse(mid.toStringAsFixed(3));
      }
    }

    _triggerSaveIndicator();
    notifyListeners();
  }

  void resetToOriginal() {
    if (_originalSegments.isEmpty) return;
    _segments = _originalSegments.map((s) => s.copyWith()).toList();
    _breathGroups = _originalBreathGroups.map((b) => b.copyWith()).toList();
    _triggerSaveIndicator();
    notifyListeners();
  }

  void _markUnsaved() {
    _hasUnsavedChanges = true;
    _saveStatus = 'unsaved';
    if (_timingMethod == 'tool') {
      _timingMethod = 'tool+manual';
    }
  }

  void _triggerSaveIndicator() {
    _markUnsaved();
    notifyListeners();
  }

  /// الاسم الافتراضي الموحد لملف التصدير (يحافظ على اسم الملف الأصلي أو النمط القياسي 003_آل_عمران.json)
  String getDefaultExportFileName() {
    if (_currentJsonPath != null && _currentJsonPath!.isNotEmpty) {
      return p.basename(_currentJsonPath!);
    }
    final surahPad = _selectedSurahId.toString().padLeft(3, '0');
    final safeName = currentSurah.nameArabic.replaceAll(' ', '_');
    return '${surahPad}_$safeName.json';
  }

  /// الحفظ المباشر (Ctrl+S) فوق نفس ملف JSON المفتوح بدون نافذة Save As
  Future<bool> saveInPlace() async {
    if (_currentJsonPath == null || _currentJsonPath!.isEmpty || _segments.isEmpty) {
      return false;
    }
    try {
      _saveStatus = 'saving';
      notifyListeners();

      await ensureAudioSha256();
      final jsonString = generateExportJson();
      final file = File(_currentJsonPath!);
      await file.writeAsString(jsonString, encoding: utf8);

      _hasUnsavedChanges = false;
      _saveStatus = 'saved';
      BatchAlignmentService().markSurahEditedAndSaved(_selectedSurahId);
      notifyListeners();

      Future.delayed(const Duration(seconds: 3), () {
        if (!_hasUnsavedChanges && _saveStatus == 'saved') {
          _saveStatus = 'idle';
          notifyListeners();
        }
      });
      return true;
    } catch (e) {
      debugPrint('saveInPlace error: $e');
      _saveStatus = 'error';
      notifyListeners();
      return false;
    }
  }

  /// تحديث المسار وحالة الحفظ بعد التصدير اليدوي عبر Save As
  void markSavedToPath(String path) {
    _currentJsonPath = path;
    _hasUnsavedChanges = false;
    _saveStatus = 'saved';
    BatchAlignmentService().markSurahEditedAndSaved(_selectedSurahId);
    notifyListeners();
    Future.delayed(const Duration(seconds: 3), () {
      if (!_hasUnsavedChanges && _saveStatus == 'saved') {
        _saveStatus = 'idle';
        notifyListeners();
      }
    });
  }

  String generateExportJson({bool minified = false}) {
    final exportData = {
      ...QuranMetadata.exportAlignment(
        riwaya: _alignmentRiwaya ?? _riwaya,
        surahNumber: _selectedSurahId,
        ayahs: _segments,
        breaths: _breathGroups,
        audioSha256: _audioSha256,
        audioFile: _localAudioPath?.split(RegExp(r'[\\/]')).last,
        reciterCode: _reciterCode,
        madeBy: _madeBy,
        method: _timingMethod,
      ),
      'surah_name': currentSurah.nameArabic,
      if (_reciterName.isNotEmpty) 'reciter': _reciterName,
    };
    return minified
        ? jsonEncode(exportData)
        : const JsonEncoder.withIndent('  ').convert(exportData);
  }
}
