import 'package:flutter_test/flutter_test.dart';
import 'package:noklyr/data/services/tool_router.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

HarnessToolDefinition _t(String n, String d) => HarnessToolDefinition(
      name: n,
      description: d,
      inputSchema: const {'type': 'object', 'properties': {}},
      source: HarnessToolSource.localMemory,
    );

void main() {
  final tools = [
    _t('ssh_exec', 'Run a shell command on an SSH node'),
    _t('s3_list', 'List objects in an S3 bucket'),
    _t('web_search', 'Search the web'),
    _t('reminder_create', 'Schedule a reminder'),
  ];
  test('ranks best tool first', () {
    expect(ToolRouter.rank('ssh disk space', tools).first.name, 'ssh_exec');
    expect(ToolRouter.rank('remind me tomorrow', tools).first.name,
        'reminder_create');
    expect(ToolRouter.rank('zzz', tools), isEmpty);
  });
  test('parseArgs extracts JSON', () {
    expect(ToolRouter.parseArgs('ok {"a":1} bye'), {'a': 1});
    expect(ToolRouter.parseArgs('nope'), isEmpty);
  });
}
