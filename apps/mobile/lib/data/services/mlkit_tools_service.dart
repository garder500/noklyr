import 'dart:io';

import 'package:flutter/services.dart';

class OcrBlockRect {
  const OcrBlockRect({
    required this.text,
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
  });

  final String text;
  final double left;
  final double top;
  final double right;
  final double bottom;
}

class OcrResult {
  const OcrResult({
    required this.text,
    required this.blocks,
    required this.blockRects,
    required this.imageWidth,
    required this.imageHeight,
  });

  final String text;
  final List<String> blocks;
  final List<OcrBlockRect> blockRects;
  final int imageWidth;
  final int imageHeight;
}

class ExtractedEntity {
  const ExtractedEntity({
    required this.type,
    required this.text,
    this.timestampMs,
  });

  final String type;
  final String text;
  final int? timestampMs;
}

class ScannedBarcode {
  const ScannedBarcode({
    required this.rawValue,
    required this.displayValue,
    required this.format,
    required this.valueType,
  });

  final String rawValue;
  final String displayValue;
  final int format;
  final int valueType;
}

/// Unified Dart bridge for Android Native ML Kit Vision/NLP, Camera, Voice (STT/TTS), & GPS.
class MlKitToolsService {
  MlKitToolsService({MethodChannel? mlKitChannel, MethodChannel? voiceChannel})
    : _mlKit = mlKitChannel ?? const MethodChannel('com.noklyr.app/mlkit'),
      _voice = voiceChannel ?? const MethodChannel('com.noklyr.app/voice');

  final MethodChannel _mlKit;
  final MethodChannel _voice;

  /// Launches Android native camera and returns the captured JPEG file path (or null if canceled).
  Future<String?> capturePhoto() async {
    if (!Platform.isAndroid) return null;
    return _mlKit.invokeMethod<String>('capturePhoto');
  }

  /// Runs on-device ML Kit OCR (Latin or Japanese+Latin) on [filePath] with normalized bounding boxes.
  Future<OcrResult> ocrFromFile(
    String filePath, {
    String script = 'latin',
  }) async {
    if (!Platform.isAndroid) {
      throw UnsupportedError('ML Kit OCR is only available on Android');
    }
    final res = await _mlKit.invokeMapMethod<String, dynamic>('ocrFromFile', {
      'path': filePath,
      'script': script,
    });
    final text = res?['text']?.toString() ?? '';
    final blocks =
        (res?['blocks'] as List?)?.map((e) => e.toString()).toList() ??
        const <String>[];
    final rects =
        (res?['blockRects'] as List?)
            ?.whereType<Map>()
            .map(
              (m) => OcrBlockRect(
                text: m['text']?.toString() ?? '',
                left: (m['left'] as num?)?.toDouble() ?? 0.0,
                top: (m['top'] as num?)?.toDouble() ?? 0.0,
                right: (m['right'] as num?)?.toDouble() ?? 1.0,
                bottom: (m['bottom'] as num?)?.toDouble() ?? 1.0,
              ),
            )
            .toList() ??
        const <OcrBlockRect>[];
    return OcrResult(
      text: text,
      blocks: blocks,
      blockRects: rects,
      imageWidth: (res?['imageWidth'] as num?)?.toInt() ?? 1000,
      imageHeight: (res?['imageHeight'] as num?)?.toInt() ?? 1000,
    );
  }

  /// Runs on-device ML Kit Barcode / QR scanning on [filePath].
  Future<List<ScannedBarcode>> scanBarcodeFromFile(String filePath) async {
    if (!Platform.isAndroid) {
      throw UnsupportedError(
        'ML Kit Barcode Scanning is only available on Android',
      );
    }
    final res = await _mlKit.invokeListMethod<dynamic>('scanBarcodeFromFile', {
      'path': filePath,
    });
    if (res == null) return const [];
    return res.whereType<Map>().map((m) {
      return ScannedBarcode(
        rawValue: m['rawValue']?.toString() ?? '',
        displayValue: m['displayValue']?.toString() ?? '',
        format: (m['format'] as num?)?.toInt() ?? 0,
        valueType: (m['valueType'] as num?)?.toInt() ?? 0,
      );
    }).toList();
  }

  /// Runs on-device ML Kit Entity Extraction (dates, URLs, emails, phone numbers, IBANs, etc.).
  Future<List<ExtractedEntity>> extractEntities(String text) async {
    if (!Platform.isAndroid) return const [];
    final res = await _mlKit.invokeListMethod<dynamic>('extractEntities', {
      'text': text,
    });
    if (res == null) return const [];
    return res.whereType<Map>().map((m) {
      return ExtractedEntity(
        type: m['type']?.toString() ?? 'entity',
        text: m['text']?.toString() ?? '',
        timestampMs: (m['timestampMs'] as num?)?.toInt(),
      );
    }).toList();
  }

  /// Generates a monochrome PNG QR code on-device via ZXing.
  Future<Uint8List?> generateQrPng(String content, {int size = 512}) async {
    if (!Platform.isAndroid) return null;
    return _mlKit.invokeMethod<Uint8List>('generateQrPng', {
      'content': content,
      'size': size,
    });
  }

  /// Captures one spoken utterance via Android native SpeechRecognizer.
  /// Pass [allowedLocales] on Android 14+ for automatic multi-language detection.
  Future<String> listenOnce({
    required String locale,
    List<String>? allowedLocales,
  }) async {
    if (!Platform.isAndroid) {
      throw UnsupportedError('Speech recognition is only available on Android');
    }
    final res = await _voice.invokeMethod<String>('listenOnce', {
      'locale': locale,
      'allowedLocales': ?allowedLocales,
    });
    return res?.trim() ?? '';
  }

  /// Like [listenOnce] but also returns the language the recognizer detected
  /// (Android 14+, when the bound speech service supports it).
  Future<SpeechResult> listenOnceDetailed({
    required String locale,
    List<String>? allowedLocales,
  }) async {
    if (!Platform.isAndroid) {
      throw UnsupportedError('Speech recognition is only available on Android');
    }
    final res = await _voice.invokeMapMethod<String, dynamic>('listenOnce', {
      'locale': locale,
      'allowedLocales': ?allowedLocales,
      'detailed': true,
    });
    return SpeechResult(
      text: (res?['text'] as String? ?? '').trim(),
      detectedLocale: res?['detectedLocale'] as String?,
      confidence: (res?['confidence'] as num?)?.toInt() ?? -1,
    );
  }

  /// Records ONE utterance and transcribes it in both locales (Android 13+).
  /// [DualSpeechResult.supported] is false when the speech service cannot
  /// transcribe recorded audio: fall back to [listenOnceDetailed] then.
  Future<DualSpeechResult> listenDual({
    required String localeA,
    required String localeB,
  }) async {
    if (!Platform.isAndroid) {
      return const DualSpeechResult(supported: false);
    }
    final res = await _voice.invokeMapMethod<String, dynamic>('listenDual', {
      'localeA': localeA,
      'localeB': localeB,
    });
    SpeechResult? side(Object? m) {
      if (m is! Map) return null;
      return SpeechResult(
        text: (m['text'] as String? ?? '').trim(),
        recognizerConfidence: (m['confidence'] as num?)?.toDouble() ?? -1,
        error: (m['error'] as num?)?.toInt(),
      );
    }

    return DualSpeechResult(
      supported: res?['supported'] == true,
      a: side(res?['a']),
      b: side(res?['b']),
    );
  }

  Future<void> stopDual() async {
    if (!Platform.isAndroid) return;
    await _voice.invokeMethod<void>('stopDual');
  }

  /// ML Kit language probabilities for [text]: {"fr": 0.93, "en": 0.04, ...}.
  Future<Map<String, double>> identifyPossibleLanguages(String text) async {
    if (!Platform.isAndroid || text.trim().isEmpty) return const {};
    final res = await _voice.invokeListMethod<Map<Object?, Object?>>(
      'identifyPossibleLanguages',
      {'text': text},
    );
    return {
      for (final m in res ?? const <Map<Object?, Object?>>[])
        (m['lang'] as String).toLowerCase(): (m['p'] as num).toDouble(),
    };
  }

  // ── Offline Whisper (sherpa-onnx): transcription + spoken language ──────

  Future<WhisperStatus> whisperStatus() async {
    if (!Platform.isAndroid) return const WhisperStatus();
    return WhisperStatus.fromMap(
      await _voice.invokeMapMethod<String, dynamic>('whisperStatus'),
    );
  }

  /// Starts the ~160 MB model download (poll [whisperStatus] for progress).
  Future<WhisperStatus> whisperDownload() async {
    if (!Platform.isAndroid) return const WhisperStatus();
    return WhisperStatus.fromMap(
      await _voice.invokeMapMethod<String, dynamic>('whisperDownload'),
    );
  }

  Future<void> whisperDelete() async {
    if (!Platform.isAndroid) return;
    await _voice.invokeMethod<void>('whisperDelete');
  }

  /// Frees the loaded model (call when leaving the voice screen).
  Future<void> whisperRelease() async {
    if (!Platform.isAndroid) return;
    await _voice.invokeMethod<void>('whisperRelease');
  }

  /// Records one utterance and transcribes it with auto language detection.
  Future<WhisperResult> listenWhisper() async => WhisperResult.fromMap(
    await _voice.invokeMapMethod<String, dynamic>('listenWhisper'),
  );

  /// Re-transcribes the last utterance forcing [language] ("fr", "en").
  Future<WhisperResult> whisperForceLast(String language) async =>
      WhisperResult.fromMap(
        await _voice.invokeMapMethod<String, dynamic>('whisperForceLast', {
          'language': language,
        }),
      );

  /// Diagnostics of the bound speech service (also logged natively as NoklyrSTT).
  Future<Map<String, dynamic>> speechProbe({List<String>? locales}) async {
    if (!Platform.isAndroid) return const {};
    try {
      return await _voice.invokeMapMethod<String, dynamic>('speechProbe', {
            'locales': ?locales,
          }) ??
          const {};
    } catch (e) {
      return {'error': e.toString()};
    }
  }

  /// Identifies the BCP-47 language code of [text] locally via ML Kit Language ID.
  Future<String> identifyLanguage(String text) async {
    if (!Platform.isAndroid || text.trim().isEmpty) return 'und';
    final res = await _voice.invokeMethod<String>('identifyLanguage', {
      'text': text,
    });
    return res?.trim().toLowerCase() ?? 'und';
  }

  Future<void> stopListening() async {
    if (!Platform.isAndroid) return;
    await _voice.invokeMethod<void>('stopListening');
  }

  /// Speaks [text] aloud using Android native TextToSpeech.
  /// Set [waitForCompletion] to true to await TTS playback end before re-listening.
  Future<void> speak(
    String text, {
    required String locale,
    bool waitForCompletion = false,
  }) async {
    if (!Platform.isAndroid) return;
    await _voice.invokeMethod<void>('speak', {
      'text': text,
      'locale': locale,
      'waitForCompletion': waitForCompletion,
    });
  }

  Future<void> stopSpeaking() async {
    if (!Platform.isAndroid) return;
    await _voice.invokeMethod<void>('stopSpeaking');
  }

  /// Resolves current GPS / Network coordinates via Android LocationManager.
  Future<({double lat, double lng, double accuracy, double? bearing, double? speed})>
      getLocation({bool fresh = false}) async {
    if (!Platform.isAndroid) {
      throw UnsupportedError('Location is only available on Android');
    }
    final res = await _voice.invokeMapMethod<String, dynamic>('getLocation', {
      'fresh': fresh,
    });
    if (res == null) throw Exception('Location unavailable');
    return (
      lat: (res['lat'] as num).toDouble(),
      lng: (res['lng'] as num).toDouble(),
      accuracy: (res['accuracy'] as num?)?.toDouble() ?? 0.0,
      bearing: (res['bearing'] as num?)?.toDouble(),
      speed: (res['speed'] as num?)?.toDouble(),
    );
  }

  /// Maps language display name to BCP-47 locale for Android STT & TTS.
  static String localeForLanguage(String lang) {
    return switch (lang.trim().toLowerCase()) {
      'french' || 'français' || 'fr' => 'fr-FR',
      'english' || 'anglais' || 'en' => 'en-US',
      'spanish' || 'espagnol' || 'es' => 'es-ES',
      'german' || 'allemand' || 'de' => 'de-DE',
      'japanese' || 'japonais' || 'ja' => 'ja-JP',
      'chinese' || 'chinois' || 'zh' => 'zh-CN',
      'italian' || 'italien' || 'it' => 'it-IT',
      'portuguese' || 'portugais' || 'pt' => 'pt-PT',
      'dutch' || 'néerlandais' || 'nl' => 'nl-NL',
      'korean' || 'coréen' || 'ko' => 'ko-KR',
      'arabic' || 'arabe' || 'ar' => 'ar-SA',
      'russian' || 'russe' || 'ru' => 'ru-RU',
      'polish' || 'polonais' || 'pl' => 'pl-PL',
      'turkish' || 'turc' || 'tr' => 'tr-TR',
      'vietnamese' || 'vietnamien' || 'vi' => 'vi-VN',
      'hindi' || 'hi' => 'hi-IN',
      'thai' || 'thaï' || 'th' => 'th-TH',
      'indonesian' || 'indonésien' || 'id' => 'id-ID',
      _ => 'en-US',
    };
  }
}

/// One recognized utterance. [confidence] follows Android's
/// LANGUAGE_DETECTION_CONFIDENCE_LEVEL_* (0 unknown … 3 highly confident, -1 none).
class SpeechResult {
  const SpeechResult({
    required this.text,
    this.detectedLocale,
    this.confidence = -1,
    this.recognizerConfidence = -1,
    this.error,
  });

  final String text;
  final String? detectedLocale;
  final int confidence;

  /// Recognizer's own score for the transcript (0..1, -1 when absent).
  final double recognizerConfidence;

  /// SpeechRecognizer error code when this transcription failed.
  final int? error;
}

/// Same utterance transcribed in locale A and in locale B.
class DualSpeechResult {
  const DualSpeechResult({required this.supported, this.a, this.b});

  final bool supported;
  final SpeechResult? a;
  final SpeechResult? b;

  bool get isEmpty => (a?.text.isEmpty ?? true) && (b?.text.isEmpty ?? true);
}

class WhisperStatus {
  const WhisperStatus({
    this.installed = false,
    this.downloading = false,
    this.progress = 0,
    this.sizeMb = 160,
    this.error,
  });

  factory WhisperStatus.fromMap(Map<String, dynamic>? m) => WhisperStatus(
    installed: m?['installed'] == true,
    downloading: m?['downloading'] == true,
    progress: (m?['progress'] as num?)?.toDouble() ?? 0,
    sizeMb: (m?['sizeMb'] as num?)?.toInt() ?? 160,
    error: m?['error'] as String?,
  );

  final bool installed;
  final bool downloading;
  final double progress;
  final int sizeMb;
  final String? error;
}

class WhisperResult {
  const WhisperResult({required this.text, required this.lang});

  factory WhisperResult.fromMap(Map<String, dynamic>? m) => WhisperResult(
    text: (m?['text'] as String? ?? '').trim(),
    lang: (m?['lang'] as String? ?? '').toLowerCase(),
  );

  final String text;

  /// Whisper language code ("fr", "en", ...), empty when unknown.
  final String lang;
}
