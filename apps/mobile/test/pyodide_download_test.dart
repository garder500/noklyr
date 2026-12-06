import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:noklyr/data/sandbox/sandbox_runtime_manager.dart';

/// Client HTTP scripté : permet de reproduire exactement ce que fait jsDelivr
/// (corps compressé + `content-length` = taille COMPRESSÉE) ou une coupure.
class _ScriptedClient extends http.BaseClient {
  _ScriptedClient(this.handler);

  final http.StreamedResponse Function(http.BaseRequest request) handler;
  final List<Map<String, String>> seenHeaders = [];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    seenHeaders.add(Map<String, String>.from(request.headers));
    return handler(request);
  }
}

Map<String, List<int>> _payloads() => {
  'pyodide.js': utf8.encode('var loadPyodide = () => {};\n'),
  'pyodide.asm.js': utf8.encode('// asm glue\n'),
  'pyodide.asm.wasm': <int>[0x00, 0x61, 0x73, 0x6d, 0x01, 0x00, 0x00, 0x00, 0x11, 0x22],
  'python_stdlib.zip': <int>[0x50, 0x4b, 0x03, 0x04, 0x99, 0x88],
  'pyodide-lock.json': utf8.encode('{"package":{"version":"0.26.4"}}'),
};

void main() {
  late Directory root;

  setUp(() {
    root = Directory.systemTemp.createTempSync('noklyr_pyodide');
  });

  tearDown(() {
    if (root.existsSync()) root.deleteSync(recursive: true);
  });

  test('un corps compressé dont content-length décrit la version compressée '
      'n’est PAS traité comme incomplet', () async {
    final payloads = _payloads();
    final client = _ScriptedClient((request) {
      final name = request.url.pathSegments.last;
      final bytes = payloads[name]!;
      // jsDelivr : 40 % de la taille en clair, en-tête de compression présent.
      return http.StreamedResponse(
        Stream<List<int>>.fromIterable([bytes]),
        200,
        contentLength: (bytes.length * 0.4).round(),
        headers: {'content-encoding': 'gzip'},
      );
    });
    final manager = SandboxRuntimeManager(
      runtimesRoot: root,
      httpClient: client,
      baseCdnUrl: 'https://cdn.example/pyodide/',
    );

    final status = await manager.downloadPyodide();

    expect(status.pyodideInstalled, isTrue);
    expect(
      File('${root.path}/pyodide-0.26.4/pyodide.asm.wasm').readAsBytesSync(),
      payloads['pyodide.asm.wasm'],
    );
    expect(
      await manager.isPyodideInstalled(),
      isTrue,
      reason: 'le manifeste doit valider les fichiers écrits',
    );
  });

  test('la requête demande un corps non compressé', () async {
    final payloads = _payloads();
    final client = _ScriptedClient(
      (request) => http.StreamedResponse(
        Stream<List<int>>.fromIterable([payloads[request.url.pathSegments.last]!]),
        200,
        contentLength: payloads[request.url.pathSegments.last]!.length,
        headers: const {},
      ),
    );
    final manager = SandboxRuntimeManager(
      runtimesRoot: root,
      httpClient: client,
      baseCdnUrl: 'https://cdn.example/pyodide/',
    );

    await manager.downloadPyodide();

    expect(client.seenHeaders, isNotEmpty);
    for (final headers in client.seenHeaders) {
      final entry = headers.entries.firstWhere(
        (e) => e.key.toLowerCase() == 'accept-encoding',
        orElse: () => const MapEntry('accept-encoding', ''),
      );
      expect(entry.value, 'identity', reason: 'en-têtes vus : $headers');
    }
  });

  test('un transfert réellement tronqué échoue toujours', () async {
    final payloads = _payloads();
    final client = _ScriptedClient((request) {
      final bytes = payloads[request.url.pathSegments.last]!;
      final truncated = bytes.sublist(0, bytes.length ~/ 2);
      return http.StreamedResponse(
        Stream<List<int>>.fromIterable([truncated]),
        200,
        contentLength: bytes.length,
        headers: const {},
      );
    });
    final manager = SandboxRuntimeManager(
      runtimesRoot: root,
      httpClient: client,
      baseCdnUrl: 'https://cdn.example/pyodide/',
    );

    await expectLater(
      manager.downloadPyodide(),
      throwsA(
        isA<HttpException>().having(
          (e) => e.message,
          'message',
          contains('incomplet'),
        ),
      ),
    );
    expect(await manager.isPyodideInstalled(), isFalse);
  });
}