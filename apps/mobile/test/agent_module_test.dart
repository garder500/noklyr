import 'package:flutter_test/flutter_test.dart';
import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/services/agent_client_service.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

void main() {
  group('AgentClientService.parseOpenAiSseLine', () {
    test('parses text delta and [DONE]', () {
      final delta = AgentClientService.parseOpenAiSseLine(
        'data: {"choices":[{"delta":{"content":"Hello "}}]}',
      );
      expect(delta, isA<AgentTextDeltaEvent>());
      expect((delta! as AgentTextDeltaEvent).delta, 'Hello ');

      final done = AgentClientService.parseOpenAiSseLine('data: [DONE]');
      expect(done, isA<AgentDoneEvent>());
    });

    test('parses OpenAI streamed tool_calls', () {
      final ev = AgentClientService.parseOpenAiSseLine(
        'data: {"choices":[{"delta":{"tool_calls":[{"function":{"name":"ssh.exec","arguments":"{\\"cmd\\":\\"df -h\\"}"}}]}}]}',
      );
      expect(ev, isA<AgentToolCallEvent>());
      final tc = ev! as AgentToolCallEvent;
      expect(tc.name, 'ssh.exec');
      expect(tc.input, contains('df -h'));
    });
  });

  group('AgentClientService.parseGatewayEvent', () {
    test('parses text_delta, tool_call, tool_result, approval_request & done',
        () {
      final text = AgentClientService.parseGatewayEvent(
        '{"type":"text_delta","delta":"Checking disk..."}',
      );
      expect((text! as AgentTextDeltaEvent).delta, 'Checking disk...');

      final tool = AgentClientService.parseGatewayEvent(
        '{"type":"tool_call","tool":"ssh.exec_readonly","target":"vps-prod","command":"df -h /"}',
      );
      expect(tool, isA<AgentToolCallEvent>());
      expect((tool! as AgentToolCallEvent).target, 'vps-prod');

      final result = AgentClientService.parseGatewayEvent(
        '{"type":"tool_result","tool":"ssh.exec_readonly","output":"84% /"}',
      );
      expect((result! as AgentToolResultEvent).output, '84% /');

      final approval = AgentClientService.parseGatewayEvent(
        '{"type":"approval_request","id":"apr-1","tool":"ssh.exec","target":"vps-prod","command":"journalctl --vacuum-time=7d"}',
      );
      expect(approval, isA<AgentApprovalRequestEvent>());
      final a = approval! as AgentApprovalRequestEvent;
      expect(a.approvalId, 'apr-1');
      expect(a.toolName, 'ssh.exec');
      expect(a.input, 'journalctl --vacuum-time=7d');

      expect(
        AgentClientService.parseGatewayEvent('{"type":"done"}'),
        isA<AgentDoneEvent>(),
      );
    });
  });

  group('AgentRepository (Drift in-memory)', () {
    late NoklyrDatabase db;
    late AgentRepository repo;

    setUp(() {
      db = NoklyrDatabase.memory();
      repo = AgentRepository(database: db);
    });

    tearDown(() async {
      await db.close();
    });

    test('persists endpoints, chat history, approvals, and clearChat',
        () async {
      final ep = await repo.createEndpoint(
        label: 'ZeroClaw · VPS',
        baseUrl: 'ws://100.64.0.12:8788/ws',
        kind: AgentBackendKind.remoteGateway,
      );

      expect((await repo.listEndpoints()).length, 1);

      await repo.saveMessage(
        endpointId: ep.id,
        role: AgentMessageRole.user,
        content: 'Check disk',
      );

      final approval = await repo.saveMessage(
        endpointId: ep.id,
        role: AgentMessageRole.approval,
        content: 'ssh.exec',
        toolName: 'ssh.exec',
        toolTarget: 'vps-prod',
        toolInput: 'journalctl --vacuum-time=7d',
        approvalId: 'apr-1',
        approvalStatus: ApprovalStatus.pending,
      );

      await repo.updateMessage(
        approval.copyWith(approvalStatus: ApprovalStatus.approved),
      );

      final msgs = await repo.listMessages(ep.id);
      expect(msgs.length, 2);
      expect(msgs.last.approvalStatus, ApprovalStatus.approved);

      await repo.clearMessages(ep.id);
      expect(await repo.listMessages(ep.id), isEmpty);
    });
  });
}
