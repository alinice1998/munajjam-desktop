import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import '../models/alignment_models.dart';
import '../models/surah_model.dart';

/// خدمة مدمجة لحفظ ملاحظات وإشارات مراجعة الجودة على مستوى الختمة الكاملة
/// تُحفظ في ملف qa_notes.json داخل المجلد الأب للختمة (بعيداً عن مجلد alignments/)
class QaNotesService extends ChangeNotifier {
  static final QaNotesService _instance = QaNotesService._internal();
  factory QaNotesService() => _instance;
  QaNotesService._internal();

  final List<QaNoteItem> _notes = [];
  String? _storageFolderPath;

  List<QaNoteItem> get notes => List.unmodifiable(_notes);
  String? get storageFolderPath => _storageFolderPath;

  int get unresolvedCount => _notes.where((n) => !n.isResolved).length;

  List<QaNoteItem> notesForSurah(int surahId) =>
      _notes.where((n) => n.surahId == surahId).toList();

  File _resolveNotesFile() {
    final baseDir = (_storageFolderPath != null && Directory(_storageFolderPath!).existsSync())
        ? _storageFolderPath!
        : p.join(Directory.systemTemp.path, 'munajjam_cache');
    if (!Directory(baseDir).existsSync()) {
      Directory(baseDir).createSync(recursive: true);
    }
    return File(p.join(baseDir, 'qa_notes.json'));
  }

  Future<void> loadForFolder(String? folderPath) async {
    _storageFolderPath = folderPath;
    _notes.clear();
    try {
      final file = _resolveNotesFile();
      if (await file.exists()) {
        final content = await file.readAsString();
        final decoded = jsonDecode(content);
        if (decoded is List) {
          for (final item in decoded) {
            if (item is Map) {
              _notes.add(QaNoteItem.fromJson(Map<String, dynamic>.from(item)));
            }
          }
        }
      }
    } catch (e) {
      debugPrint('QaNotesService load error: $e');
    }
    notifyListeners();
  }

  Future<void> _persist() async {
    try {
      final file = _resolveNotesFile();
      final jsonStr = const JsonEncoder.withIndent('  ').convert(_notes.map((n) => n.toJson()).toList());
      await file.writeAsString(jsonStr, encoding: utf8);
    } catch (e) {
      debugPrint('QaNotesService persist error: $e');
    }
  }

  Future<void> addNote({
    required int surahId,
    required int ayahNumber,
    required double timestamp,
    String tag = 'single',
    String note = '',
  }) async {
    final surah = getSurahById(surahId);
    final item = QaNoteItem(
      id: '${DateTime.now().microsecondsSinceEpoch}_${surahId}_$ayahNumber',
      surahId: surahId,
      surahName: surah.nameArabic,
      ayahNumber: ayahNumber,
      timestamp: timestamp,
      tag: tag,
      note: note.trim(),
    );
    _notes.insert(0, item);
    notifyListeners();
    await _persist();
  }

  Future<void> toggleResolved(String id) async {
    final idx = _notes.indexWhere((n) => n.id == id);
    if (idx == -1) return;
    _notes[idx].isResolved = !_notes[idx].isResolved;
    notifyListeners();
    await _persist();
  }

  Future<void> updateTag(String id, String tag) async {
    final idx = _notes.indexWhere((n) => n.id == id);
    if (idx == -1) return;
    _notes[idx].tag = tag;
    notifyListeners();
    await _persist();
  }

  Future<void> deleteNote(String id) async {
    _notes.removeWhere((n) => n.id == id);
    notifyListeners();
    await _persist();
  }
}
