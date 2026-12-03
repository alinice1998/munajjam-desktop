import '../models/alignment_models.dart';

/// Marqoom terminology v0.1 & audio data v0.1 at the data boundary.
/// Legacy codes remain UI/asset aliases.
class QuranMetadata {
  static Map<String, dynamic> exportAlignment({
    required String riwaya,
    required int surahNumber,
    required List<AyahSegment> ayahs,
    required List<BreathGroup> breaths,
    String? audioSha256,
    String? audioFile,
    String? reciterCode,
    String madeBy = 'munajjam',
    String method = 'tool',
    String? alignmentEngine,
  }) => {
    ...describe(riwaya, madeBy: madeBy, method: method),
    'surah_number': surahNumber,
    if (audioSha256 != null && audioSha256.isNotEmpty)
      'audio_sha256': audioSha256,
    if (audioFile != null && audioFile.isNotEmpty) 'audio_file': audioFile,
    if (reciterCode != null && reciterCode.isNotEmpty)
      'reciter_code': reciterCode,
    if (alignmentEngine != null && alignmentEngine.isNotEmpty)
      'alignment_engine': alignmentEngine,
    'total_ayahs': ayahs.length,
    'total_breath_groups': breaths.length,
    'ayahs': ayahs.map((a) => a.toJson()).toList(),
    'breath_groups': breaths.map((b) => b.toJson()).toList(),
  };

  static String canonicalRiwayah(String value) => switch (value) {
    'hafsh' || 'hafs' || 'hafs_an_asim' => 'hafs_an_asim',
    'warsh' || 'warsh_an_nafi' => 'warsh_an_nafi',
    _ => throw FormatException('Unsupported riwayah: $value'),
  };

  static String legacyRiwaya(String value) =>
      canonicalRiwayah(value) == 'warsh_an_nafi' ? 'warsh' : 'hafsh';

  static String numbering(String value) =>
      canonicalRiwayah(value) == 'warsh_an_nafi' ? 'madani_last' : 'kufi';

  static Map<String, dynamic> describe(
    String value, {
    String madeBy = 'munajjam',
    String method = 'tool',
  }) => {
    'riwayah': canonicalRiwayah(value),
    'ayah_numbering_system': numbering(value),
    'time_unit': 'second',
    'time_origin': 'start_of_audio_file',
    'made_by': madeBy,
    'method': method,
    'word_segmentation':
        'Aligned spoken segments in chronological order; '
        'may contain repetition or multiple written words. Array indexes are '
        'not Quran word positions. Basmalah follows the supplied text.',
    'format_version': 2,
  };

  /// Reject a numbering mismatch before merging imported text with local assets.
  static String? importedRiwaya(Map<String, dynamic> data) {
    if (data['time_unit'] != null && data['time_unit'] != 'second') {
      throw const FormatException('Only second-based timings are supported');
    }
    if (data['time_origin'] != null &&
        data['time_origin'] != 'start_of_audio_file') {
      throw const FormatException('Unsupported time origin');
    }
    final value = data['riwayah'] ?? data['riwaya'];
    final system = data['ayah_numbering_system'];
    if (value == null) {
      if (system != null) {
        throw const FormatException(
          'A numbered import must declare its riwayah',
        );
      }
      return null; // Legacy files use the explicitly selected UI riwayah.
    }
    final legacy = legacyRiwaya(value.toString());
    if (system != null && system != numbering(legacy)) {
      throw const FormatException(
        'Unsupported ayah numbering for this riwayah',
      );
    }
    return legacy;
  }
}
