import 'package:material_ui/material_ui.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/core/widgets/noklyr_primitives.dart';
import 'package:noklyr/ui/features/agent/widgets/assistant_status_badge.dart';
import 'package:noklyr/ui/features/agent/widgets/editorial_markdown.dart';

/// Sheet title row: mono label, live status pill, close button.
class AssistantHeader extends StatelessWidget {
  const AssistantHeader({
    super.key,
    required this.phase,
    required this.onClose,
  });

  final AssistantPhase phase;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Text(
          'ASSISTANT',
          style: NoklyrTheme.monoStyle(context, fontSize: 11).copyWith(
            letterSpacing: 1.2,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(width: 10),
        AssistantStatusBadge(phase: phase),
        const Spacer(),
        IconButton(
          onPressed: onClose,
          tooltip: 'Fermer',
          icon: const Icon(Icons.close, size: 20),
        ),
      ],
    );
  }
}

/// Renders one assistant turn according to [phase]: microphone, spinner,
/// streamed answer, missing-assistant call to action, or error.
class AssistantTurnPanel extends StatelessWidget {
  const AssistantTurnPanel({
    super.key,
    required this.phase,
    required this.heard,
    required this.reply,
    required this.errorMessage,
    required this.assistantLabel,
    required this.streamingStatus,
    required this.onMic,
    required this.onStopListening,
    required this.onStopThinking,
    required this.onRetry,
    required this.onNewQuestion,
    required this.onClose,
  });

  final AssistantPhase phase;
  final String heard;
  final String reply;
  final String? errorMessage;
  final String assistantLabel;
  final String streamingStatus;
  final VoidCallback onMic;
  final VoidCallback onStopListening;
  final VoidCallback onStopThinking;
  final VoidCallback onRetry;
  final VoidCallback onNewQuestion;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return switch (phase) {
      AssistantPhase.answered => _answered(context),
      AssistantPhase.noAssistant => _missing(context),
      AssistantPhase.error => _failed(context),
      _ => _waiting(context),
    };
  }

  /// Idle, listening and thinking share one centered column.
  Widget _waiting(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final listening = phase == AssistantPhase.listening;
    final thinking = phase == AssistantPhase.thinking;
    final title = switch (phase) {
      AssistantPhase.listening => 'À l’écoute…',
      AssistantPhase.thinking => assistantLabel.isEmpty
          ? 'Envoi à l’assistant…'
          : 'Envoi à $assistantLabel…',
      _ => 'Appuyez pour parler',
    };
    final detail = switch (phase) {
      AssistantPhase.listening => 'Parlez maintenant.',
      AssistantPhase.thinking => streamingStatus.isEmpty
          ? 'En attente de la réponse…'
          : streamingStatus,
      _ => 'Dictez votre question : la réponse s’affiche ici.',
    };

    return SingleChildScrollView(
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 320),
        child: Column(
          children: [
            const SizedBox(height: 24),
            if (thinking)
              SizedBox(
                width: 30,
                height: 30,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: cs.onSurface,
                ),
              )
            else
              AssistantMicButton(
                onPressed: listening ? onStopListening : onMic,
                pulsing: listening,
              ),
            const SizedBox(height: 18),
            Text(
              title,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 6),
            Text(
              detail,
              textAlign: TextAlign.center,
              style: NoklyrTheme.monoStyle(
                context,
                fontSize: 11.5,
              ).copyWith(color: cs.onSurfaceVariant),
            ),
            if (heard.isNotEmpty) ...[
              const SizedBox(height: 16),
              AssistantHeardLine(text: heard),
            ],
            if (listening)
              TextButton(
                onPressed: onStopListening,
                child: const Text('Annuler'),
              ),
            if (thinking)
              TextButton(onPressed: onStopThinking, child: const Text('Arrêter')),
          ],
        ),
      ),
    );
  }

  Widget _answered(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (heard.isNotEmpty) ...[
          AssistantHeardLine(text: heard),
          const SizedBox(height: 10),
        ],
        Divider(height: 1, color: cs.outline),
        const SizedBox(height: 10),
        Expanded(
          child: SingleChildScrollView(
            child: EditorialMarkdown(
              text: reply,
              baseFontSize: 14,
              textColor: cs.onSurface,
            ),
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: onNewQuestion,
                child: const Text('Nouvelle question'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton(
                onPressed: onClose,
                child: const Text('Ouvrir dans l’Agent'),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _missing(BuildContext context) {
    return _notice(
      context,
      icon: Icons.smart_toy_outlined,
      title: 'Aucun assistant configuré',
      message:
          'Ajoutez un assistant (endpoint et conversation) pour que '
          'l’assistant vocal puisse répondre.',
      extra: heard.isEmpty
          ? null
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'DEMANDE CAPTURÉE',
                  style: NoklyrTheme.monoStyle(context, fontSize: 10).copyWith(
                    letterSpacing: 0.8,
                  ),
                ),
                const SizedBox(height: 6),
                AssistantHeardLine(text: heard),
              ],
            ),
      actions: SizedBox(
        width: double.infinity,
        child: FilledButton(
          onPressed: onClose,
          child: const Text('Configurer un assistant'),
        ),
      ),
    );
  }

  Widget _failed(BuildContext context) {
    final sem = NoklyrTheme.semantic(context);
    return _notice(
      context,
      icon: Icons.error_outline,
      title: 'L’assistant a échoué',
      message: errorMessage ?? 'Erreur inconnue.',
      messageColor: sem.danger,
      borderColor: sem.danger.withValues(alpha: 0.5),
      accent: sem.danger,
      actions: Row(
        children: [
          Expanded(
            child: OutlinedButton(
              onPressed: onClose,
              child: const Text('Fermer'),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: FilledButton(
              onPressed: onRetry,
              child: const Text('Réessayer'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _notice(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String message,
    required Widget actions,
    Widget? extra,
    Color? messageColor,
    Color? borderColor,
    Color? accent,
  }) {
    return SingleChildScrollView(
      child: NoklyrSurfaceCard(
        padding: const EdgeInsets.all(18),
        borderColor: borderColor,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              icon,
              color: accent ?? Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 10),
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 6),
            Text(
              message,
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: messageColor),
            ),
            if (extra != null) ...[const SizedBox(height: 14), extra],
            const SizedBox(height: 16),
            actions,
          ],
        ),
      ),
    );
  }
}
