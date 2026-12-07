import 'package:flutter_test/flutter_test.dart';
import 'package:noklyr/data/tools/tool_access.dart';
import 'package:noklyr/data/tools/tool_rules.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

HarnessToolDefinition _tool(
  String name, {
  HarnessToolSource source = HarnessToolSource.localVfs,
  String? serverId,
}) {
  return HarnessToolDefinition(
    name: name,
    description: 'test',
    inputSchema: const <String, dynamic>{},
    source: source,
    mcpServerId: serverId,
  );
}

HarnessToolDefinition _mcp(String name, {String serverId = 'srv'}) {
  return _tool(
    name,
    source: HarnessToolSource.externalMcp,
    serverId: serverId,
  );
}

void main() {
  group('Catégories natives', () {
    test('les sept outils fs_* sont classés correctement', () {
      const expected = <String, ToolAccessCategory>{
        'fs_ls': ToolAccessCategory.read,
        'fs_glob': ToolAccessCategory.read,
        'fs_read': ToolAccessCategory.read,
        'fs_grep': ToolAccessCategory.read,
        'fs_write': ToolAccessCategory.write,
        'fs_edit': ToolAccessCategory.write,
        'fs_delete': ToolAccessCategory.write,
      };
      for (final entry in expected.entries) {
        expect(
          classifyTool(_tool(entry.key)),
          entry.value,
          reason: entry.key,
        );
      }
    });

    test('ssh, listes, mémoire et API sont classés correctement', () {
      expect(
        classifyTool(_tool('noklyr_ssh_exec')),
        ToolAccessCategory.exec,
      );
      expect(
        classifyTool(_tool('noklyr_ssh_exec_readonly')),
        ToolAccessCategory.read,
      );
      expect(
        classifyTool(_tool('noklyr_list_nodes')),
        ToolAccessCategory.read,
      );
      expect(
        classifyTool(_tool('noklyr_memory_set')),
        ToolAccessCategory.write,
      );
      expect(
        classifyTool(_tool('noklyr_business_api_fetch')),
        ToolAccessCategory.exec,
      );
      expect(
        classifyTool(_tool('execute_code')),
        ToolAccessCategory.exec,
      );
      expect(
        classifyTool(_tool('device_audit_overview')),
        ToolAccessCategory.read,
      );
      expect(
        classifyTool(_tool('device_set_alarm')),
        ToolAccessCategory.exec,
      );
      expect(
        classifyTool(_tool('web_search')),
        ToolAccessCategory.read,
      );
      expect(
        classifyTool(_tool('web_scrape')),
        ToolAccessCategory.read,
      );
    });

    test('un outil natif inconnu tombe dans exec', () {
      expect(
        classifyTool(_tool('noklyr_unknown_tool')),
        ToolAccessCategory.exec,
      );
    });

    test('libellés et descriptions sont en français', () {
      expect(ToolAccessCategory.read.label, 'Lecture');
      expect(ToolAccessCategory.write.label, 'Écriture');
      expect(ToolAccessCategory.exec.label, 'Exécution');
      expect(ToolAccessCategory.read.description, isNotEmpty);
      expect(categorySummary([_tool('fs_read'), _tool('fs_write')]),
          'Lecture 1 · Écriture 1 · Exécution 0');
    });
  });

  group('Catégories MCP', () {
    test('un outil MCP est write par défaut, même list_*', () {
      expect(
        classifyTool(_mcp('mcp__github__create_issue')),
        ToolAccessCategory.write,
      );
      expect(
        classifyTool(_mcp('mcp__x__list_things')),
        ToolAccessCategory.write,
      );
      expect(
        classifyTool(_mcp('mcp__x__get_thing')),
        ToolAccessCategory.write,
      );
    });

    test('un nom mcp__* est traité comme MCP même sans source externe', () {
      expect(
        classifyTool(_tool('mcp__github__list_issues')),
        ToolAccessCategory.write,
      );
    });

    test('une règle outil force la lecture', () {
      final rules = [
        ToolRule(
          id: 'r-tool',
          match: RuleMatch.tool,
          pattern: 'mcp__github__create_issue',
          category: ToolAccessCategory.read,
        ),
      ];
      expect(
        classifyTool(_mcp('mcp__github__create_issue'), rules: rules),
        ToolAccessCategory.read,
      );
      expect(
        classifyTool(_mcp('mcp__github__delete_issue'), rules: rules),
        ToolAccessCategory.write,
      );
    });

    test('une règle préfixe force la lecture', () {
      final rules = [
        ToolRule(
          id: 'r-prefix',
          match: RuleMatch.prefix,
          pattern: 'mcp__x__',
          category: ToolAccessCategory.read,
        ),
      ];
      expect(
        classifyTool(_mcp('mcp__x__list_things'), rules: rules),
        ToolAccessCategory.read,
      );
      expect(
        classifyTool(_mcp('mcp__y__list_things'), rules: rules),
        ToolAccessCategory.write,
      );
    });

    test('une règle serveur force la lecture', () {
      final rules = [
        ToolRule(
          id: 'r-server',
          match: RuleMatch.server,
          pattern: 'srv',
          category: ToolAccessCategory.read,
        ),
      ];
      expect(
        classifyTool(_mcp('mcp__whatever__do_it'), rules: rules),
        ToolAccessCategory.read,
      );
      expect(
        classifyTool(
          _mcp('mcp__whatever__do_it', serverId: 'other'),
          rules: rules,
        ),
        ToolAccessCategory.write,
      );
    });
  });

  group('ToolRuleSet', () {
    test('résolution : outil > serveur > préfixe', () {
      const rules = ToolRuleSet([
        ToolRule(
          id: 'p',
          match: RuleMatch.prefix,
          pattern: 'mcp__gh__',
          policy: ToolPolicy.deny,
        ),
        ToolRule(
          id: 's',
          match: RuleMatch.server,
          pattern: 'srv',
          policy: ToolPolicy.confirm,
        ),
        ToolRule(
          id: 't',
          match: RuleMatch.tool,
          pattern: 'mcp__gh__create_issue',
          policy: ToolPolicy.auto,
        ),
      ]);
      expect(
        rules.resolve(
          toolName: 'mcp__gh__create_issue',
          serverId: 'srv',
          projectId: null,
        )?.policy,
        ToolPolicy.auto,
      );
      expect(
        rules.resolve(
          toolName: 'mcp__gh__other',
          serverId: 'srv',
          projectId: null,
        )?.policy,
        ToolPolicy.confirm,
      );
      expect(
        rules.resolve(
          toolName: 'mcp__gh__other',
          serverId: 'autre',
          projectId: null,
        )?.policy,
        ToolPolicy.deny,
      );
    });

    test('les règles de projet priment sur les règles globales', () {
      const rules = [
        ToolRule(
          id: 'global-tool',
          match: RuleMatch.tool,
          pattern: 'mcp__gh__create_issue',
          policy: ToolPolicy.deny,
        ),
        ToolRule(
          id: 'project-prefix',
          scope: RuleScope.project,
          projectId: 'p1',
          match: RuleMatch.prefix,
          pattern: 'mcp__gh__',
          policy: ToolPolicy.auto,
        ),
      ];
      expect(
        const ToolRuleSet(rules).policyFor(
          toolName: 'mcp__gh__create_issue',
          serverId: 'srv',
          projectId: 'p1',
        ),
        ToolPolicy.auto,
      );
      expect(
        const ToolRuleSet(rules).policyFor(
          toolName: 'mcp__gh__create_issue',
          serverId: 'srv',
          projectId: 'p2',
        ),
        ToolPolicy.deny,
      );
    });

    test('une règle de catégorie fixe la politique de la catégorie', () {
      final rule = ToolRule.alwaysAllowCategory(ToolAccessCategory.write);
      expect(rule.scope, RuleScope.global);
      expect(rule.match, RuleMatch.category);
      expect(rule.pattern, 'write');
      expect(rule.policy, ToolPolicy.auto);
      expect(
        ToolRuleSet([rule]).policyFor(
          toolName: 'mcp__x__delete_thing',
          serverId: 'srv',
          projectId: null,
          category: ToolAccessCategory.write,
        ),
        ToolPolicy.auto,
      );
      expect(
        ToolRuleSet([rule]).policyFor(
          toolName: 'mcp__x__delete_thing',
          serverId: 'srv',
          projectId: null,
          category: ToolAccessCategory.exec,
        ),
        isNull,
      );
    });

    test('les règles JSON font un aller-retour', () {
      final rule = ToolRule(
        id: 'r1',
        scope: RuleScope.project,
        projectId: 'p1',
        match: RuleMatch.prefix,
        pattern: 'mcp__gh__',
        category: ToolAccessCategory.read,
        policy: ToolPolicy.auto,
      );
      final decoded = ToolRule.fromJson(rule.toJson());
      expect(decoded.id, 'r1');
      expect(decoded.scope, RuleScope.project);
      expect(decoded.projectId, 'p1');
      expect(decoded.match, RuleMatch.prefix);
      expect(decoded.pattern, 'mcp__gh__');
      expect(decoded.category, ToolAccessCategory.read);
      expect(decoded.policy, ToolPolicy.auto);
    });

    test('McpNameParser gère les préfixes à underscore', () {
      final parsed = McpNameParser.parse('mcp__my_server__list_things');
      expect(parsed?.server, 'my_server');
      expect(parsed?.tool, 'list_things');
      expect(McpNameParser.parse('fs_read'), isNull);
      expect(McpNameParser.parse('mcp__broken'), isNull);
      expect(McpNameParser.parse('mcp____x'), isNull);
    });
  });

  group('Mode research', () {
    test('refuse write et exec', () {
      expect(isResearchAllowed(_tool('fs_write'), const []), isFalse);
      expect(isResearchAllowed(_tool('noklyr_ssh_exec'), const []), isFalse);
      expect(
        isResearchAllowed(_mcp('mcp__x__list_things'), const []),
        isFalse,
      );
    });

    test('accepte une lecture en auto par défaut', () {
      expect(isResearchAllowed(_tool('fs_read'), const []), isTrue);
      expect(isResearchAllowed(_tool('noklyr_list_nodes'), const []), isTrue);
    });

    test('refuse une lecture en confirm ou deny', () {
      final confirm = [
        ToolRule(
          id: 'confirm-read',
          match: RuleMatch.tool,
          pattern: 'fs_read',
          policy: ToolPolicy.confirm,
        ),
      ];
      expect(isResearchAllowed(_tool('fs_read'), confirm), isFalse);
      final deny = [
        ToolRule(
          id: 'deny-read',
          match: RuleMatch.prefix,
          pattern: 'fs_',
          policy: ToolPolicy.deny,
        ),
      ];
      expect(isResearchAllowed(_tool('fs_read'), deny), isFalse);
    });

    test('accepte une lecture reclassée explicitement', () {
      final rules = [
        ToolRule(
          id: 'mcp-read',
          match: RuleMatch.tool,
          pattern: 'mcp__x__list_things',
          category: ToolAccessCategory.read,
          policy: ToolPolicy.auto,
        ),
      ];
      expect(
        isResearchAllowed(_mcp('mcp__x__list_things'), rules),
        isTrue,
      );
    });
  });
}
