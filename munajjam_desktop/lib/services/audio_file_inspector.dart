import 'dart:io';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

/// بيانات مستخرجة تلقائياً من اسم ملف صوتي متوافق مع أداة «رقيم» (معيار مرقوم الصوتي v0.1)
/// مثال: QR_SC1447_ibrahim-dosari_As-Hf_mdd_128kbps_FX_001.mp3
class RaqimMetadata {
  final String? producer;
  final String? reciterCode;
  final String? canonicalRiwayah;
  final String? supportedLegacyRiwaya; // 'hafsh' أو 'warsh' فقط إن كانت مدعومة في منجّم
  final String? wajh;
  final int? bitrateKbps;
  final bool hasEffects;
  final int? surahNumber;

  const RaqimMetadata({
    this.producer,
    this.reciterCode,
    this.canonicalRiwayah,
    this.supportedLegacyRiwaya,
    this.wajh,
    this.bitrateKbps,
    this.hasEffects = false,
    this.surahNumber,
  });

  bool get hasAnyInfo =>
      reciterCode != null ||
      canonicalRiwayah != null ||
      surahNumber != null ||
      bitrateKbps != null;
}

/// نتيجة فحص ترويسة ملف MP3 (Xing / Info / VBRI + بايت الحشو)
class Mp3HeaderInspection {
  final bool isMp3;
  final bool hasLengthHeader;
  final String? headerType; // 'Xing', 'Info', 'VBRI'
  final bool hasLameTag;
  final bool isVbrWithoutHeader;
  final bool missingCbrPadding;
  final int? sampleRateHz;
  final int? bitrateKbps;

  const Mp3HeaderInspection({
    required this.isMp3,
    required this.hasLengthHeader,
    this.headerType,
    this.hasLameTag = false,
    this.isVbrWithoutHeader = false,
    this.missingCbrPadding = false,
    this.sampleRateHz,
    this.bitrateKbps,
  });

  static const Mp3HeaderInspection notMp3 = Mp3HeaderInspection(
    isMp3: false,
    hasLengthHeader: true,
  );

  bool get hasWarning => isMp3 && !hasLengthHeader;

  String get warningTitleAr {
    if (!hasWarning) return '';
    if (missingCbrPadding) {
      return 'ملف MP3 بلا ترويسة طول وبلا بايت حشو (خطأ شائع في Sound Forge)';
    }
    if (isVbrWithoutHeader) {
      return 'ملف MP3 بمعدل بت متغير (VBR) دون ترويسة Xing';
    }
    return 'ملف MP3 بلا ترويسة طول (Xing / Info)';
  }

  String get warningDetailsAr {
    if (!hasWarning) return '';
    final buffer = StringBuffer();
    if (missingCbrPadding) {
      buffer.write(
        'هذا الملف يفتقر لترويسة الطول (Xing/Info) وكل إطاراته بلا بايت حشو '
        '(${bitrateKbps ?? ''}kbps / ${sampleRateHz ?? ''}Hz). '
        'التزمين والمراجعة داخل منجّم دقيقان لأن منجّم يفك الصوت إلى WAV، '
        'لكن المتصفحات والمشغّلات والمنصات قد تُظهر ترحيلًا متزايدًا قد يبلغ ثواني في السور الطويلة.',
      );
    } else if (isVbrWithoutHeader) {
      buffer.write(
        'هذا الملف بمعدل بت متغير (VBR) دون ترويسة Xing، ما يجعل المتصفحات تخطئ في حساب مدته وفي القفز للآيات.',
      );
    } else {
      buffer.write(
        'هذا الملف لا يحتوي على ترويسة طول (Xing/Info/LAME). قد يبدأ الصوت فيه بإزاحة صمت غير مسجّلة أو تخطئ بعض المشغّلات في حساب مدته.',
      );
    }
    buffer.write(
      '\n\nالحل الموصى به: زمّن على ملف WAV الأصلي ثم أنتج MP3/M4A بأداة «رقيم 2»، '
      'أو أضف الترويسة دون إعادة ترميز عبر رقيم 2 / FFmpeg (-c copy -write_xing 1).',
    );
    return buffer.toString();
  }
}

/// أداة فحص الملفات الصوتية: بصمة SHA256 + قارئ أسماء «رقيم» + فاحص ترويسة MP3
class AudioFileInspector {
  static final Map<String, String> _sha256Cache = {};
  static final Map<String, Mp3HeaderInspection> _mp3Cache = {};

  /// جدول رموز الروايات القياسية في معيار مرقوم الصوتي v0.1 (الرمز القصير والكامل)
  static const Map<String, String> _raqimRiwayahMap = {
    'na-qa': 'qalun_an_nafi',
    'qalun-an-nafi': 'qalun_an_nafi',
    'na-wa': 'warsh_an_nafi',
    'warsh-an-nafi': 'warsh_an_nafi',
    'ik-ba': 'bazzi_an_ibn_kathir',
    'bazzi-an-ibn-kathir': 'bazzi_an_ibn_kathir',
    'ik-qu': 'qunbul_an_ibn_kathir',
    'qunbul-an-ibn-kathir': 'qunbul_an_ibn_kathir',
    'aa-du': 'duri_an_abi_amr',
    'duri-an-abi-amr': 'duri_an_abi_amr',
    'aa-su': 'susi_an_abi_amr',
    'susi-an-abi-amr': 'susi_an_abi_amr',
    'is-hi': 'hisham_an_ibn_amir',
    'hisham-an-ibn-amir': 'hisham_an_ibn_amir',
    'is-id': 'ibn_dhakwan_an_ibn_amir',
    'ibn-dhakwan-an-ibn-amir': 'ibn_dhakwan_an_ibn_amir',
    'as-sh': 'shubah_an_asim',
    'shubah-an-asim': 'shubah_an_asim',
    'as-hf': 'hafs_an_asim',
    'hafs-an-asim': 'hafs_an_asim',
    'ha-kh': 'khalaf_an_hamzah',
    'khalaf-an-hamzah': 'khalaf_an_hamzah',
    'ha-kl': 'khallad_an_hamzah',
    'khallad-an-hamzah': 'khallad_an_hamzah',
    'ki-ab': 'abu_al_harith_an_al_kisai',
    'abu-al-harith-an-al-kisai': 'abu_al_harith_an_al_kisai',
    'ki-du': 'duri_an_al_kisai',
    'duri-an-al-kisai': 'duri_an_al_kisai',
    'aj-iw': 'ibn_wardan_an_abi_jafar',
    'ibn-wardan-an-abi-jafar': 'ibn_wardan_an_abi_jafar',
    'aj-ij': 'ibn_jammaz_an_abi_jafar',
    'ibn-jammaz-an-abi-jafar': 'ibn_jammaz_an_abi_jafar',
    'yq-ru': 'ruways_an_yaqub',
    'ruways-an-yaqub': 'ruways_an_yaqub',
    'yq-rh': 'rawh_an_yaqub',
    'rawh-an-yaqub': 'rawh_an_yaqub',
    'kh-is': 'ishaq_an_khalaf',
    'ishaq-an-khalaf': 'ishaq_an_khalaf',
    'kh-id': 'idris_an_khalaf',
    'idris-an-khalaf': 'idris_an_khalaf',
  };

  /// تحليل اسم ملف صوتي متوافق مع أداة «رقيم» (v2 والنمط السابق QR_...)
  /// لا يخترع أي قيمة غير مصرح بها في اسم الملف.
  static RaqimMetadata? parseRaqimFileName(String filePath) {
    final baseName = p.basenameWithoutExtension(filePath).trim();
    if (baseName.isEmpty) return null;

    final parts = baseName.split('_').where((s) => s.isNotEmpty).toList();
    if (parts.length < 4 || parts.first.toUpperCase() != 'QR') {
      return null;
    }

    int? riwayahIdx;
    String? canonicalRiwayah;
    for (int i = 2; i < parts.length; i++) {
      final mapped = _raqimRiwayahMap[parts[i].toLowerCase()];
      if (mapped != null) {
        riwayahIdx = i;
        canonicalRiwayah = mapped;
        break;
      }
    }

    // استخراج رقم السورة من آخر حقل (001..114)
    int? surahNumber;
    int endIdx = parts.length;
    final lastNum = int.tryParse(parts.last);
    if (lastNum != null && lastNum >= 1 && lastNum <= 114 && parts.last.length <= 3) {
      surahNumber = lastNum;
      endIdx = parts.length - 1;
    }

    final producer = parts.length > 1 ? parts[1] : null;

    // رمز القارئ: الحقل (أو الحقول) بين المنتج ورمز الرواية
    String? reciterCode;
    if (riwayahIdx != null && riwayahIdx > 2) {
      final rawReciter = parts.sublist(2, riwayahIdx).join('-').toLowerCase();
      final cleaned = rawReciter.replaceAll(RegExp(r'[^a-z0-9\-]'), '').replaceAll(RegExp(r'-+'), '-');
      if (cleaned.isNotEmpty) {
        reciterCode = cleaned;
      }
    }

    int? bitrateKbps;
    bool hasEffects = false;
    String? wajh;

    if (riwayahIdx != null) {
      for (int i = riwayahIdx + 1; i < endIdx; i++) {
        final token = parts[i];
        final lower = token.toLowerCase();
        final kbpsMatch = RegExp(r'^(\d+)kbps$').firstMatch(lower);
        final legacyBrMatch = RegExp(r'^br(\d+)$').firstMatch(lower);
        if (kbpsMatch != null) {
          bitrateKbps = int.tryParse(kbpsMatch.group(1)!);
        } else if (legacyBrMatch != null) {
          bitrateKbps = int.tryParse(legacyBrMatch.group(1)!);
        } else if (lower == 'fx' || lower == 'effects') {
          hasEffects = true;
        } else if (wajh == null && RegExp(r'^[a-z0-9\-]+$').hasMatch(lower)) {
          wajh = lower;
        }
      }
    }

    String? supportedLegacy;
    if (canonicalRiwayah == 'hafs_an_asim') {
      supportedLegacy = 'hafsh';
    } else if (canonicalRiwayah == 'warsh_an_nafi') {
      supportedLegacy = 'warsh';
    }

    final meta = RaqimMetadata(
      producer: producer,
      reciterCode: reciterCode,
      canonicalRiwayah: canonicalRiwayah,
      supportedLegacyRiwaya: supportedLegacy,
      wajh: wajh,
      bitrateKbps: bitrateKbps,
      hasEffects: hasEffects,
      surahNumber: surahNumber,
    );
    return meta.hasAnyInfo ? meta : null;
  }

  /// حساب بصمة SHA256 للملف الصوتي عبر القراءة المتدفقة (آمن للملفات الضخمة ومخزّن مؤقتاً)
  static Future<String?> computeFileSha256(String filePath) async {
    try {
      final file = File(filePath);
      if (!await file.exists()) return null;
      final stat = await file.stat();
      final cacheKey = '$filePath|${stat.size}|${stat.modified.millisecondsSinceEpoch}';
      final cached = _sha256Cache[cacheKey];
      if (cached != null) return cached;

      final digest = await sha256.bind(file.openRead()).first;
      final hex = digest.toString().toLowerCase();
      _sha256Cache[cacheKey] = hex;
      return hex;
    } catch (_) {
      return null;
    }
  }

  /// فحص ترويسة ملف MP3 بسرعة فائقة (قراءة أول بضعة كيلوبايت فقط)
  static Future<Mp3HeaderInspection> inspectMp3Header(String filePath) async {
    if (p.extension(filePath).toLowerCase() != '.mp3') {
      return Mp3HeaderInspection.notMp3;
    }
    try {
      final file = File(filePath);
      if (!await file.exists()) return Mp3HeaderInspection.notMp3;
      final stat = await file.stat();
      final cacheKey = '$filePath|${stat.size}|${stat.modified.millisecondsSinceEpoch}';
      final cached = _mp3Cache[cacheKey];
      if (cached != null) return cached;

      final raf = await file.open();
      try {
        final fileLen = await raf.length();
        if (fileLen < 16) return Mp3HeaderInspection.notMp3;

        // 1. تخطي وسم ID3v2 إن وُجد في بداية الملف
        int audioOffset = 0;
        final id3Probe = await raf.read(10);
        if (id3Probe.length == 10 &&
            id3Probe[0] == 0x49 && // 'I'
            id3Probe[1] == 0x44 && // 'D'
            id3Probe[2] == 0x33) { // '3'
          final tagSize = ((id3Probe[6] & 0x7F) << 21) |
              ((id3Probe[7] & 0x7F) << 14) |
              ((id3Probe[8] & 0x7F) << 7) |
              (id3Probe[9] & 0x7F);
          final hasFooter = (id3Probe[5] & 0x10) != 0;
          audioOffset = 10 + tagSize + (hasFooter ? 10 : 0);
        }

        if (audioOffset >= fileLen) {
          return const Mp3HeaderInspection(isMp3: true, hasLengthHeader: false);
        }

        await raf.setPosition(audioOffset);
        final bytesToRead = (fileLen - audioOffset).clamp(0, 131072);
        final chunk = await raf.read(bytesToRead);
        final result = inspectMp3Bytes(chunk);
        _mp3Cache[cacheKey] = result;
        return result;
      } finally {
        await raf.close();
      }
    } catch (_) {
      return Mp3HeaderInspection.notMp3;
    }
  }

  /// تحليل بايتات MP3 (تُستخدم مباشرةً أيضاً في اختبارات الوحدة)
  static Mp3HeaderInspection inspectMp3Bytes(Uint8List data) {
    if (data.length < 4) {
      return const Mp3HeaderInspection(isMp3: true, hasLengthHeader: false);
    }

    int offset = 0;
    // تخطي ID3v2 في حال تمرير بايتات كاملة من بداية الملف
    if (data.length >= 10 &&
        data[0] == 0x49 &&
        data[1] == 0x44 &&
        data[2] == 0x33) {
      final tagSize = ((data[6] & 0x7F) << 21) |
          ((data[7] & 0x7F) << 14) |
          ((data[8] & 0x7F) << 7) |
          (data[9] & 0x7F);
      final hasFooter = (data[5] & 0x10) != 0;
      offset = 10 + tagSize + (hasFooter ? 10 : 0);
      if (offset + 4 > data.length) {
        return const Mp3HeaderInspection(isMp3: true, hasLengthHeader: false);
      }
    }

    // البحث عن أول إطار صوتي MPEG صالح
    _MpegFrameInfo? firstFrame;
    int firstFramePos = -1;
    final scanLimit = (offset + 16384).clamp(0, data.length - 4);
    for (int i = offset; i <= scanLimit; i++) {
      final frame = _parseMpegHeader(data, i);
      if (frame != null) {
        // تحقق من صحة الإطار التالي لتجنب المطابقات العشوائية
        final nextPos = i + frame.frameLength;
        if (nextPos + 4 <= data.length && _parseMpegHeader(data, nextPos) != null) {
          firstFrame = frame;
          firstFramePos = i;
          break;
        }
        if (firstFrame == null) {
          firstFrame = frame;
          firstFramePos = i;
        }
      }
    }

    if (firstFrame == null || firstFramePos < 0) {
      return const Mp3HeaderInspection(isMp3: true, hasLengthHeader: false);
    }

    // فحص ترويسة Xing / Info عند الموضع القياسي بعد Side Info
    final isMpeg1 = firstFrame.mpegVersion == 3;
    final isMono = firstFrame.channelMode == 3;
    final sideInfoSize = isMpeg1 ? (isMono ? 17 : 32) : (isMono ? 9 : 17);
    final xingPos = firstFramePos + 4 + sideInfoSize;
    final vbriPos = firstFramePos + 4 + 32;

    String? headerType;
    if (_matchesAscii(data, xingPos, 'Xing')) {
      headerType = 'Xing';
    } else if (_matchesAscii(data, xingPos, 'Info')) {
      headerType = 'Info';
    } else if (_matchesAscii(data, vbriPos, 'VBRI')) {
      headerType = 'VBRI';
    }

    bool hasLameTag = false;
    if (headerType != null) {
      final frameEnd = (firstFramePos + firstFrame.frameLength).clamp(0, data.length);
      for (int j = xingPos; j + 4 <= frameEnd; j++) {
        if (_matchesAscii(data, j, 'LAME')) {
          hasLameTag = true;
          break;
        }
      }
      return Mp3HeaderInspection(
        isMp3: true,
        hasLengthHeader: true,
        headerType: headerType,
        hasLameTag: hasLameTag,
        sampleRateHz: firstFrame.sampleRateHz,
        bitrateKbps: firstFrame.bitrateKbps,
      );
    }

    // لا توجد ترويسة طول — فحص الإطارات التالية لاكتشاف VBR أو إسقاط بايت الحشو (Sound Forge)
    final bitrates = <int>{};
    int validFrames = 0;
    int paddedFrames = 0;
    int pos = firstFramePos;

    while (validFrames < 80 && pos + 4 <= data.length) {
      final f = _parseMpegHeader(data, pos);
      if (f == null || f.frameLength <= 0) break;
      bitrates.add(f.bitrateKbps);
      if (f.paddingBit == 1) paddedFrames++;
      validFrames++;
      pos += f.frameLength;
    }

    final isVbr = bitrates.length > 1;
    final multiplier = firstFrame.mpegVersion == 3 ? 144 : 72;
    final needsPadding = (multiplier * firstFrame.bitrateKbps * 1000) % firstFrame.sampleRateHz != 0;
    final missingPadding = !isVbr && needsPadding && validFrames >= 20 && paddedFrames == 0;

    return Mp3HeaderInspection(
      isMp3: true,
      hasLengthHeader: false,
      isVbrWithoutHeader: isVbr,
      missingCbrPadding: missingPadding,
      sampleRateHz: firstFrame.sampleRateHz,
      bitrateKbps: firstFrame.bitrateKbps,
    );
  }

  static bool _matchesAscii(Uint8List data, int offset, String tag) {
    if (offset < 0 || offset + tag.length > data.length) return false;
    for (int i = 0; i < tag.length; i++) {
      if (data[offset + i] != tag.codeUnitAt(i)) return false;
    }
    return true;
  }

  static _MpegFrameInfo? _parseMpegHeader(Uint8List data, int offset) {
    if (offset < 0 || offset + 4 > data.length) return null;
    final b0 = data[offset];
    final b1 = data[offset + 1];
    final b2 = data[offset + 2];
    final b3 = data[offset + 3];

    if (b0 != 0xFF || (b1 & 0xE0) != 0xE0) return null;

    final version = (b1 >> 3) & 0x03; // 3=MPEG1, 2=MPEG2, 0=MPEG2.5, 1=reserved
    final layer = (b1 >> 1) & 0x03; // 1=Layer III
    final bitrateIdx = (b2 >> 4) & 0x0F;
    final sampleRateIdx = (b2 >> 2) & 0x03;
    final padding = (b2 >> 1) & 0x01;
    final channelMode = (b3 >> 6) & 0x03;

    if (version == 1 || layer != 1) return null; // نركز على Layer III (MP3)
    if (bitrateIdx == 0 || bitrateIdx == 15 || sampleRateIdx == 3) return null;

    const mpeg1L3Bitrates = [
      0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320, 0
    ];
    const mpeg2L3Bitrates = [
      0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160, 0
    ];
    const sampleRates = {
      3: [44100, 48000, 32000],
      2: [22050, 24000, 16000],
      0: [11025, 12000, 8000],
    };

    final bitrate = version == 3 ? mpeg1L3Bitrates[bitrateIdx] : mpeg2L3Bitrates[bitrateIdx];
    final sampleRate = sampleRates[version]![sampleRateIdx];
    if (bitrate <= 0 || sampleRate <= 0) return null;

    final multiplier = version == 3 ? 144 : 72;
    final frameLength = ((multiplier * bitrate * 1000) ~/ sampleRate) + padding;
    if (frameLength < 24) return null;

    return _MpegFrameInfo(
      mpegVersion: version,
      bitrateKbps: bitrate,
      sampleRateHz: sampleRate,
      paddingBit: padding,
      channelMode: channelMode,
      frameLength: frameLength,
    );
  }
}

class _MpegFrameInfo {
  final int mpegVersion;
  final int bitrateKbps;
  final int sampleRateHz;
  final int paddingBit;
  final int channelMode;
  final int frameLength;

  const _MpegFrameInfo({
    required this.mpegVersion,
    required this.bitrateKbps,
    required this.sampleRateHz,
    required this.paddingBit,
    required this.channelMode,
    required this.frameLength,
  });
}
