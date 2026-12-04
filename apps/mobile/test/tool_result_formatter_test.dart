import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:noklyr/data/services/tool_result_formatter.dart';

void main() {
  test('unwraps MCP envelope and formats nested JSON', () {
    final inner = {
      'environment': 'staging',
      'version': 'dev',
      'writes_need_confirmation': true,
      'tools': ['todo_list', 'tier_archive', 'system_info'],
      'bots': [
        {'id': 'b1', 'name': 'Alpha', 'status': 'running'},
        {'id': 'b2', 'name': 'Beta', 'status': 'stopped', 'error': null},
      ],
      'empty': [],
    };
    final raw = jsonEncode({
      'content': [
        {'type': 'text', 'text': jsonEncode(inner)},
      ],
    });
    final out = ToolResultFormatter.format(raw);
    expect(out, contains('environment: staging'));
    expect(out, contains('tools: todo_list, tier_archive, system_info'));
    expect(out, contains('- id=b1, name=Alpha, status=running'));
    expect(out, contains('empty: [] (empty, 0 items)'));
    expect(out, isNot(contains('null')));
    expect(out.length, lessThan(raw.length));
  });

  test('empty list stays visible (no hallucinated count)', () {
    final out = ToolResultFormatter.format(jsonEncode({
      'environment': 'production',
      'result': {'nodes': []},
    }));
    expect(out, contains('nodes=[] (empty, 0 items)'));
  });

  test('non-JSON passes through', () {
    expect(ToolResultFormatter.format('hello'), 'hello');
  });
}
