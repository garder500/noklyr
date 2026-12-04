import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:noklyr/data/services/agent_client_service.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

AgentEndpoint _ep(AgentBackendKind kind) => AgentEndpoint(
      id: 'e1',
      label: 'Test',
      baseUrl: 'https://api.example.com',
      kind: kind,
      model: 'm',
      createdAt: DateTime(2026),
    );

void main() {
  test('OpenAI-compatible endpoint: system prompt sent, text collected', () async {
    Map<String, dynamic>? sent;
    final client = MockClient.streaming((req, body) async {
      sent = jsonDecode(await body.bytesToString()) as Map<String, dynamic>;
      const sse = 'data: {"choices":[{"delta":{"content":"Bon"}}]}\n\n'
          'data: {"choices":[{"delta":{"content":"jour"}}]}\n\n'
          'data: [DONE]\n\n';
      return http.StreamedResponse(Stream.value(utf8.encode(sse)), 200);
    });
    final svc = AgentClientService(httpClient: client);
    final out = await svc.completeOnce(
      endpoint: _ep(AgentBackendKind.openAiCompatible),
      system: 'You translate.',
      user: 'Hello',
    );
    expect(out, 'Bonjour');
    final msgs = sent!['messages'] as List;
    expect(msgs.first['role'], 'system');
    expect(msgs.first['content'], 'You translate.');
    expect(msgs.last['content'], 'Hello');
  });

  test('gateway endpoints are rejected', () async {
    final svc = AgentClientService(httpClient: MockClient((_) async => http.Response('', 500)));
    expect(
      () => svc.completeOnce(
        endpoint: _ep(AgentBackendKind.remoteGateway),
        system: 's',
        user: 'u',
      ),
      throwsUnsupportedError,
    );
  });
}
