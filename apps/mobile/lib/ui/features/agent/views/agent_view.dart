import 'package:material_ui/material_ui.dart';
import 'package:noklyr/ui/core/widgets/noklyr_empty_state.dart';

/// AI Agent streaming chat & tool-call approvals tab.
class AgentView extends StatelessWidget {
  const AgentView({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Agent'),
      ),
      body: const NoklyrEmptyState(
        icon: Icons.hub_outlined,
        badge: 'WS / OpenAI · v0.1',
        title: 'No agent endpoint connected',
        subtitle:
            'Connect a remote agent gateway (ZeroClaw / custom WS/SSE harness) or any OpenAI-compatible API to stream chats and inspect tool calls.',
      ),
    );
  }
}
