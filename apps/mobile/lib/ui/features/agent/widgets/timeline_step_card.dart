import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/harness/harness_engine.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/l10n/locale_controller.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/core/widgets/noklyr_primitives.dart';
import 'package:noklyr/ui/features/agent/widgets/turn_timeline_grouper.dart';

/// Resolves the structured execution metadata the harness emitted for a tool
/// call (`RunToolExecution`). Returns `null` when it is unknown — typically a
/// history reloaded after a restart, where only the [AgentMessage] survives.
typedef ToolExecutionResolver = ToolExecutionMetadata? Function(
  String? toolCallId,
);

/// Formats a tool duration the way the timeline header shows it.
String formatStepDuration(int? ms) {
  if (ms == null || ms <= 0) return '';
  if (ms < 1000) return '${ms}ms';
  if (ms < 60000) return '${(ms / 1000).toStringAsFixed(1)}s';
  final min = ms ~/ 60000;
  final sec = ((ms % 60000) / 1000).round();
  return '${min}m${sec}s';
}

enum _Tone { neutral, running, ok, error, denied, awaiting, cancelled }

class _StepVisual {
  const _StepVisual({
    required this.title,
    required this.tone,
    required this.icon,
    this.subtitle,
    this.badge,
    this.duration,
    this.metadata,
    this.isLive = false,
  });

  final String title;
  final String? subtitle;
  final String? badge;
  final String? duration;
  final _Tone tone;
  final IconData icon;
  final ToolExecutionMetadata? metadata;
  final bool isLive;
}

/// One independently collapsible step of an assistant turn: a thinking trace,
/// an assistant note, a tool call (diff / screenshot / raw output / typed
/// error) or a decided approval.
class TimelineStepCard extends StatelessWidget {
  const TimelineStepCard({
    super.key,
    required this.step,
    required this.expanded,
    required this.onToggle,
    this.resolveExecution,
  });

  final TurnStep step;
  final bool expanded;
  final VoidCallback onToggle;
  final ToolExecutionResolver? resolveExecution;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final sem = NoklyrTheme.semantic(context);
    final visual = _visualFor(context, step);

    final borderColor = switch (visual.tone) {
      _Tone.running => sem.accent.withValues(alpha: 0.45),
      _Tone.error => sem.danger.withValues(alpha: 0.5),
      _Tone.denied => sem.warning.withValues(alpha: 0.5),
      _Tone.awaiting => sem.info.withValues(alpha: 0.5),
      _ => cs.outline,
    };

    return NoklyrSurfaceCard(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      borderColor: borderColor,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(6),
            onTap: onToggle,
            child: Row(
              children: [
                _StatusGlyph(tone: visual.tone, icon: visual.icon),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        visual.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: NoklyrTheme.monoStyle(context, fontSize: 12)
                            .copyWith(
                              color: cs.onSurface,
                              fontWeight: FontWeight.w600,
                            ),
                      ),
                      if (visual.subtitle != null &&
                          visual.subtitle!.isNotEmpty)
                        Text(
                          visual.subtitle!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: NoklyrTheme.monoStyle(context, fontSize: 10),
                        ),
                    ],
                  ),
                ),
                if (visual.duration != null) ...[
                  const SizedBox(width: 6),
                  Text(
                    visual.duration!,
                    style: NoklyrTheme.monoStyle(context, fontSize: 10)
                        .copyWith(color: cs.onSurfaceVariant),
                  ),
                ],
                if (visual.badge != null) ...[
                  const SizedBox(width: 6),
                  _StatusBadge(label: visual.badge!, tone: visual.tone),
                ],
                Icon(
                  expanded ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down,
                  size: 16,
                  color: cs.onSurfaceVariant,
                ),
              ],
            ),
          ),
          if (expanded) ...[
            const SizedBox(height: 8),
            ..._content(context, visual),
          ],
        ],
      ),
    );
  }

  _StepVisual _visualFor(BuildContext context, TurnStep step) {
    switch (step) {
      case ThinkingTurnStep(:final isLive):
        // No preview: the reasoning must stay hidden while collapsed.
        return _StepVisual(
          title: isLive
              ? context.tr('Réflexion (en cours)', 'Thinking (in progress)')
              : context.tr('Réflexion', 'Thinking'),
          tone: isLive ? _Tone.running : _Tone.neutral,
          icon: Icons.psychology_outlined,
          isLive: isLive,
        );
      case NoteTurnStep():
        return _StepVisual(
          title: context.tr('Note assistant', 'Assistant note'),
          tone: _Tone.neutral,
          icon: Icons.notes_outlined,
        );
      case ToolTurnStep(:final message):
        return _toolVisual(
          context,
          message,
          resolveExecution?.call(message.toolCallId),
        );
      case ApprovalTurnStep(:final message):
        final status = message.approvalStatus;
        final approved = status == ApprovalStatus.approved;
        return _StepVisual(
          title: message.toolName ?? context.tr('Approbation', 'Approval'),
          subtitle: message.toolTarget,
          badge: approved
              ? context.tr('APPROUVÉ', 'APPROVED')
              : context.tr('REFUSÉ', 'DENIED'),
          tone: approved ? _Tone.ok : _Tone.denied,
          icon: approved ? Icons.verified_outlined : Icons.shield_outlined,
        );
    }
  }

  _StepVisual _toolVisual(
    BuildContext context,
    AgentMessage message,
    ToolExecutionMetadata? metadata,
  ) {
    // Metadata unknown (history reloaded after a restart): show only what the
    // message carries — no invented duration, diff or status.
    if (metadata == null) {
      final hasOutput = message.toolOutput != null;
      return _StepVisual(
        title: message.toolName ?? context.tr('Outil', 'Tool'),
        subtitle: message.toolTarget,
        badge: hasOutput
            ? context.tr('TERMINÉ', 'DONE')
            : context.tr('EN COURS', 'RUNNING'),
        tone: hasOutput ? _Tone.neutral : _Tone.running,
        icon: hasOutput ? Icons.terminal_outlined : Icons.build_circle_outlined,
      );
    }

    final (tone, badge, icon) = switch (metadata.status) {
      ToolExecutionStatus.running => (
        _Tone.running,
        context.tr('EN COURS', 'RUNNING'),
        Icons.build_circle_outlined,
      ),
      ToolExecutionStatus.ok => (_Tone.ok, 'OK', Icons.check_circle_outline),
      ToolExecutionStatus.error => (
        _Tone.error,
        context.tr('ERREUR', 'ERROR'),
        Icons.cancel_outlined,
      ),
      ToolExecutionStatus.timeout => (
        _Tone.error,
        'TIMEOUT',
        Icons.cancel_outlined,
      ),
      ToolExecutionStatus.denied => (
        _Tone.denied,
        context.tr('REFUSÉ', 'DENIED'),
        Icons.shield_outlined,
      ),
      ToolExecutionStatus.awaitingApproval => (
        _Tone.awaiting,
        context.tr('EN ATTENTE', 'PENDING'),
        Icons.schedule,
      ),
      ToolExecutionStatus.cancelled => (
        _Tone.cancelled,
        context.tr('ANNULÉ', 'CANCELLED'),
        Icons.stop_circle_outlined,
      ),
    };

    final duration = formatStepDuration(metadata.durationMs);
    return _StepVisual(
      title: metadata.toolName.isNotEmpty
          ? metadata.toolName
          : (message.toolName ?? context.tr('Outil', 'Tool')),
      subtitle: metadata.target ?? metadata.path ?? message.toolTarget,
      badge: badge,
      duration: duration.isEmpty ? null : duration,
      tone: tone,
      icon: icon,
      metadata: metadata,
    );
  }

  List<Widget> _content(BuildContext context, _StepVisual visual) {
    final step = this.step;
    switch (step) {
      case ThinkingTurnStep(:final text):
        return [
          _CodeBlock(
            label: visual.isLive ? 'LIVE' : 'TRACE',
            text: text,
            maxHeight: 260,
          ),
        ];
      case NoteTurnStep(:final message):
        return [
          Text(
            message.content,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontStyle: FontStyle.italic,
              height: 1.4,
            ),
          ),
        ];
      case ToolTurnStep(:final message):
        return _toolContent(context, message, visual.metadata);
      case ApprovalTurnStep(:final message):
        return [
          if (message.toolInput != null && message.toolInput!.trim().isNotEmpty)
            _CodeBlock(
              label: context.tr('ENTRÉE', 'INPUT'),
              text: message.toolInput!,
              maxHeight: 160,
            ),
          if (message.toolOutput != null &&
              message.toolOutput!.trim().isNotEmpty) ...[
            const SizedBox(height: 6),
            _CodeBlock(
              label: context.tr('SORTIE', 'OUTPUT'),
              text: message.toolOutput!,
            ),
          ],
          if ((message.toolInput == null || message.toolInput!.trim().isEmpty) &&
              (message.toolOutput == null ||
                  message.toolOutput!.trim().isEmpty))
            _Hint(
              context.tr(
                'Aucun détail enregistré pour cette approbation.',
                'No details recorded for this approval.',
              ),
            ),
        ];
    }
  }

  List<Widget> _toolContent(
    BuildContext context,
    AgentMessage message,
    ToolExecutionMetadata? metadata,
  ) {
    final children = <Widget>[];

    final errorCode = metadata?.errorCode;
    final errorMessage = metadata?.errorMessage;
    if ((errorCode != null && errorCode.isNotEmpty) ||
        (errorMessage != null && errorMessage.isNotEmpty)) {
      children.add(_ErrorBlock(code: errorCode, message: errorMessage));
    }

    final diff = metadata?.diff;
    if (diff != null && diff.trim().isNotEmpty) {
      if (children.isNotEmpty) children.add(const SizedBox(height: 6));
      children.add(_DiffBlock(diff: diff));
    }

    final screenshotPath = metadata?.screenshotPath;
    if (screenshotPath != null && screenshotPath.isNotEmpty) {
      final shot = _ScreenshotPreview(path: screenshotPath);
      if (children.isNotEmpty) children.add(const SizedBox(height: 6));
      children.add(shot);
    }

    final output = message.toolOutput;
    if (output != null && output.trim().isNotEmpty) {
      if (children.isNotEmpty) children.add(const SizedBox(height: 6));
      children.add(
        _CodeBlock(label: context.tr('SORTIE', 'OUTPUT'), text: output),
      );
      if (metadata?.truncated ?? false) {
        children.add(
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              context.tr('… sortie tronquée', '… output truncated'),
              style: NoklyrTheme.monoStyle(context, fontSize: 9.5).copyWith(
                color: NoklyrTheme.semantic(context).warning,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        );
      }
    } else if (children.isEmpty) {
      final input = message.toolInput;
      if (input != null && input.trim().isNotEmpty) {
        children.add(
          _CodeBlock(
            label: context.tr('ENTRÉE', 'INPUT'),
            text: input,
            maxHeight: 160,
          ),
        );
      } else {
        children.add(
          _Hint(
            metadata?.status == ToolExecutionStatus.running
                ? context.tr("L'outil s'exécute…", 'Tool running…')
                : context.tr('Aucune sortie enregistrée.', 'No output recorded.'),
          ),
        );
      }
    }

    return children;
  }
}

class _StatusGlyph extends StatelessWidget {
  const _StatusGlyph({required this.tone, required this.icon});

  final _Tone tone;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final sem = NoklyrTheme.semantic(context);
    if (tone == _Tone.running) {
      return SizedBox(
        width: 14,
        height: 14,
        child: CircularProgressIndicator(strokeWidth: 1.6, color: sem.accent),
      );
    }
    final color = switch (tone) {
      _Tone.ok => sem.success,
      _Tone.error => sem.danger,
      _Tone.denied => sem.warning,
      _Tone.awaiting => sem.info,
      _Tone.cancelled => cs.onSurfaceVariant,
      _Tone.running => sem.accent,
      _Tone.neutral => cs.onSurfaceVariant,
    };
    return Icon(icon, size: 14, color: color);
  }
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.label, required this.tone});

  final String label;
  final _Tone tone;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final sem = NoklyrTheme.semantic(context);
    final (fg, bg) = switch (tone) {
      _Tone.ok => (sem.success, sem.successBg),
      _Tone.error => (sem.danger, sem.dangerBg),
      _Tone.denied => (sem.warning, sem.warningBg),
      _Tone.awaiting => (sem.info, sem.infoBg),
      _Tone.running => (sem.accent, sem.codeBackground),
      _Tone.cancelled => (cs.onSurfaceVariant, sem.codeBackground),
      _Tone.neutral => (cs.onSurfaceVariant, sem.codeBackground),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: fg.withValues(alpha: 0.35)),
      ),
      child: Text(
        label,
        style: NoklyrTheme.monoStyle(context, fontSize: 9).copyWith(
          color: fg,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.4,
        ),
      ),
    );
  }
}

class _Hint extends StatelessWidget {
  const _Hint(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: NoklyrTheme.monoStyle(context, fontSize: 10).copyWith(
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    );
  }
}

/// Scrollable mono block (thinking trace, raw tool output, inputs).
class _CodeBlock extends StatelessWidget {
  const _CodeBlock({required this.label, required this.text, this.maxHeight = 220});

  final String label;
  final String text;
  final double maxHeight;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final sem = NoklyrTheme.semantic(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: sem.codeBackground,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: sem.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: NoklyrTheme.monoStyle(context, fontSize: 9).copyWith(
              color: sem.accent,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.7,
            ),
          ),
          const SizedBox(height: 4),
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxHeight),
            child: SingleChildScrollView(
              child: SelectableText(
                text,
                style: NoklyrTheme.monoStyle(context, fontSize: 10.5).copyWith(
                  color: cs.onSurfaceVariant,
                  height: 1.4,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Line-by-line coloured unified diff: green additions, red removals.
class _DiffBlock extends StatelessWidget {
  const _DiffBlock({required this.diff});

  final String diff;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final sem = NoklyrTheme.semantic(context);
    final lines = const LineSplitter().convert(diff);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: sem.codeBackground,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: sem.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'DIFF',
            style: NoklyrTheme.monoStyle(context, fontSize: 9).copyWith(
              color: sem.accent,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.7,
            ),
          ),
          const SizedBox(height: 4),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 220),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final line in lines)
                    _DiffLine(
                      line: line,
                      color: line.startsWith('+') &&
                              !line.startsWith('+++')
                          ? sem.success
                          : line.startsWith('-') && !line.startsWith('---')
                          ? sem.danger
                          : line.startsWith('@@') ||
                                line.startsWith('diff --git') ||
                                line.startsWith('index ')
                          ? cs.onSurfaceVariant.withValues(alpha: 0.7)
                          : cs.onSurfaceVariant,
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DiffLine extends StatelessWidget {
  const _DiffLine({required this.line, required this.color});

  final String line;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Text(
      line,
      style: NoklyrTheme.monoStyle(context, fontSize: 10.5).copyWith(
        color: color,
        height: 1.35,
      ),
    );
  }
}

class _ErrorBlock extends StatelessWidget {
  const _ErrorBlock({this.code, this.message});

  final String? code;
  final String? message;

  @override
  Widget build(BuildContext context) {
    final sem = NoklyrTheme.semantic(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: sem.dangerBg,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: sem.danger.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (code != null && code!.isNotEmpty)
            Text(
              code!,
              style: NoklyrTheme.monoStyle(context, fontSize: 9.5).copyWith(
                color: sem.danger,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.4,
              ),
            ),
          if (message != null && message!.isNotEmpty) ...[
            if (code != null && code!.isNotEmpty) const SizedBox(height: 3),
            Text(
              message!,
              style: NoklyrTheme.monoStyle(context, fontSize: 10.5).copyWith(
                color: sem.danger,
                height: 1.35,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Inline local screenshot; silently renders nothing when the file vanished.
class _ScreenshotPreview extends StatelessWidget {
  const _ScreenshotPreview({required this.path});

  final String path;

  @override
  Widget build(BuildContext context) {
    final file = File(path);
    if (!file.existsSync()) return const SizedBox.shrink();
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: Image.file(
        file,
        width: double.infinity,
        fit: BoxFit.contain,
        errorBuilder: (_, _, _) => const SizedBox.shrink(),
      ),
    );
  }
}
