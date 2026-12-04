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
  MlKitToolsService({
    MethodChannel? mlKitChannel,
    MethodChannel? voiceChannel,
  })  : _mlKit = mlKitChannel ?? const MethodChannel('com.noklyr.app/mlkit'),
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
    final res = await _mlKit.invokeMapMethod<String, dynamic>(
      'ocrFromFile',
      {'path': filePath, 'script': script},
    );
    final text = res?['text']?.toString() ?? '';
    final blocks = (res?['blocks'] as List?)
            ?.map((e) => e.toString())
            .toList() ??
        const <String>[];
    final rects = (res?['blockRects'] as List?)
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
      throw UnsupportedError('ML Kit Barcode Scanning is only available on Android');
    }
    final res = await _mlKit.invokeListMethod<dynamic>(
      'scanBarcodeFromFile',
      {'path': filePath},
    );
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
    final res = await _mlKit.invokeListMethod<dynamic>(
      'extractEntities',
      {'text': text},
    );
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
    return _mlKit.invokeMethod<Uint8List>(
      'generateQrPng',
      {'content': content, 'size': size},
    );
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
    final res = await _voice.invokeMethod<String>(
      'listenOnce',
      {
        'locale': locale,
        'allowedLocales': ?allowedLocales,
      },
    );
    return res?.trim() ?? '';
  }

  /// Identifies the BCP-47 language code of [text] locally via ML Kit Language ID.
  Future<String> identifyLanguage(String text) async {
    if (!Platform.isAndroid || text.trim().isEmpty) return 'und';
    final res = await _voice.invokeMethod<String>(
      'identifyLanguage',
      {'text': text},
    );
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
    await _voice.invokeMethod<void>(
      'speak',
      {
        'text': text,
        'locale': locale,
        'waitForCompletion': waitForCompletion,
      },
    );
  }

  Future<void> stopSpeaking() async {
    if (!Platform.isAndroid) return;
    await _voice.invokeMethod<void>('stopSpeaking');
  }

  /// Resolves current GPS / Network coordinates via Android LocationManager.
  Future<({double lat, double lng, double accuracy})> getLocation() async {
    if (!Platform.isAndroid) {
      throw UnsupportedError('Location is only available on Android');
    }
    final res = await _voice.invokeMapMethod<String, dynamic>('getLocation');
    if (res == null) throw Exception('Location unavailable');
    return (
      lat: (res['lat'] as num).toDouble(),
      lng: (res['lng'] as num).toDouble(),
      accuracy: (res['accuracy'] as num?)?.toDouble() ?? 0.0,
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
      _ => 'en-US',
    };
  }
}
