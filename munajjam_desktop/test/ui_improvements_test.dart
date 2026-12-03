import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:munajjam_desktop/models/alignment_models.dart';
import 'package:munajjam_desktop/providers/alignment_provider.dart';
import 'package:munajjam_desktop/services/audio_file_inspector.dart';
import 'package:munajjam_desktop/services/qa_notes_service.dart';
import 'package:path/path.dart' as p;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  List<AyahSegment> sampleAyahs() => [
        AyahSegment(
          ayahNumber: 1,
          start: 0.0,
          end: 4.0,
          text: 'بِسْمِ اللَّهِ الرَّحْمَٰنِ الرَّحِيمِ',
          similarity: 0.99,
          words: [
            WordSegment(word: 'بِسْمِ', start: 0.0, end: 1.0, ayahNumber: 1, confidence: 0.99),
            WordSegment(word: 'اللَّهِ', start: 1.0, end: 2.0, ayahNumber: 1, confidence: 0.98),
            WordSegment(word: 'الرَّحْمَٰنِ', start: 2.0, end: 3.0, ayahNumber: 1, confidence: 0.97),
            WordSegment(word: 'الرَّحِيمِ', start: 3.0, end: 4.0, ayahNumber: 1, confidence: 0.99, isRepetition: true),
          ],
        ),
        AyahSegment(
          ayahNumber: 2,
          start: 4.0,
          end: 8.5,
          text: 'الْحَمْدُ لِلَّهِ رَبِّ الْعَالَمِينَ',
          similarity: 0.96,
          words: [
            WordSegment(word: 'الْحَمْدُ', start: 4.0, end: 5.5, ayahNumber: 2, confidence: 0.96),
            WordSegment(word: 'لِلَّهِ', start: 5.5, end: 6.5, ayahNumber: 2, confidence: 0.95),
            WordSegment(word: 'رَبِّ', start: 6.5, end: 7.5, ayahNumber: 2, confidence: 0.97),
            WordSegment(word: 'الْعَالَمِينَ', start: 7.5, end: 8.5, ayahNumber: 2, confidence: 0.98),
          ],
        ),
      ];

  test('in-place save writes directly to currentJsonPath and clears unsaved dirty flag', () async {
    final tempDir = await Directory.systemTemp.createTemp('munajjam_ui_test_');
    try {
      final jsonPath = p.join(tempDir.path, '001_الفاتحة.json');
      final provider = AlignmentProvider();
      await provider.applyAlignmentResult(
        ayahs: sampleAyahs(),
        breaths: [],
        surahId: 1,
        jsonPath: jsonPath,
        preserveText: true,
      );

      expect(provider.hasUnsavedChanges, isFalse);
      expect(provider.getDefaultExportFileName(), equals('001_الفاتحة.json'));

      provider.updateAyahSegment(0, end: 4.25);
      expect(provider.hasUnsavedChanges, isTrue);

      final saved = await provider.saveInPlace();
      expect(saved, isTrue);
      expect(provider.hasUnsavedChanges, isFalse);
      expect(File(jsonPath).existsSync(), isTrue);

      final content = jsonDecode(await File(jsonPath).readAsString()) as Map<String, dynamic>;
      expect((content['ayahs'][0]['end'] as num).toDouble(), closeTo(4.25, 0.001));
    } finally {
      await tempDir.delete(recursive: true);
    }
  });

  test('moveNearestMarkerTo cascades boundary updates to linked words and breath groups', () async {
    final provider = AlignmentProvider();
    await provider.applyAlignmentResult(
      ayahs: sampleAyahs(),
      breaths: [],
      surahId: 1,
      preserveText: true,
    );

    provider.moveNearestMarkerTo(4.30);
    expect(provider.segments[0].end, closeTo(4.30, 0.001));
    expect(provider.segments[0].words.last.end, closeTo(4.30, 0.001));
    expect(provider.segments[1].start, closeTo(4.30, 0.001));
    expect(provider.segments[1].words.first.start, closeTo(4.30, 0.001));
    expect(provider.breathGroups[0].endTime, closeTo(4.30, 0.001));
    expect(provider.breathGroups[1].startTime, closeTo(4.30, 0.001));
  });

  test('dismissRepetition clears false positive repetition and marks unsaved', () async {
    final provider = AlignmentProvider();
    await provider.applyAlignmentResult(
      ayahs: sampleAyahs(),
      breaths: [],
      surahId: 1,
      preserveText: true,
    );

    expect(provider.detailedRepetitions.length, equals(1));
    final ok = provider.dismissRepetition(provider.detailedRepetitions.first);
    expect(ok, isTrue);
    expect(provider.detailedRepetitions, isEmpty);
    expect(provider.hasUnsavedChanges, isTrue);
  });

  test('boundaryIssues detects overlaps and gaps and fixBoundaryOverlapsAndGaps resolves them', () async {
    final provider = AlignmentProvider();
    final ayahs = sampleAyahs();
    ayahs[0].end = 4.6; // overlap of 0.6s with ayah 2 start (4.0)
    await provider.applyAlignmentResult(
      ayahs: ayahs,
      breaths: [],
      surahId: 1,
      preserveText: true,
    );

    expect(provider.boundaryIssues.any((i) => i.type == BoundaryIssueType.overlap), isTrue);
    final fixed = provider.fixBoundaryOverlapsAndGaps();
    expect(fixed, equals(1));
    expect(provider.boundaryIssues.where((i) => i.type == BoundaryIssueType.overlap), isEmpty);
    expect(provider.segments[0].end, closeTo(provider.segments[1].start, 0.001));
  });

  test('Marqoom Audio v0.1 export includes audio_sha256, reciter_code, made_by, and method upgrade on manual edit', () async {
    final tempDir = await Directory.systemTemp.createTemp('munajjam_marqoom_audio_');
    try {
      final audioPath = p.join(
        tempDir.path,
        'QR_SC1447_ibrahim-dosari_As-Hf_mdd_128kbps_FX_001.wav',
      );
      await File(audioPath).writeAsBytes([0x52, 0x49, 0x46, 0x46, 1, 2, 3, 4]);

      final provider = AlignmentProvider();
      await provider.applyAlignmentResult(
        ayahs: sampleAyahs(),
        breaths: [],
        surahId: 1,
        audioPath: audioPath,
        preserveText: true,
      );
      await provider.ensureAudioSha256();

      final autoExport = jsonDecode(provider.generateExportJson()) as Map<String, dynamic>;
      expect(autoExport['made_by'], equals('munajjam'));
      expect(autoExport['method'], equals('tool'));
      expect(autoExport['reciter_code'], equals('ibrahim-dosari'));
      expect((autoExport['audio_sha256'] as String).length, equals(64));

      // Manual edit upgrades method from tool -> tool+manual
      provider.updateAyahSegment(0, end: 4.15);
      final editedExport = jsonDecode(provider.generateExportJson()) as Map<String, dynamic>;
      expect(editedExport['method'], equals('tool+manual'));

      // Round-trip import preserves Marqoom Audio v0.1 fields
      final imported = AlignmentProvider();
      final ok = await imported.importAlignmentFromJson(jsonString: jsonEncode(editedExport));
      expect(ok, isTrue);
      final reExported = jsonDecode(imported.generateExportJson()) as Map<String, dynamic>;
      expect(reExported['audio_sha256'], equals(autoExport['audio_sha256']));
      expect(reExported['reciter_code'], equals('ibrahim-dosari'));
      expect(reExported['made_by'], equals('munajjam'));
      expect(reExported['method'], equals('tool+manual'));
    } finally {
      await tempDir.delete(recursive: true);
    }
  });

  test('AudioFileInspector parses Raqim v2 and legacy QR filenames accurately without inventing riwayah', () {
    final v2 = AudioFileInspector.parseRaqimFileName(
      'QR_SC1447_ibrahim-dosari_As-Hf_mdd_128kbps_FX_001.mp3',
    );
    expect(v2, isNotNull);
    expect(v2!.producer, equals('SC1447'));
    expect(v2.reciterCode, equals('ibrahim-dosari'));
    expect(v2.canonicalRiwayah, equals('hafs_an_asim'));
    expect(v2.supportedLegacyRiwaya, equals('hafsh'));
    expect(v2.wajh, equals('mdd'));
    expect(v2.bitrateKbps, equals(128));
    expect(v2.hasEffects, isTrue);
    expect(v2.surahNumber, equals(1));

    final warsh = AudioFileInspector.parseRaqimFileName(
      'QR_SC1447_omar-kazabri_warsh-an-nafi_128kbps_002.m4a',
    );
    expect(warsh, isNotNull);
    expect(warsh!.reciterCode, equals('omar-kazabri'));
    expect(warsh.canonicalRiwayah, equals('warsh_an_nafi'));
    expect(warsh.supportedLegacyRiwaya, equals('warsh'));
    expect(warsh.surahNumber, equals(2));

    // Unsupported riwayah must NOT silently fall back to Hafs
    final qalun = AudioFileInspector.parseRaqimFileName(
      'QR_SC1447_mahmoud-husary_Na-Qa_128kbps_018.mp3',
    );
    expect(qalun, isNotNull);
    expect(qalun!.canonicalRiwayah, equals('qalun_an_nafi'));
    expect(qalun.supportedLegacyRiwaya, isNull);

    // Non-Raqim filename returns null
    expect(AudioFileInspector.parseRaqimFileName('001.mp3'), isNull);
  });

  test('AudioFileInspector detects MP3 Xing/Info/LAME headers and Sound Forge missing-padding defect', () {
    // Helper: build MPEG1 Layer III 128kbps 44100Hz Stereo frame (417 bytes without padding)
    Uint8List buildFrame({int bitrateIdx = 9, int padding = 0, String? xingTag, bool withLame = false}) {
      const bitrates = [0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320, 0];
      final frameLen = ((144 * bitrates[bitrateIdx] * 1000) ~/ 44100) + padding;
      final buf = Uint8List(frameLen);
      buf[0] = 0xFF;
      buf[1] = 0xFB; // MPEG1 Layer III, no CRC
      buf[2] = (bitrateIdx << 4) | (0 << 2) | (padding << 1); // 44100Hz
      buf[3] = 0x00; // Stereo (side info = 32 bytes)
      if (xingTag != null) {
        final pos = 4 + 32;
        for (int i = 0; i < xingTag.length; i++) {
          buf[pos + i] = xingTag.codeUnitAt(i);
        }
        if (withLame) {
          const lame = 'LAME3.100';
          for (int i = 0; i < lame.length; i++) {
            buf[pos + 120 + i] = lame.codeUnitAt(i);
          }
        }
      }
      return buf;
    }

    // 1. Healthy Raqim 2 MP3 with Info + LAME header
    final healthy = BytesBuilder()
      ..add(buildFrame(xingTag: 'Info', withLame: true))
      ..add(buildFrame(padding: 1));
    final resHealthy = AudioFileInspector.inspectMp3Bytes(healthy.toBytes());
    expect(resHealthy.hasLengthHeader, isTrue);
    expect(resHealthy.headerType, equals('Info'));
    expect(resHealthy.hasLameTag, isTrue);
    expect(resHealthy.hasWarning, isFalse);

    // 2. Defective Sound Forge CBR 128kbps MP3 (no Xing/Info, 0 padding bits across 25 frames)
    final sf = BytesBuilder();
    for (int i = 0; i < 25; i++) {
      sf.add(buildFrame(bitrateIdx: 9, padding: 0));
    }
    final resSf = AudioFileInspector.inspectMp3Bytes(sf.toBytes());
    expect(resSf.hasLengthHeader, isFalse);
    expect(resSf.hasWarning, isTrue);
    expect(resSf.missingCbrPadding, isTrue);
    expect(resSf.bitrateKbps, equals(128));
    expect(resSf.sampleRateHz, equals(44100));

    // 3. VBR MP3 without Xing header
    final vbr = BytesBuilder()
      ..add(buildFrame(bitrateIdx: 9))
      ..add(buildFrame(bitrateIdx: 11))
      ..add(buildFrame(bitrateIdx: 14));
    final resVbr = AudioFileInspector.inspectMp3Bytes(vbr.toBytes());
    expect(resVbr.hasLengthHeader, isFalse);
    expect(resVbr.hasWarning, isTrue);
    expect(resVbr.isVbrWithoutHeader, isTrue);
  });

  test('QaNotesService persists and reloads notes outside alignments folder', () async {
    final tempDir = await Directory.systemTemp.createTemp('munajjam_notes_test_');
    try {
      final svc = QaNotesService();
      await svc.loadForFolder(tempDir.path);
      await svc.addNote(surahId: 19, ayahNumber: 31, timestamp: 234.5, tag: 'recurring', note: 'وجعلني مباركاً');

      expect(File(p.join(tempDir.path, 'qa_notes.json')).existsSync(), isTrue);
      await svc.loadForFolder(tempDir.path);
      expect(svc.notes.length, equals(1));
      expect(svc.notes.first.ayahNumber, equals(31));
      expect(svc.notes.first.tag, equals('recurring'));
    } finally {
      await tempDir.delete(recursive: true);
    }
  });
}
