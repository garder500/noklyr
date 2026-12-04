import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';

/// Pretty-prints JSON strings with 2-space indentation; falls back to raw text.
String formatPayload(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return '';
  try {
    final decoded = jsonDecode(trimmed);
    return const JsonEncoder.withIndent('  ').convert(decoded);
  } catch (_) {
    return trimmed;
  }
}

/// Converts a snake_case tool name into a readable title (e.g. `ssh_exec` -> `SSH exec`).
String humanizeToolName(String? raw) {
  if (raw == null || raw.isEmpty) return 'Tool call';
  final cleaned = raw
      .replaceFirst(RegExp(r'^noklyr_'), '')
      .replaceFirst(RegExp(r'^mcp_[^_]+_'), '');
  final parts = cleaned.split('_').where((p) => p.isNotEmpty).toList();
  if (parts.isEmpty) return raw;
  return parts
      .asMap()
      .entries
      .map((e) {
        final w = e.value;
        if (w == 'ssh' || w == 's3' || w == 'mcp' || w == 'api' || w == 'ci') {
          return w.toUpperCase();
        }
        return e.key == 0 ? '${w[0].toUpperCase()}${w.substring(1)}' : w;
      })
      .join(' ');
}

/// Extracts a concise monospace summary of JSON argument keys/values.
String summarizeToolArgs(String? toolInput, String? toolTarget) {
  if (toolTarget != null && toolTarget.isNotEmpty) return toolTarget;
  if (toolInput == null || toolInput.trim().isEmpty) return '';
  try {
    final decoded = jsonDecode(toolInput);
    if (decoded is Map<String, dynamic> && decoded.isNotEmpty) {
      return decoded.keys.take(4).join(', ');
    }
  } catch (_) {
    // Fallback to truncated raw input
  }
  final singleLine = toolInput.replaceAll(RegExp(r'\s+'), ' ').trim();
  return singleLine.length > 48
      ? '${singleLine.substring(0, 45)}...'
      : singleLine;
}

void _copyText(BuildContext context, String text) {
  Clipboard.setData(ClipboardData(text: text));
  ScaffoldMessenger.of(context).showSnackBar(
    const SnackBar(
      content: Text('Copied to clipboard'),
      duration: Duration(milliseconds: 1200),
    ),
  );
}

/// Renders prose with inline `` `code` `` pills, `**bold**`, and fenced ``` code blocks.
class EditorialProse extends StatelessWidget {
  const EditorialProse({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final segments = _splitCodeBlocks(text);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < segments.length; i++) ...[
          if (i > 0) const SizedBox(height: 8),
          if (segments[i].isCodeBlock)
            _FencedCodeBox(
              code: segments[i].content,
              language: segments[i].language,
            )
          else
            _InlineRichText(text: segments[i].content, cs: cs),
        ],
      ],
    );
  }

  List<({bool isCodeBlock, String content, String? language})> _splitCodeBlocks(
    String input,
  ) {
    final result = <({bool isCodeBlock, String content, String? language})>[];
    final regex = RegExp(r'```([a-zA-Z0-9_-]*)\n([\s\S]*?)```');
    var lastEnd = 0;
    for (final match in regex.allMatches(input)) {
      if (match.start > lastEnd) {
        final before = input.substring(lastEnd, match.start).trim();
        if (before.isNotEmpty) {
          result.add((isCodeBlock: false, content: before, language: null));
        }
      }
      final lang = match.group(1)?.trim();
      final code = (match.group(2) ?? '').trimRight();
      result.add((
        isCodeBlock: true,
        content: code,
        language: (lang == null || lang.isEmpty) ? null : lang,
      ));
      lastEnd = match.end;
    }
    if (lastEnd < input.length) {
      final tail = input.substring(lastEnd).trim();
      if (tail.isNotEmpty) {
        result.add((isCodeBlock: false, content: tail, language: null));
      }
    }
    if (result.isEmpty) {
      result.add((isCodeBlock: false, content: input, language: null));
    }
    return result;
  }
}

class _InlineRichText extends StatelessWidget {
  const _InlineRichText({required this.text, required this.cs});

  final String text;
  final ColorScheme cs;

  @override
  Widget build(BuildContext context) {
    final baseStyle = Theme.of(context).textTheme.bodyMedium
        ?.copyWith(color: cs.onSurface, height: 1.5, fontSize: 14);
    final spans = <InlineSpan>[];
    final tokenRegex = RegExp(r'(`[^`\n]+`|\*\*[^*\n]+\*\*)');
    var last = 0;

    for (final m in tokenRegex.allMatches(text)) {
      if (m.start > last) {
        spans.add(TextSpan(text: text.substring(last, m.start)));
      }
      final token = m.group(0)!;
      if (token.startsWith('`') && token.endsWith('`')) {
        final code = token.substring(1, token.length - 1);
        spans.add(
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 2),
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              decoration: BoxDecoration(
                color: cs.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(4),
                border: Border.all(color: cs.outline, width: 0.8),
              ),
              child: Text(
                code,
                style: NoklyrTheme.monoStyle(
                  context,
                  fontSize: 12,
                ).copyWith(color: cs.onSurface),
              ),
            ),
          ),
        );
      } else if (token.startsWith('**') && token.endsWith('**')) {
        spans.add(
          TextSpan(
            text: token.substring(2, token.length - 2),
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        );
      }
      last = m.end;
    }
    if (last < text.length) {
      spans.add(TextSpan(text: text.substring(last)));
    }

    return SelectableText.rich(TextSpan(style: baseStyle, children: spans));
  }
}

class _FencedCodeBox extends StatelessWidget {
  const _FencedCodeBox({required this.code, this.language});

  final String code;
  final String? language;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: cs.outline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: cs.outline)),
            ),
            child: Row(
              children: [
                Text(
                  (language ?? 'code').toUpperCase(),
                  style: NoklyrTheme.monoStyle(context, fontSize: 10),
                ),
                const Spacer(),
                InkWell(
                  onTap: () => _copyText(context, code),
                  child: Icon(
                    Icons.copy_outlined,
                    size: 14,
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.all(10),
            child: SelectableText(
              code,
              style: NoklyrTheme.monoStyle(
                context,
                fontSize: 11.5,
              ).copyWith(color: cs.onSurface, height: 1.45),
            ),
          ),
        ],
      ),
    );
  }
}

/// Editorial borderless assistant turn on canvas with subtle header + copy + metadata footer.
class EditorialAssistantTurn extends StatelessWidget {
  const EditorialAssistantTurn({
    super.key,
    required this.message,
    required this.assistantName,
    this.footerMeta,
  });

  final AgentMessage message;
  final String assistantName;
  final String? footerMeta;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.auto_awesome_outlined,
                size: 14,
                color: cs.onSurfaceVariant,
              ),
              const SizedBox(width: 6),
              Text(
                assistantName,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: cs.onSurfaceVariant,
                ),
              ),
              const Spacer(),
              InkWell(
                borderRadius: BorderRadius.circular(4),
                onTap: () => _copyText(context, message.content),
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Icon(
                    Icons.copy_outlined,
                    size: 15,
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          EditorialProse(text: message.content),
          if (footerMeta != null && footerMeta!.isNotEmpty) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Icon(Icons.bolt_outlined, size: 13, color: cs.onSurfaceVariant),
                const SizedBox(width: 4),
                Text(
                  footerMeta!,
                  style: NoklyrTheme.monoStyle(
                    context,
                    fontSize: 11,
                  ).copyWith(fontWeight: FontWeight.w500),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Full-width hairline-bordered user message card with muted `You` header + copy button.
class EditorialUserCard extends StatelessWidget {
  const EditorialUserCard({super.key, required this.message});

  final AgentMessage message;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      decoration: BoxDecoration(
        color: cs.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: cs.outline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                'You',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                  color: cs.onSurfaceVariant,
                ),
              ),
              const Spacer(),
              InkWell(
                borderRadius: BorderRadius.circular(4),
                onTap: () => _copyText(context, message.content),
                child: Padding(
                  padding: const EdgeInsets.all(2),
                  child: Icon(
                    Icons.copy_outlined,
                    size: 15,
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          SelectableText(
            message.content,
            style: Theme.of(context).textTheme.bodyMedium
                ?.copyWith(color: cs.onSurface, height: 1.45, fontSize: 14),
          ),
        ],
      ),
    );
  }
}

/// Collapsible structured Tool-Call Inspector with `SENT` and `RETURNED` formatted JSON blocks.
class CollapsibleToolInspector extends StatefulWidget {
  const CollapsibleToolInspector({super.key, required this.message});

  final AgentMessage message;

  @override
  State<CollapsibleToolInspector> createState() =>
      _CollapsibleToolInspectorState();
}

class _CollapsibleToolInspectorState extends State<CollapsibleToolInspector> {
  late bool _expanded;

  @override
  void initState() {
    super.initState();
    // Auto-expand while running; collapsed by default once completed.
    _expanded = widget.message.toolOutput == null;
  }

  @override
  void didUpdateWidget(covariant CollapsibleToolInspector oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.message.toolOutput == null &&
        widget.message.toolOutput != null) {
      // Keep user's view calm once finished unless they manually toggled.
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final msg = widget.message;
    final title = humanizeToolName(msg.toolName);
    final argSummary = summarizeToolArgs(msg.toolInput, msg.toolTarget);
    final isRunning = msg.toolOutput == null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Compact outer step toggle row (e.g. `Run SSH command ⌄`)
        InkWell(
          borderRadius: BorderRadius.circular(6),
          onTap: () => setState(() => _expanded = !_expanded),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (isRunning) ...[
                  const SizedBox(
                    width: 10,
                    height: 10,
                    child: CircularProgressIndicator(
                      strokeWidth: 1.6,
                      color: Color(0xFFFBBF24),
                    ),
                  ),
                  const SizedBox(width: 7),
                ],
                Flexible(
                  child: Text(
                    title,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ),
                if (argSummary.isNotEmpty && !_expanded) ...[
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      argSummary,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: NoklyrTheme.monoStyle(context, fontSize: 11),
                    ),
                  ),
                ],
                const SizedBox(width: 4),
                Icon(
                  _expanded
                      ? Icons.keyboard_arrow_up
                      : Icons.keyboard_arrow_down,
                  size: 16,
                  color: cs.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
        if (_expanded) ...[
          const SizedBox(height: 6),
          Container(
            width: double.infinity,
            decoration: BoxDecoration(
              color: cs.surface,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: cs.outline),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Inner card header
                InkWell(
                  onTap: () => setState(() => _expanded = false),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 9,
                    ),
                    decoration: BoxDecoration(
                      color: cs.surfaceContainerHighest,
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(7),
                      ),
                      border: Border(bottom: BorderSide(color: cs.outline)),
                    ),
                    child: Row(
                      children: [
                        Text(
                          title,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: cs.onSurface,
                          ),
                        ),
                        if (argSummary.isNotEmpty) ...[
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              argSummary,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: NoklyrTheme.monoStyle(
                                context,
                                fontSize: 11,
                              ),
                            ),
                          ),
                        ] else
                          const Spacer(),
                        const SizedBox(width: 6),
                        Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: isRunning
                                ? const Color(0xFFFBBF24)
                                : const Color(0xFF4ADE80),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Icon(
                          Icons.keyboard_arrow_down,
                          size: 16,
                          color: cs.onSurfaceVariant,
                        ),
                      ],
                    ),
                  ),
                ),

                // SENT / RETURNED payload blocks
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (msg.toolInput != null &&
                          msg.toolInput!.trim().isNotEmpty) ...[
                        _PayloadSection(
                          label: 'SENT',
                          content: formatPayload(msg.toolInput!),
                          maxHeight: 180,
                        ),
                        if (msg.toolOutput != null &&
                            msg.toolOutput!.trim().isNotEmpty)
                          const SizedBox(height: 12),
                      ],
                      if (msg.toolOutput != null &&
                          msg.toolOutput!.trim().isNotEmpty)
                        _PayloadSection(
                          label: 'RETURNED',
                          content: formatPayload(msg.toolOutput!),
                          maxHeight: 240,
                        )
                      else if (isRunning)
                        Text(
                          'Executing...',
                          style: NoklyrTheme.monoStyle(
                            context,
                            fontSize: 11,
                          ).copyWith(color: const Color(0xFFFBBF24)),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _PayloadSection extends StatelessWidget {
  const _PayloadSection({
    required this.label,
    required this.content,
    required this.maxHeight,
  });

  final String label;
  final String content;
  final double maxHeight;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              label,
              style: NoklyrTheme.monoStyle(
                context,
                fontSize: 10,
              ).copyWith(letterSpacing: 0.9, fontWeight: FontWeight.w600),
            ),
            const Spacer(),
            InkWell(
              onTap: () => _copyText(context, content),
              child: Icon(
                Icons.copy_outlined,
                size: 13,
                color: cs.onSurfaceVariant,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Container(
          width: double.infinity,
          constraints: BoxConstraints(maxHeight: maxHeight),
          decoration: BoxDecoration(
            color: cs.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: cs.outline),
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(10),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SelectableText(
                content,
                style: NoklyrTheme.monoStyle(
                  context,
                  fontSize: 11,
                ).copyWith(color: cs.onSurface, height: 1.45),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Razor-sharp Tool Approval Inspector matching the SENT/RETURNED card aesthetic.
class EditorialApprovalInspector extends StatelessWidget {
  const EditorialApprovalInspector({
    super.key,
    required this.message,
    required this.onDecide,
  });

  final AgentMessage message;
  final void Function(bool approved) onDecide;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final status = message.approvalStatus ?? ApprovalStatus.pending;
    final statusColor = switch (status) {
      ApprovalStatus.pending => const Color(0xFFFBBF24),
      ApprovalStatus.approved => const Color(0xFF4ADE80),
      ApprovalStatus.denied => const Color(0xFFF87171),
    };
    final title = humanizeToolName(message.toolName);
    final summary = summarizeToolArgs(message.toolInput, message.toolTarget);

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: cs.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: status == ApprovalStatus.pending
              ? const Color(0xFFFBBF24).withValues(alpha: 0.5)
              : cs.outline,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              color: cs.surfaceContainerHighest,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(7),
              ),
              border: Border(bottom: BorderSide(color: cs.outline)),
            ),
            child: Row(
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: cs.onSurface,
                  ),
                ),
                if (summary.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      summary,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: NoklyrTheme.monoStyle(context, fontSize: 11),
                    ),
                  ),
                ] else
                  const Spacer(),
                const SizedBox(width: 8),
                Text(
                  status == ApprovalStatus.pending
                      ? 'CONFIRM'
                      : status.name.toUpperCase(),
                  style: NoklyrTheme.monoStyle(
                    context,
                    fontSize: 10,
                  ).copyWith(color: statusColor, fontWeight: FontWeight.w700),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (message.toolInput != null &&
                    message.toolInput!.trim().isNotEmpty)
                  _PayloadSection(
                    label: 'SENT',
                    content: formatPayload(message.toolInput!),
                    maxHeight: 160,
                  ),
                if (status == ApprovalStatus.pending) ...[
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => onDecide(false),
                          child: const Text('Deny'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: FilledButton(
                          onPressed: () => onDecide(true),
                          child: const Text('Approve'),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Docked bottom composer matching the single-box obsidian layout:
/// Top: multi-line borderless input ("Your message")
/// Bottom toolbar: Left [Model ⌄] [Mode] · Right [ctx %] [Attach] [Send/Stop]
class DockedAgentComposer extends StatelessWidget {
  const DockedAgentComposer({
    super.key,
    required this.controller,
    required this.modelLabel,
    required this.executionModeLabel,
    required this.contextPercent,
    required this.isStreaming,
    required this.pendingAttachments,
    required this.onRemoveAttachment,
    required this.onPickAttachment,
    required this.onTapModel,
    required this.onCycleMode,
    required this.onTapContext,
    required this.onSend,
    required this.onStop,
  });

  final TextEditingController controller;
  final String modelLabel;
  final String executionModeLabel;
  final int contextPercent;
  final bool isStreaming;
  final List<AgentAttachment> pendingAttachments;
  final void Function(int index) onRemoveAttachment;
  final VoidCallback onPickAttachment;
  final VoidCallback? onTapModel;
  final VoidCallback? onCycleMode;
  final VoidCallback onTapContext;
  final VoidCallback onSend;
  final VoidCallback onStop;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final clampedPct = contextPercent.clamp(0, 100);

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 6, 10, 10),
        child: Container(
          decoration: BoxDecoration(
            color: cs.surface,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: cs.outline),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (pendingAttachments.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 10, 10, 0),
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      for (var i = 0; i < pendingAttachments.length; i++)
                        InputChip(
                          visualDensity: VisualDensity.compact,
                          avatar: Icon(
                            pendingAttachments[i].isImage
                                ? Icons.image_outlined
                                : Icons.description_outlined,
                            size: 14,
                          ),
                          label: Text(
                            pendingAttachments[i].name,
                            style: NoklyrTheme.monoStyle(
                              context,
                              fontSize: 10,
                            ).copyWith(color: cs.onSurface),
                          ),
                          onDeleted: () => onRemoveAttachment(i),
                        ),
                    ],
                  ),
                ),

              // Borderless multi-line input
              TextField(
                controller: controller,
                minLines: 1,
                maxLines: 5,
                textInputAction: TextInputAction.newline,
                style: TextStyle(fontSize: 14, color: cs.onSurface),
                decoration: InputDecoration(
                  hintText: 'Your message',
                  hintStyle: TextStyle(
                    fontSize: 14,
                    color: cs.onSurfaceVariant,
                  ),
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  contentPadding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
                ),
              ),

              // Bottom toolbar inside composer
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 2, 10, 10),
                child: Row(
                  children: [
                    // Model selector pill
                    Flexible(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(6),
                        onTap: onTapModel,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: cs.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: cs.outline),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Flexible(
                                child: Text(
                                  modelLabel,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style:
                                      NoklyrTheme.monoStyle(
                                        context,
                                        fontSize: 11,
                                      ).copyWith(
                                        color: cs.onSurface,
                                        fontWeight: FontWeight.w500,
                                      ),
                                ),
                              ),
                              if (onTapModel != null) ...[
                                const SizedBox(width: 4),
                                Icon(
                                  Icons.keyboard_arrow_down,
                                  size: 14,
                                  color: cs.onSurfaceVariant,
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                    if (onCycleMode != null) ...[
                      const SizedBox(width: 6),
                      InkWell(
                        borderRadius: BorderRadius.circular(6),
                        onTap: onCycleMode,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: cs.outline),
                          ),
                          child: Text(
                            executionModeLabel,
                            style: NoklyrTheme.monoStyle(
                              context,
                              fontSize: 10,
                            ).copyWith(color: cs.onSurfaceVariant),
                          ),
                        ),
                      ),
                    ],
                    const Spacer(),
                    const SizedBox(width: 6),

                    // Context % micro badge (tap to compact)
                    Tooltip(
                      message: 'Context usage ($clampedPct%) · Tap for details',
                      child: InkWell(
                        borderRadius: BorderRadius.circular(6),
                        onTap: onTapContext,
                        child: Container(
                          width: 34,
                          height: 30,
                          decoration: BoxDecoration(
                            color: cs.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: cs.outline),
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                '$clampedPct%',
                                style:
                                    NoklyrTheme.monoStyle(
                                      context,
                                      fontSize: 9.5,
                                    ).copyWith(
                                      color: cs.onSurface,
                                      fontWeight: FontWeight.w600,
                                    ),
                              ),
                              const SizedBox(height: 2),
                              Container(
                                width: 22,
                                height: 2,
                                decoration: BoxDecoration(
                                  color: cs.outline,
                                  borderRadius: BorderRadius.circular(1),
                                ),
                                alignment: Alignment.centerLeft,
                                child: FractionallySizedBox(
                                  widthFactor: (clampedPct / 100).clamp(
                                    0.05,
                                    1,
                                  ),
                                  child: Container(
                                    color: clampedPct > 80
                                        ? const Color(0xFFFBBF24)
                                        : cs.onSurface,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),

                    // Attach image/file button
                    _ComposerIconButton(
                      tooltip: 'Attach image or file',
                      icon: Icons.add_photo_alternate_outlined,
                      onPressed: onPickAttachment,
                    ),
                    const SizedBox(width: 6),

                    // Send or Stop button
                    _ComposerIconButton(
                      tooltip: isStreaming ? 'Stop' : 'Send',
                      icon: isStreaming
                          ? Icons.stop_rounded
                          : Icons.send_outlined,
                      highlighted: !isStreaming,
                      onPressed: isStreaming ? onStop : onSend,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ComposerIconButton extends StatelessWidget {
  const _ComposerIconButton({
    required this.tooltip,
    required this.icon,
    required this.onPressed,
    this.highlighted = false,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback onPressed;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Tooltip(
      message: tooltip,
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: onPressed,
        child: Container(
          width: 32,
          height: 30,
          decoration: BoxDecoration(
            color: highlighted ? cs.primary : cs.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: highlighted ? cs.primary : cs.outline),
          ),
          child: Icon(
            icon,
            size: 16,
            color: highlighted ? cs.onPrimary : cs.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

/// Marks a context compaction: the turns above were summarized for the model
/// (they stay visible here). Tap to read the summary.
class CompactionDivider extends StatefulWidget {
  const CompactionDivider({super.key, required this.message});

  final AgentMessage message;

  @override
  State<CompactionDivider> createState() => _CompactionDividerState();
}

class _CompactionDividerState extends State<CompactionDivider> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Column(
        children: [
          InkWell(
            onTap: () => setState(() => _open = !_open),
            child: Row(
              children: [
                Expanded(child: Divider(color: cs.outline)),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Text(
                    'Context compacted · earlier turns summarized ${_open ? '▴' : '▾'}',
                    style: NoklyrTheme.monoStyle(
                      context,
                      fontSize: 10,
                    ).copyWith(color: cs.onSurfaceVariant),
                  ),
                ),
                Expanded(child: Divider(color: cs.outline)),
              ],
            ),
          ),
          if (_open)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: cs.surface,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: cs.outline),
              ),
              child: SelectableText(
                widget.message.content,
                style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant),
              ),
            ),
        ],
      ),
    );
  }
}
