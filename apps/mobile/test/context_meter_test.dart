import 'package:flutter_test/flutter_test.dart';
import 'package:noklyr/data/services/agent_client_service.dart';
import 'package:noklyr/domain/context_meter.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

void main() {
  AgentEndpoint makeEndpoint({
    AgentBackendKind kind = AgentBackendKind.openAiCompatible,
    String? model = 'deepseek-chat',
    int? contextWindow,
  }) {
    return AgentEndpoint(
      id: 'ep-1',
      label: 'Test',
      baseUrl: 'https://api.example.com/v1',
      kind: kind,
      model: model,
      contextWindow: contextWindow,
      createdAt: DateTime(2026),
    );
  }

  group('ContextMeter', () {
    test('windowFor defaults deepseek models to 1M and honors overrides', () {
      expect(
        ContextMeter.windowFor(makeEndpoint(model: 'deepseek-chat')),
        1000000,
      );
      expect(
        ContextMeter.windowFor(makeEndpoint(model: 'deepseek-reasoner')),
        1000000,
      );
      expect(
        ContextMeter.windowFor(
          makeEndpoint(model: 'deepseek-chat', contextWindow: 2000000),
        ),
        2000000,
      );
      expect(
        ContextMeter.windowFor(
          makeEndpoint(
            kind: AgentBackendKind.localOnDevice,
            model: 'gemma-3n',
          ),
        ),
        2048,
      );
    });

    test('defaultWindowFor ignores manual override', () {
      final ep = makeEndpoint(model: 'deepseek-chat', contextWindow: 64000);
      expect(ContextMeter.windowFor(ep), 64000);
      expect(ContextMeter.defaultWindowFor(ep), 1000000);
    });

    test('short formats tokens below 1k, k, and M cleanly', () {
      expect(ContextMeter.short(784), '784');
      expect(ContextMeter.short(4000), '4.0k');
      expect(ContextMeter.short(128000), '128k');
      expect(ContextMeter.short(1000000), '1M');
      expect(ContextMeter.short(1048576), '1M');
      expect(ContextMeter.short(1500000), '1.5M');
      expect(ContextMeter.short(2000000), '2M');
    });
  });

  group('AgentClientService.parseModelsInfoResponse', () {
    test('extracts context window metadata across provider schemas', () {
      const payload = '''
{
  "data": [
    {"id": "z-plain"},
    {"id": "a-ctx-len", "context_length": 1000000},
    {"id": "b-ctx-win", "context_window": 256000},
    {"id": "c-vllm", "max_model_len": 131072},
    {"id": "d-anthropic", "max_input_tokens": 200000},
    {"id": "e-openrouter", "top_provider": {"context_length": 1048576}},
    {"id": "f-limits", "limits": {"context": 512000}},
    {"id": "tiny-ignored", "context_length": 128}
  ]
}
''';
      final infos = AgentClientService.parseModelsInfoResponse(payload);
      final byId = {for (final m in infos) m.id: m.contextWindow};

      expect(infos.map((m) => m.id).toList(), [
        'a-ctx-len',
        'b-ctx-win',
        'c-vllm',
        'd-anthropic',
        'e-openrouter',
        'f-limits',
        'tiny-ignored',
        'z-plain',
      ]);
      expect(byId['a-ctx-len'], 1000000);
      expect(byId['b-ctx-win'], 256000);
      expect(byId['c-vllm'], 131072);
      expect(byId['d-anthropic'], 200000);
      expect(byId['e-openrouter'], 1048576);
      expect(byId['f-limits'], 512000);
      expect(byId['tiny-ignored'], isNull);
      expect(byId['z-plain'], isNull);

      expect(
        AgentClientService.parseModelsListResponse(payload),
        infos.map((m) => m.id).toList(),
      );
    });
  });
}
