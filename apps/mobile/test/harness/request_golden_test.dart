// Golden requests: the wire format sent to providers for a legacy-style
// history must not change while the harness is refactored.
// Regenerate (only on purpose): UPDATE_GOLDENS=1 flutter test test/harness/request_golden_test.dart
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:noklyr/data/services/agent_client_service.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

final _t = DateTime.utc(2026, 12, 4);

AgentMessage _m(String id, AgentMessageRole role, String content,
        {String? callId, String? name, String? input, String? output}) =>
    AgentMessage(
      id: id,
      endpointId: 'ep',
      conversationId: 'c1',
      role: role,
      content: content,
      toolCallId: callId,
      toolName: name,
      toolInput: input,
      toolOutput: output,
      createdAt: _t,
    );

final legacyHistory = [
  _m('m1', AgentMessageRole.user, 'Status of my nodes?'),
  _m('m2', AgentMessageRole.assistant, 'Let me check.'),
  _m('m3', AgentMessageRole.tool, 'noklyr_list_nodes',
      callId: 'call_1',
      name: 'noklyr_list_nodes',
      input: '{"verbose":true}',
      output: '{"nodes":[{"id":"n1","status":"up","cpu":12.5},{"id":"n2","status":"down","error":null}],"empty":[]}'),
  _m('m4', AgentMessageRole.approval, 'noklyr_ssh_exec', callId: 'call_2', name: 'noklyr_ssh_exec'),
  _m('m5', AgentMessageRole.assistant, 'Node n2 is down.'),
  _m('m6', AgentMessageRole.user, 'Restart it'),
];

const tools = [
  HarnessToolDefinition(
    name: 'noklyr_list_nodes',
    description: 'List nodes',
    inputSchema: {'type': 'object', 'properties': <String, dynamic>{}},
    source: HarnessToolSource.localSsh,
  ),
];

AgentEndpoint _ep(AgentBackendKind kind, {String model = 'm', String base = 'https://api.example.com'}) =>
    AgentEndpoint(
      id: 'ep',
      label: 'T',
      baseUrl: base,
      kind: kind,
      model: model,
      systemPrompt: 'Be concise.',
      createdAt: _t,
    );

Future<String> _captureOpenAi(AgentEndpoint ep) async {
  String? body;
  final client = MockClient.streaming((req, b) async {
    body = await b.bytesToString();
    return http.StreamedResponse(Stream.value(utf8.encode('data: [DONE]\n\n')), 200);
  });
  await AgentClientService(httpClient: client)
      .streamOpenAiCompatible(endpoint: ep, history: legacyHistory, tools: tools)
      .drain<void>();
  return const JsonEncoder.withIndent('  ').convert(jsonDecode(body!));
}

void _golden(String name, String actual) {
  final f = File('test/harness/goldens/$name');
  if (Platform.environment['UPDATE_GOLDENS'] == '1' || !f.existsSync()) {
    f.writeAsStringSync(actual);
    return;
  }
  expect(actual, f.readAsStringSync(), reason: 'golden $name changed');
}

void main() {
  test('OpenAI-compatible request (legacy history)', () async {
    _golden('openai_legacy.json', await _captureOpenAi(_ep(AgentBackendKind.openAiCompatible)));
  });

  test('DeepSeek request replays empty reasoning_content (legacy history)', () async {
    _golden('deepseek_legacy.json',
        await _captureOpenAi(_ep(AgentBackendKind.openAiCompatible, model: 'deepseek-chat')));
  });

  test('Anthropic request (legacy history)', () {
    final body = AgentClientService.buildAnthropicRequestBody(
      endpoint: _ep(AgentBackendKind.anthropic, model: 'claude-x'),
      history: legacyHistory,
      tools: tools,
    );
    _golden('anthropic_legacy.json', const JsonEncoder.withIndent('  ').convert(body));
  });

  for (final (name, base) in [
    ('local_litertlm.txt', '/models/gemma-4-E2B-it.litertlm'),
    ('local_gemma.txt', '/models/gemma-3-1b-it-int4.task'),
    ('local_qwen.txt', '/models/Qwen2.5-1.5B-Instruct_q8.task'),
  ]) {
    test('on-device prompt $name', () {
      final prompt = AgentClientService.buildLocalPrompt(
        endpoint: AgentEndpoint(
          id: 'ep',
          label: 'L',
          baseUrl: base,
          kind: AgentBackendKind.localOnDevice,
          createdAt: _t,
        ),
        history: legacyHistory.take(3).toList(),
        tools: tools,
        digests: const {'m3': 'nodes: n1 up, n2 down'},
      );
      _golden(name, prompt);
    });
  }
}
