import 'package:flutter_test/flutter_test.dart';
import 'package:noklyr/data/services/agent_client_service.dart';

void main() {
  group('AgentClientService.mergeExtraHeaders', () {
    test('adds gateway headers (cf-aig-authorization, OpenRouter metadata)',
        () {
      final merged = AgentClientService.mergeExtraHeaders(
        const {'Content-Type': 'application/json', 'Accept': 'text/event-stream'},
        const {
          'cf-aig-authorization': 'Bearer cf-token',
          'HTTP-Referer': 'https://noklyr.local',
          'X-Title': 'Noklyr',
        },
      );

      expect(merged['cf-aig-authorization'], 'Bearer cf-token');
      expect(merged['HTTP-Referer'], 'https://noklyr.local');
      expect(merged['X-Title'], 'Noklyr');
      expect(merged['Content-Type'], 'application/json');
    });

    test('never lets extra headers override the transport ones', () {
      final merged = AgentClientService.mergeExtraHeaders(
        const {'Content-Type': 'application/json', 'anthropic-version': '2023-06-01'},
        const {
          'content-type': 'text/plain',
          'ANTHROPIC-VERSION': '1999-01-01',
          'accept': 'application/xml',
        },
      );

      expect(merged['Content-Type'], 'application/json');
      expect(merged['anthropic-version'], '2023-06-01');
      expect(merged.containsKey('content-type'), isFalse);
    });

    test('drops blank names and values instead of sending empty headers', () {
      final merged = AgentClientService.mergeExtraHeaders(
        const {},
        const {'cf-aig-authorization': '   ', '': 'x', 'X-Title': '  '},
      );

      expect(merged, isEmpty);
    });

    test('trims values so a pasted token never carries a stray newline', () {
      final merged = AgentClientService.mergeExtraHeaders(
        const {},
        const {'cf-aig-authorization': '  Bearer abc\n'},
      );

      expect(merged['cf-aig-authorization'], 'Bearer abc');
    });
  });
}
