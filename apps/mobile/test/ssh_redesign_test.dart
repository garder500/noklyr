import 'package:dartssh2/dartssh2.dart';
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/repositories/nodes_repository.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/data/services/ssh_key_generator.dart';
import 'package:noklyr/data/services/ssh_service.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/features/nodes/view_models/nodes_view_model.dart';
import 'package:noklyr/ui/features/nodes/views/add_node_view.dart';

class _FakeSshService extends SshService {
  _FakeSshService();

  int calls = 0;

  @override
  Future<SshConnectionDiagnosticResult> testConnection(
    SshNode node, {
    SshKeyRecord? key,
    String? trustFingerprint,
    SshNode? jumpNode,
    SshKeyRecord? jumpKey,
    String? jumpTrustFingerprint,
    Duration timeout = const Duration(seconds: 6),
  }) async {
    calls++;
    if (trustFingerprint == null || trustFingerprint.isEmpty) {
      return SshConnectionDiagnosticResult(
        ok: false,
        isPrivateNetwork: SshService.isPrivateOrOverlayHost(node.host),
        observedTargetFingerprint: 'SHA256:FakeTargetFp123',
        pendingTofuTarget: HostKeyFirstSeenException(
          host: node.host,
          keyType: 'ssh-ed25519',
          fingerprint: 'SHA256:FakeTargetFp123',
          nodeId: node.id,
        ),
        error: 'Empreinte SSH à approuver (TOFU).',
        steps: [
          SshConnectionDiagnosticStep(
            stage: SshDiagStage.reachability,
            label: 'Réseau (${node.host}:${node.port})',
            passed: true,
            latencyMs: 12,
            detail: 'Port ouvert (12ms)',
          ),
          const SshConnectionDiagnosticStep(
            stage: SshDiagStage.hostKey,
            label: 'Identité SSH (TOFU)',
            passed: false,
            detail: 'Nouvelle empreinte détectée : SHA256:FakeTargetFp123',
          ),
        ],
      );
    }

    return SshConnectionDiagnosticResult(
      ok: true,
      isPrivateNetwork: SshService.isPrivateOrOverlayHost(node.host),
      observedTargetFingerprint: trustFingerprint,
      detectedOs: 'Linux 6.8.0-noklyr',
      steps: [
        SshConnectionDiagnosticStep(
          stage: SshDiagStage.reachability,
          label: 'Réseau (${node.host}:${node.port})',
          passed: true,
          latencyMs: 11,
          detail: 'Port ouvert (11ms)',
        ),
        SshConnectionDiagnosticStep(
          stage: SshDiagStage.hostKey,
          label: 'Identité SSH (TOFU)',
          passed: true,
          detail: trustFingerprint,
        ),
        const SshConnectionDiagnosticStep(
          stage: SshDiagStage.shellProbe,
          label: 'Exécution distante',
          passed: true,
          detail: 'Linux 6.8.0-noklyr',
        ),
      ],
    );
  }
}

void main() {
  group('Lot 3 SSH key generation, private network helpers, and context', () {
    test('SshKeyGenerator produces valid OpenSSH Ed25519 PEM & signs payloads', () {
      final generated = SshKeyGenerator.generateEd25519(comment: 's24-test');
      expect(generated.algorithm, 'ed25519');
      expect(generated.privateKeyPem, contains('BEGIN OPENSSH PRIVATE KEY'));
      expect(generated.publicKeyOpenSsh, startsWith('ssh-ed25519 '));
      expect(generated.publicKeyOpenSsh, endsWith(' s24-test'));
      expect(generated.fingerprint, startsWith('SHA256:'));

      final parsed = SSHKeyPair.fromPem(generated.privateKeyPem);
      expect(parsed, hasLength(1));
      final sig = parsed.first.sign(Uint8List.fromList([1, 2, 3, 4]));
      expect(sig.encode(), isNotEmpty);

      final inspected = SshKeyGenerator.inspectPem(generated.privateKeyPem);
      expect(inspected.algorithm, 'ed25519');
      expect(inspected.fingerprint, generated.fingerprint);
      expect(inspected.publicKeyOpenSsh, generated.publicKeyOpenSsh);

      expect(
        () => SshKeyGenerator.inspectPem('not-a-pem'),
        throwsA(anything),
      );
    });

    test('SshService.isPrivateOrOverlayHost distinguishes RFC1918/CGNAT/VPN vs public', () {
      expect(SshService.isPrivateOrOverlayHost('10.0.0.5'), isTrue);
      expect(SshService.isPrivateOrOverlayHost('192.168.1.42'), isTrue);
      expect(SshService.isPrivateOrOverlayHost('172.16.0.1'), isTrue);
      expect(SshService.isPrivateOrOverlayHost('172.31.255.1'), isTrue);
      expect(SshService.isPrivateOrOverlayHost('100.64.0.12'), isTrue);
      expect(SshService.isPrivateOrOverlayHost('100.127.255.254'), isTrue);
      expect(SshService.isPrivateOrOverlayHost('localhost'), isTrue);
      expect(SshService.isPrivateOrOverlayHost('127.0.0.1'), isTrue);
      expect(SshService.isPrivateOrOverlayHost('fd7a:115c:a1e0::1'), isTrue);
      expect(SshService.isPrivateOrOverlayHost('node1.tail99.ts.net'), isTrue);
      expect(SshService.isPrivateOrOverlayHost('db.internal'), isTrue);
      expect(SshService.isPrivateOrOverlayHost('bastion'), isTrue);

      expect(SshService.isPrivateOrOverlayHost('8.8.8.8'), isFalse);
      expect(SshService.isPrivateOrOverlayHost('172.32.0.1'), isFalse);
      expect(SshService.isPrivateOrOverlayHost('100.128.0.1'), isFalse);
      expect(SshService.isPrivateOrOverlayHost('prod.noklyr.dev'), isFalse);
    });

    test('SshReverseTunnelHelper builds ssh -R, autossh, and systemd templates', () {
      final relay = SshNode(
        id: 'relay-1',
        label: 'Relay',
        host: 'relay.example.com',
        port: 2222,
        username: 'tunnel',
        authKind: SshAuthKind.ed25519Key,
        createdAt: DateTime(2026),
      );
      final cmds = SshReverseTunnelHelper.buildCommands(
        relayNode: relay,
        remotePort: 2300,
      );
      expect(
        cmds.forwardCmd,
        contains('-R 127.0.0.1:2300:127.0.0.1:22 -p 2222 tunnel@relay.example.com'),
      );
      expect(cmds.autosshCmd, contains('AUTOSSH_GATETIME=0 autossh'));
      expect(cmds.systemdUnit, contains('WantedBy=multi-user.target'));
      expect(cmds.systemdUnit, contains('-R 127.0.0.1:2300:127.0.0.1:22'));
    });

    test('NodesRepository.resolveConnectionContext handles Bastion and guards cycles', () async {
      final db = NoklyrDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final repo = NodesRepository(database: db);

      final jumpKey = await repo.saveKey(
        label: 'jump-key',
        algorithm: 'ed25519',
        privateKeyPem: SshKeyGenerator.generateEd25519().privateKeyPem,
      );
      final targetKey = await repo.saveKey(
        label: 'target-key',
        algorithm: 'ed25519',
        privateKeyPem: SshKeyGenerator.generateEd25519().privateKeyPem,
      );

      final bastion = await repo.createNode(
        label: 'Bastion EU',
        host: 'bastion.example.com',
        username: 'ops',
        authKind: SshAuthKind.ed25519Key,
        sshKeyId: jumpKey.id,
      );
      final internal = await repo.createNode(
        label: 'Internal DB',
        host: '10.20.0.15',
        username: 'postgres',
        authKind: SshAuthKind.ed25519Key,
        sshKeyId: targetKey.id,
        accessMode: SshAccessMode.bastion,
        jumpHostNodeId: bastion.id,
      );

      final ctx = await repo.resolveConnectionContext(internal);
      expect(ctx.key?.id, targetKey.id);
      expect(ctx.jumpNode?.id, bastion.id);
      expect(ctx.jumpKey?.id, jumpKey.id);

      // Self-cycle rejected
      await expectLater(
        () => repo.resolveConnectionContext(
          bastion.copyWith(
            accessMode: SshAccessMode.bastion,
            jumpHostNodeId: bastion.id,
          ),
        ),
        throwsStateError,
      );

      // 2-hop cycle A -> B -> A rejected
      await repo.updateNode(
        bastion.copyWith(
          accessMode: SshAccessMode.bastion,
          jumpHostNodeId: internal.id,
        ),
      );
      final updatedInternal = (await repo.getNode(internal.id))!;
      await expectLater(
        () => repo.resolveConnectionContext(updatedInternal),
        throwsStateError,
      );
    });

    testWidgets('AddNodeView collapses Private Network by default, supports inline Ed25519 + 1-tap TOFU diagnostic + edit',
        (tester) async {
      final db = NoklyrDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final repo = NodesRepository(database: db);
      final fakeSsh = _FakeSshService();
      final vm = NodesViewModel(repository: repo, sshService: fakeSsh);
      await vm.initialize();

      // Seed a first public Bastion node
      final bastion = await vm.addNode(
        label: 'Public Bastion',
        host: '203.0.113.10',
        username: 'ops',
        authKind: SshAuthKind.password,
        password: 'secret',
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: NoklyrTheme.dark(),
          home: AddNodeView(viewModel: vm),
        ),
      );
      await tester.pumpAndSettle();

      // Advanced VPN/Private Network options are collapsed by default
      expect(find.text('Réseau privé / VPN (Avancé)'), findsOneWidget);
      expect(find.text('Bastion / Jump Host'), findsNothing);

      // Enter minimal details + detect private network banner
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Hôte / IP'),
        '10.0.4.20',
      );
      await tester.pumpAndSettle();
      expect(
        find.textContaining('IP privée / Overlay VPN détectée'),
        findsOneWidget,
      );

      // Generate Ed25519 inline
      await tester.tap(find.text('Générer Ed25519'));
      await tester.pumpAndSettle();
      expect(vm.keys, hasLength(1));
      expect(find.textContaining('ssh-ed25519 '), findsOneWidget);

      // Run step-by-step test -> TOFU prompt inside diagnostic card -> 1-tap trust
      await tester.tap(find.text('Tester'));
      await tester.pumpAndSettle();
      expect(fakeSsh.calls, 1);
      expect(
        find.text('Faire confiance à cette empreinte et re-tester'),
        findsOneWidget,
      );

      await tester.ensureVisible(
        find.text('Faire confiance à cette empreinte et re-tester'),
      );
      await tester.tap(
        find.text('Faire confiance à cette empreinte et re-tester'),
      );
      await tester.pumpAndSettle();
      expect(fakeSsh.calls, 2);
      expect(find.text('Connexion validée'), findsOneWidget);
      expect(find.text('Linux 6.8.0-noklyr'), findsWidgets);

      // Expand Private Network accordion and verify Bastion option + empty default tags
      await tester.ensureVisible(find.text('Réseau privé / VPN (Avancé)'));
      await tester.tap(find.text('Réseau privé / VPN (Avancé)'));
      await tester.pumpAndSettle();
      expect(find.text('Bastion / Jump Host'), findsOneWidget);
      await tester.ensureVisible(find.text('Bastion / Jump Host'));
      await tester.tap(find.text('Bastion / Jump Host'));
      await tester.pumpAndSettle();
      expect(find.text('Nœud Bastion / Jump Host'), findsOneWidget);

      // Select Bastion in dropdown
      await tester.ensureVisible(find.text('Nœud Bastion / Jump Host'));
      await tester.tap(find.text('Nœud Bastion / Jump Host'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('${bastion.label} (${bastion.endpointDisplay})').last);
      await tester.pumpAndSettle();

      // Save node & verify defaults (no forced 'Prod' tag, Bastion saved, TOFU saved)
      await tester.tap(find.text('Enregistrer'));
      await tester.pumpAndSettle();

      final saved = vm.allNodes.where((n) => n.host == '10.0.4.20').single;
      expect(saved.tags, isEmpty);
      expect(saved.accessMode, SshAccessMode.bastion);
      expect(saved.jumpHostNodeId, bastion.id);
      expect(saved.hostKeyFingerprint, 'SHA256:FakeTargetFp123');
      expect(saved.label, 'root@10.0.4.20');
    });

    test('SshKeyGenerator.buildOneClickInstallCommand builds idempotent escaped command', () {
      final cmd = SshKeyGenerator.buildOneClickInstallCommand(
        "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAITest admin@jeremy's-s24",
      );
      expect(cmd, contains('mkdir -p ~/.ssh && chmod 700 ~/.ssh'));
      expect(cmd, contains('grep -qxF'));
      expect(cmd, contains('chmod 600 ~/.ssh/authorized_keys'));
      expect(cmd, contains(r"admin@jeremy'\''s-s24"));
    });

    testWidgets('AddNodeView supports Bitwarden clipboard key import with wipe and 1-click install actions',
        (tester) async {
      final generated = SshKeyGenerator.generateEd25519(comment: 'bw@s24');
      var clipboardValue = generated.privateKeyPem;
      final binding = tester.binding;
      binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.getData') {
            return <String, dynamic>{'text': clipboardValue};
          }
          if (call.method == 'Clipboard.setData') {
            final args = call.arguments as Map<dynamic, dynamic>;
            clipboardValue = args['text']?.toString() ?? '';
          }
          return null;
        },
      );
      addTearDown(
        () => binding.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null),
      );

      final db = NoklyrDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final repo = NodesRepository(database: db);
      final vm = NodesViewModel(repository: repo, sshService: _FakeSshService());
      await vm.initialize();

      await tester.pumpWidget(
        MaterialApp(
          theme: NoklyrTheme.dark(),
          home: AddNodeView(viewModel: vm),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Coller depuis Bitwarden'));
      await tester.pumpAndSettle();

      // The guidance sheet inspects the clipboard and offers an explicit import.
      expect(find.text('Importer depuis Bitwarden'), findsOneWidget);
      expect(find.text('Clé privée OpenSSH détectée'), findsOneWidget);

      await tester.tap(find.widgetWithText(FilledButton, 'Importer'));
      await tester.pumpAndSettle();

      // Key imported into Vault & clipboard wiped (checkbox is checked by default)
      expect(vm.keys, hasLength(1));
      expect(vm.keys.single.fingerprint, generated.fingerprint);
      expect(clipboardValue, isEmpty);

      // 1-click install controls appear cleanly
      expect(find.text('Commande 1-clic'), findsOneWidget);
      expect(find.text('Installer sur serveur'), findsOneWidget);

      await tester.ensureVisible(find.text('Commande 1-clic'));
      await tester.tap(find.text('Commande 1-clic'));
      await tester.pumpAndSettle();
      expect(clipboardValue, contains('mkdir -p ~/.ssh'));
      expect(clipboardValue, contains(generated.publicKeyOpenSsh));
    });
  });
}
