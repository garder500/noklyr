import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

void main() {
  test('v12 -> v13 adds stepId / reasoningJson / contextWindow, keeps data', () async {
    final dir = Directory.systemTemp.createTempSync('noklyr_mig');
    final file = File('${dir.path}/db.sqlite');

    // 1) Create a DB, then turn it back into a v12 schema with data.
    var db = NoklyrDatabase(NativeDatabase(file));
    var repo = AgentRepository(database: db);
    final ep = await repo.createEndpoint(
      label: 'E', baseUrl: 'https://x', kind: AgentBackendKind.openAiCompatible);
    final conv = await repo.createConversation(endpointId: ep.id, title: 't');
    await repo.saveMessage(
        endpointId: ep.id, conversationId: conv.id,
        role: AgentMessageRole.user, content: 'hello');
    await db.customStatement('ALTER TABLE agent_messages_table DROP COLUMN step_id');
    await db.customStatement('ALTER TABLE agent_messages_table DROP COLUMN reasoning_json');
    await db.customStatement('ALTER TABLE agent_endpoints_table DROP COLUMN context_window');
    await db.customStatement('PRAGMA user_version = 12');
    await db.close();

    // 2) Reopen: onUpgrade(12 -> 13) must add the columns.
    db = NoklyrDatabase(NativeDatabase(file));
    repo = AgentRepository(database: db);
    final msgs = await repo.listMessages(conv.id);
    expect(msgs.single.content, 'hello');
    expect(msgs.single.stepId, isNull);
    final saved = await repo.saveMessage(
        endpointId: ep.id, conversationId: conv.id,
        role: AgentMessageRole.tool, content: 't', stepId: 's1',
        reasoningJson: '{"field":"reasoning_content","text":"r"}');
    final back = (await repo.listMessages(conv.id)).last;
    expect(back.id, saved.id);
    expect(back.stepId, 's1');
    expect(back.reasoningJson, contains('reasoning_content'));
    final e2 = (await repo.listEndpoints()).single;
    expect(e2.contextWindow, isNull);
    await repo.updateEndpoint(e2.copyWith(contextWindow: 64000));
    expect((await repo.listEndpoints()).single.contextWindow, 64000);
    await db.close();
    dir.deleteSync(recursive: true);
  });

  test('messages saved in the same second keep insertion order', () async {
    final db = NoklyrDatabase.memory();
    final repo = AgentRepository(database: db);
    final ep = await repo.createEndpoint(
      label: 'E', baseUrl: 'https://x', kind: AgentBackendKind.openAiCompatible);
    final conv = await repo.createConversation(endpointId: ep.id, title: 't');
    final ids = <String>[];
    for (var i = 0; i < 20; i++) {
      ids.add((await repo.saveMessage(
              endpointId: ep.id, conversationId: conv.id,
              role: AgentMessageRole.tool, content: '$i'))
          .id);
    }
    expect((await repo.listMessages(conv.id)).map((m) => m.id).toList(), ids);
    await db.close();
  });

  test('unknown role names fall back to assistant (older builds, compaction)', () {
    expect(AgentMessageRole.fromName('compaction'), AgentMessageRole.compaction);
    expect(AgentMessageRole.fromName('future_role'), AgentMessageRole.assistant);
  });
}
