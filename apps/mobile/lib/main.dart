import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/repositories/mcp_peers_repository.dart';
import 'package:noklyr/data/repositories/nodes_repository.dart';
import 'package:noklyr/data/repositories/storage_repository.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/data/services/ssh_session_manager.dart';
import 'package:noklyr/ui/core/shell/noklyr_shell.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/features/agent/view_models/agent_view_model.dart';
import 'package:noklyr/ui/features/nodes/view_models/nodes_view_model.dart';
import 'package:noklyr/ui/features/storage/view_models/storage_view_model.dart';
import 'package:noklyr/ui/features/vault/view_models/vault_view_model.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final database = await NoklyrDatabase.openEncrypted();
  final nodesRepository = NodesRepository(database: database);
  final nodesViewModel = NodesViewModel(repository: nodesRepository);
  await nodesViewModel.initialize();

  final storageRepository = StorageRepository(database: database);
  final storageViewModel = StorageViewModel(repository: storageRepository);
  await storageViewModel.initialize();

  final agentRepository = AgentRepository(database: database);
  final agentViewModel = AgentViewModel(repository: agentRepository);
  await agentViewModel.initialize();

  final mcpPeersRepository = McpPeersRepository(database: database);
  final vaultViewModel = VaultViewModel(repository: mcpPeersRepository);
  await vaultViewModel.initialize();

  final sessionManager = SshSessionManager();

  runApp(
    NoklyrApp(
      themeController: ThemeController(),
      nodesRepository: nodesRepository,
      nodesViewModel: nodesViewModel,
      storageViewModel: storageViewModel,
      agentViewModel: agentViewModel,
      vaultViewModel: vaultViewModel,
      sessionManager: sessionManager,
    ),
  );
}

class NoklyrApp extends StatelessWidget {
  const NoklyrApp({
    super.key,
    required this.themeController,
    required this.nodesRepository,
    required this.nodesViewModel,
    required this.storageViewModel,
    required this.agentViewModel,
    required this.vaultViewModel,
    required this.sessionManager,
  });

  final ThemeController themeController;
  final NodesRepository nodesRepository;
  final NodesViewModel nodesViewModel;
  final StorageViewModel storageViewModel;
  final AgentViewModel agentViewModel;
  final VaultViewModel vaultViewModel;
  final SshSessionManager sessionManager;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: themeController,
      builder: (context, _) {
        return MaterialApp(
          title: 'Noklyr',
          debugShowCheckedModeBanner: false,
          theme: NoklyrTheme.light(),
          darkTheme: NoklyrTheme.dark(),
          themeMode: themeController.mode,
          home: NoklyrShell(
            themeController: themeController,
            nodesRepository: nodesRepository,
            nodesViewModel: nodesViewModel,
            storageViewModel: storageViewModel,
            agentViewModel: agentViewModel,
            vaultViewModel: vaultViewModel,
            sessionManager: sessionManager,
          ),
        );
      },
    );
  }
}
