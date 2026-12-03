enum AlignmentGranularity {
  ayah,
  breath,
  word,
}

class WordSegment {
  final String word;
  double start;
  double end;
  final int? ayahNumber;
  final double confidence;
  final bool isRepetition;
  final String? repetitionType;

  WordSegment({
    required this.word,
    required this.start,
    required this.end,
    this.ayahNumber,
    this.confidence = 1.0,
    this.isRepetition = false,
    this.repetitionType,
  });

  double get duration => end - start;

  Map<String, dynamic> toJson() => {
        'word': word,
        'start': double.parse(start.toStringAsFixed(3)),
        'end': double.parse(end.toStringAsFixed(3)),
        if (ayahNumber != null) 'ayah_number': ayahNumber,
        'confidence': confidence,
        if (isRepetition) 'is_repetition': true,
        if (repetitionType != null) 'repetition_type': repetitionType,
      };

  factory WordSegment.fromJson(Map<String, dynamic> json) {
    return WordSegment(
      word: json['word'] ?? '',
      start: (json['start'] as num?)?.toDouble() ?? 0.0,
      end: (json['end'] as num?)?.toDouble() ?? 0.0,
      ayahNumber: json['ayah_number'] as int?,
      confidence: (json['confidence'] as num?)?.toDouble() ?? 1.0,
      isRepetition: json['is_repetition'] == true,
      repetitionType: json['repetition_type'] as String?,
    );
  }

  WordSegment copyWith({
    String? word,
    double? start,
    double? end,
    int? ayahNumber,
    double? confidence,
    bool? isRepetition,
    String? repetitionType,
  }) {
    return WordSegment(
      word: word ?? this.word,
      start: start ?? this.start,
      end: end ?? this.end,
      ayahNumber: ayahNumber ?? this.ayahNumber,
      confidence: confidence ?? this.confidence,
      isRepetition: isRepetition ?? this.isRepetition,
      repetitionType: repetitionType ?? this.repetitionType,
    );
  }
}

class BreathGroup {
  int groupIndex;
  double startTime;
  double endTime;
  double duration;
  String text;
  List<WordSegment> words;
  List<int> ayahNumbers;
  double similarity;
  bool isRepetition;
  String? repetitionType;
  String? overlapText;

  BreathGroup({
    required this.groupIndex,
    required this.startTime,
    required this.endTime,
    required this.duration,
    required this.text,
    required this.words,
    required this.ayahNumbers,
    double? similarity,
    this.isRepetition = false,
    this.repetitionType,
    this.overlapText,
  }) : similarity = similarity ??
            (words.isNotEmpty
                ? (words.map((w) => w.confidence).reduce((a, b) => a + b) / words.length)
                : 1.0);

  Map<String, dynamic> toJson() => {
        'group_index': groupIndex,
        'start_time': double.parse(startTime.toStringAsFixed(3)),
        'end_time': double.parse(endTime.toStringAsFixed(3)),
        'duration': double.parse(duration.toStringAsFixed(3)),
        'text': text,
        'similarity': similarity,
        'words': words.map((w) => w.toJson()).toList(),
        'ayah_numbers': ayahNumbers,
        if (isRepetition) 'is_repetition': true,
        if (repetitionType != null) 'repetition_type': repetitionType,
        if (overlapText != null) 'overlap_text': overlapText,
      };

  factory BreathGroup.fromJson(Map<String, dynamic> json) {
    var rawWords = json['words'] as List? ?? [];
    final parsedWords = rawWords.map((w) => WordSegment.fromJson(w as Map<String, dynamic>)).toList();
    final rawSim = (json['similarity'] as num?)?.toDouble() ?? (json['confidence'] as num?)?.toDouble();
    final computedSim = rawSim ??
        (parsedWords.isNotEmpty
            ? (parsedWords.map((w) => w.confidence).reduce((a, b) => a + b) / parsedWords.length)
            : 1.0);

    return BreathGroup(
      groupIndex: json['group_index'] ?? 1,
      startTime: (json['start_time'] as num?)?.toDouble() ?? 0.0,
      endTime: (json['end_time'] as num?)?.toDouble() ?? 0.0,
      duration: (json['duration'] as num?)?.toDouble() ?? 0.0,
      text: json['text'] ?? '',
      words: parsedWords,
      ayahNumbers: (json['ayah_numbers'] as List?)?.map((e) => e as int).toList() ?? [],
      similarity: computedSim,
      isRepetition: json['is_repetition'] == true,
      repetitionType: json['repetition_type'] as String?,
      overlapText: json['overlap_text'] as String?,
    );
  }

  BreathGroup copyWith({
    int? groupIndex,
    double? startTime,
    double? endTime,
    double? duration,
    String? text,
    List<WordSegment>? words,
    List<int>? ayahNumbers,
    double? similarity,
    bool? isRepetition,
    String? repetitionType,
    String? overlapText,
  }) {
    return BreathGroup(
      groupIndex: groupIndex ?? this.groupIndex,
      startTime: startTime ?? this.startTime,
      endTime: endTime ?? this.endTime,
      duration: duration ?? (endTime != null && startTime != null ? endTime - startTime : this.duration),
      text: text ?? this.text,
      words: words ?? this.words.map((w) => w.copyWith()).toList(),
      ayahNumbers: ayahNumbers ?? List.from(this.ayahNumbers),
      similarity: similarity ?? this.similarity,
      isRepetition: isRepetition ?? this.isRepetition,
      repetitionType: repetitionType ?? this.repetitionType,
      overlapText: overlapText ?? this.overlapText,
    );
  }
}

class AyahSegment {
  final int ayahNumber;
  double start;
  double end;
  String text;
  double similarity;
  List<WordSegment> words;

  AyahSegment({
    required this.ayahNumber,
    required this.start,
    required this.end,
    required this.text,
    double? similarity,
    this.words = const [],
  }) : similarity = similarity ??
            (words.isNotEmpty
                ? (words.map((w) => w.confidence).reduce((a, b) => a + b) / words.length)
                : 1.0);

  double get duration => end - start;

  Map<String, dynamic> toJson() => {
        'ayah_number': ayahNumber,
        'start': double.parse(start.toStringAsFixed(3)),
        'end': double.parse(end.toStringAsFixed(3)),
        'text': text,
        'similarity': similarity,
        'words': words.map((w) => w.toJson()).toList(),
      };

  factory AyahSegment.fromJson(Map<String, dynamic> json) {
    var rawWords = json['words'] as List? ?? [];
    final parsedWords = rawWords.map((w) => WordSegment.fromJson(w)).toList();
    final rawSim = (json['similarity'] as num?)?.toDouble() ?? (json['confidence'] as num?)?.toDouble();
    final computedSim = rawSim ??
        (parsedWords.isNotEmpty
            ? (parsedWords.map((w) => w.confidence).reduce((a, b) => a + b) / parsedWords.length)
            : 1.0);

    return AyahSegment(
      ayahNumber: json['ayah_number'] ?? 1,
      start: (json['start'] as num?)?.toDouble() ?? (json['start_time'] as num?)?.toDouble() ?? 0.0,
      end: (json['end'] as num?)?.toDouble() ?? (json['end_time'] as num?)?.toDouble() ?? 0.0,
      text: json['text'] ?? '',
      similarity: computedSim,
      words: parsedWords,
    );
  }

  AyahSegment copyWith({
    int? ayahNumber,
    double? start,
    double? end,
    String? text,
    double? similarity,
    List<WordSegment>? words,
  }) {
    return AyahSegment(
      ayahNumber: ayahNumber ?? this.ayahNumber,
      start: start ?? this.start,
      end: end ?? this.end,
      text: text ?? this.text,
      similarity: similarity ?? this.similarity,
      words: words ?? this.words.map((w) => w.copyWith()).toList(),
    );
  }
}

class RepetitionDetail {
  final int index;
  final double timestamp;
  final double endTime;
  final String text;
  final String ayahText;
  final int? ayahNumber;
  final bool isWord;
  final String? repetitionType;

  RepetitionDetail({
    required this.index,
    required this.timestamp,
    required this.endTime,
    required this.text,
    required this.ayahText,
    this.ayahNumber,
    this.isWord = true,
    this.repetitionType,
  });

  double get duration => (endTime - timestamp).clamp(0.0, double.infinity);
}

class ReviewItemDetail {
  final int index;
  final double timestamp;
  final double endTime;
  final String text;
  final String ayahText;
  final int? ayahNumber;
  final int? breathIndex;
  final double score;
  final AlignmentGranularity granularity;

  ReviewItemDetail({
    required this.index,
    required this.timestamp,
    required this.endTime,
    required this.text,
    required this.ayahText,
    this.ayahNumber,
    this.breathIndex,
    required this.score,
    required this.granularity,
  });

  double get duration => (endTime - timestamp).clamp(0.0, double.infinity);
}

enum BoundaryIssueType {
  nonZeroStart,
  gap,
  overlap,
  shortDuration,
}

class BoundaryIssue {
  final int ayahNumber;
  final double timestamp;
  final BoundaryIssueType type;
  final String titleAr;
  final String detailsAr;
  final bool isError;

  BoundaryIssue({
    required this.ayahNumber,
    required this.timestamp,
    required this.type,
    required this.titleAr,
    required this.detailsAr,
    this.isError = false,
  });
}

class QaNoteItem {
  final String id;
  final int surahId;
  final String surahName;
  final int ayahNumber;
  final double timestamp;
  String tag; // 'recurring' | 'single' | 'reviewed'
  String note;
  bool isResolved;
  final DateTime createdAt;

  QaNoteItem({
    required this.id,
    required this.surahId,
    required this.surahName,
    required this.ayahNumber,
    required this.timestamp,
    this.tag = 'single',
    this.note = '',
    this.isResolved = false,
    DateTime? createdAt,
  }) : createdAt = createdAt ?? DateTime.now();

  Map<String, dynamic> toJson() => {
        'id': id,
        'surah_id': surahId,
        'surah_name': surahName,
        'ayah_number': ayahNumber,
        'timestamp': double.parse(timestamp.toStringAsFixed(3)),
        'tag': tag,
        'note': note,
        'is_resolved': isResolved,
        'created_at': createdAt.toIso8601String(),
      };

  factory QaNoteItem.fromJson(Map<String, dynamic> json) {
    return QaNoteItem(
      id: (json['id'] ?? DateTime.now().microsecondsSinceEpoch.toString()).toString(),
      surahId: (json['surah_id'] as num?)?.toInt() ?? 1,
      surahName: (json['surah_name'] ?? '').toString(),
      ayahNumber: (json['ayah_number'] as num?)?.toInt() ?? 1,
      timestamp: (json['timestamp'] as num?)?.toDouble() ?? 0.0,
      tag: (json['tag'] ?? 'single').toString(),
      note: (json['note'] ?? '').toString(),
      isResolved: json['is_resolved'] == true,
      createdAt: DateTime.tryParse((json['created_at'] ?? '').toString()) ?? DateTime.now(),
    );
  }
}
