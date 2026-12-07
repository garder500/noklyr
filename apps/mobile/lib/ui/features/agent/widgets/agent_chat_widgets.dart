import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/harness/code_mode/code_mode_catalog.dart';
import 'package:noklyr/data/harness/code_mode/code_mode_trace.dart';
import 'package:noklyr/data/harness/transcript.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/core/widgets/noklyr_primitives.dart';
import 'package:noklyr/ui/features/agent/widgets/editorial_markdown.dart';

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

/// Renders full GitHub Flavored Markdown prose for assistant responses and summaries.
class EditorialProse extends StatelessWidget {
  const EditorialProse({
    super.key,
    required this.text,
    this.baseFontSize = 14,
    this.textColor,
  });

  final String text;
  final double baseFontSize;
  final Color? textColor;

  @override
  Widget build(BuildContext context) {
    return EditorialMarkdown(
      text: text,
      baseFontSize: baseFontSize,
      textColor: textColor,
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
  const CollapsibleToolInspector({
    super.key,
    required this.message,
    this.onAcceptHostKey,
  });

  final AgentMessage message;

  /// Called when a failed SSH call left an unverified host key and the user
  /// taps "Accepter la clé d'hôte" right in the transcript.
  final void Function(String node, String fingerprint)? onAcceptHostKey;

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

  /// Reads a host-key refusal out of a tool result, if the output is one.
  ({String node, String fingerprint})? _pendingHostKey() {
    final raw = widget.message.toolOutput;
    if (raw == null || !raw.contains('host_key')) return null;
    try {
      final map = jsonDecode(raw);
      if (map is! Map) return null;
      final error = map['error']?.toString();
      if (error != 'host_key_unverified' && error != 'host_key_mismatch') {
        return null;
      }
      final node = map['node']?.toString().trim() ?? '';
      final fingerprint = map['actual_fingerprint']?.toString().trim() ?? '';
      if (node.isEmpty || fingerprint.isEmpty) return null;
      return (node: node, fingerprint: fingerprint);
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final sem = NoklyrTheme.semantic(context);
    final msg = widget.message;
    final title = humanizeToolName(msg.toolName);
    final argSummary = summarizeToolArgs(msg.toolInput, msg.toolTarget);
    final isRunning = msg.toolOutput == null;
    final pendingKey = _pendingHostKey();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Compact outer step toggle row (e.g. `Run SSH command ⌄`)
        InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => setState(() => _expanded = !_expanded),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (isRunning) ...[
                  SizedBox(
                    width: 10,
                    height: 10,
                    child: CircularProgressIndicator(
                      strokeWidth: 1.6,
                      color: sem.warning,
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
        if (pendingKey != null && !isRunning) ...[
          const SizedBox(height: 2),
          OutlinedButton.icon(
            onPressed: widget.onAcceptHostKey == null
                ? null
                : () => widget.onAcceptHostKey!(
                      pendingKey.node,
                      pendingKey.fingerprint,
                    ),
            icon: const Icon(Icons.verified_user_outlined, size: 15),
            label: const Text("Accepter la clé d'hôte"),
            style: OutlinedButton.styleFrom(
              visualDensity: VisualDensity.compact,
              textStyle: const TextStyle(fontSize: 12),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              pendingKey.fingerprint,
              style: NoklyrTheme.monoStyle(context, fontSize: 10.5),
            ),
          ),
        ],
        if (_expanded) ...[
          const SizedBox(height: 6),
          Container(
            width: double.infinity,
            decoration: BoxDecoration(
              color: cs.surface,
              borderRadius: BorderRadius.circular(10),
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
                        top: Radius.circular(9),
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
                            color: isRunning ? sem.warning : sem.success,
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
                          ).copyWith(color: sem.warning),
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

  String? _extractCodeInput(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic> && decoded['code'] is String) {
        return decoded['code'] as String;
      }
    } catch (_) {}
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final sem = NoklyrTheme.semantic(context);
    final status = message.approvalStatus ?? ApprovalStatus.pending;
    final statusColor = switch (status) {
      ApprovalStatus.pending => sem.warning,
      ApprovalStatus.approved => sem.success,
      ApprovalStatus.denied => sem.danger,
    };
    final isCodeExec = message.toolName == CodeModeCatalog.executeToolName;
    final codeInput = isCodeExec ? _extractCodeInput(message.toolInput) : null;
    final title = isCodeExec ? 'Execute JS' : humanizeToolName(message.toolName);
    final summary = isCodeExec
        ? 'sandbox script'
        : summarizeToolArgs(message.toolInput, message.toolTarget);

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: cs.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: status == ApprovalStatus.pending
              ? sem.warning.withValues(alpha: 0.5)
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
                if (codeInput != null && codeInput.trim().isNotEmpty)
                  _PayloadSection(
                    label: 'SCRIPT (JS)',
                    content: codeInput,
                    maxHeight: 200,
                  )
                else if (message.toolInput != null &&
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

/// Collapsible Code Mode execution card with live sub-call trace and
/// expandable JS script + output payload.
class CodeExecutionCard extends StatefulWidget {
  const CodeExecutionCard({super.key, required this.message});

  final AgentMessage message;

  @override
  State<CodeExecutionCard> createState() => _CodeExecutionCardState();
}

class _CodeExecutionCardState extends State<CodeExecutionCard> {
  bool _expanded = false;

  String _extractCode(String? raw) {
    if (raw == null || raw.trim().isEmpty) return '';
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic> && decoded['code'] != null) {
        return decoded['code'].toString();
      }
    } catch (_) {}
    return raw;
  }

  String _formatMs(int? ms) {
    if (ms == null) return '';
    if (ms < 1000) return '${ms}ms';
    return '${(ms / 1000).toStringAsFixed(1)}s';
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final sem = NoklyrTheme.semantic(context);
    final msg = widget.message;
    final trace = CodeRunTrace.tryParse(msg.content);
    final isRunning = msg.toolOutput == null;
    final isOk = trace == null || trace.status == 'done';
    final dotColor = isRunning
        ? sem.warning
        : (isOk ? sem.success : sem.danger);

    final calls = trace?.calls ?? const <CodeSubCallTrace>[];
    final dur = _formatMs(trace?.durationMs);
    final headerText = isRunning
        ? (calls.isEmpty
            ? 'Code · Running…'
            : 'Code · ${calls.length} call${calls.length == 1 ? '' : 's'}…')
        : 'Code · ${calls.length} call${calls.length == 1 ? '' : 's'}${dur.isEmpty ? '' : ' · $dur'}';

    final code = _extractCode(msg.toolInput);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => setState(() => _expanded = !_expanded),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (isRunning) ...[
                  SizedBox(
                    width: 10,
                    height: 10,
                    child: CircularProgressIndicator(
                      strokeWidth: 1.6,
                      color: sem.warning,
                    ),
                  ),
                  const SizedBox(width: 7),
                ] else ...[
                  Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: dotColor,
                    ),
                  ),
                  const SizedBox(width: 7),
                ],
                Flexible(
                  child: Text(
                    headerText,
                    overflow: TextOverflow.ellipsis,
                    style: NoklyrTheme.monoStyle(context, fontSize: 11.5)
                        .copyWith(
                          color: cs.onSurface,
                          fontWeight: FontWeight.w600,
                        ),
                  ),
                ),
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
        if (calls.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(left: 14, top: 2, bottom: 2),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final c in calls)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 1),
                    child: Row(
                      children: [
                        Text(
                          switch (c.status) {
                            CodeSubCallStatus.ok => '✓',
                            CodeSubCallStatus.running => '⋯',
                            CodeSubCallStatus.confirm => '?',
                            CodeSubCallStatus.denied ||
                            CodeSubCallStatus.error => '✕',
                          },
                          style: NoklyrTheme.monoStyle(context, fontSize: 10.5)
                              .copyWith(
                                color: switch (c.status) {
                                  CodeSubCallStatus.ok => sem.success,
                                  CodeSubCallStatus.running ||
                                  CodeSubCallStatus.confirm => sem.warning,
                                  CodeSubCallStatus.denied ||
                                  CodeSubCallStatus.error => sem.danger,
                                },
                                fontWeight: FontWeight.w700,
                              ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            '${c.sdk.replaceFirst(RegExp(r'^noklyr\.'), '')}'
                            '${c.target != null && c.target!.isNotEmpty ? ' · ${c.target}' : ''}'
                            '${c.durationMs != null ? ' (${_formatMs(c.durationMs)})' : ''}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: NoklyrTheme.monoStyle(
                              context,
                              fontSize: 10.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        if (_expanded) ...[
          const SizedBox(height: 6),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: cs.surface,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: cs.outline),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (code.trim().isNotEmpty) ...[
                  _PayloadSection(
                    label: 'SCRIPT (JS)',
                    content: code,
                    maxHeight: 220,
                  ),
                  if (msg.toolOutput != null &&
                      msg.toolOutput!.trim().isNotEmpty)
                    const SizedBox(height: 12),
                ],
                if (msg.toolOutput != null && msg.toolOutput!.trim().isNotEmpty)
                  _PayloadSection(
                    label: 'RETURNED',
                    content: formatPayload(msg.toolOutput!),
                    maxHeight: 240,
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

/// Compact pill for `search_tools` lookups in Code Mode.
class SearchToolsPill extends StatefulWidget {
  const SearchToolsPill({super.key, required this.message});

  final AgentMessage message;

  @override
  State<SearchToolsPill> createState() => _SearchToolsPillState();
}

class _SearchToolsPillState extends State<SearchToolsPill> {
  bool _expanded = false;

  String _summary() {
    String q = '';
    String ns = '';
    try {
      final decoded = jsonDecode(widget.message.toolInput ?? '{}');
      if (decoded is Map<String, dynamic>) {
        q = decoded['query']?.toString().trim() ?? '';
        ns = decoded['namespace']?.toString().trim() ?? '';
      }
    } catch (_) {}
    final label = [
      if (ns.isNotEmpty) ns,
      if (q.isNotEmpty) '"$q"',
    ].join(' ');
    final out = widget.message.toolOutput ?? '';
    final m = RegExp(r'^// Matched (\d+)').firstMatch(out);
    final countHint = m != null ? ' → ${m.group(1)} match(es)' : '';
    return 'Search tools${label.isEmpty ? '' : ' · $label'}$countHint';
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final msg = widget.message;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InkWell(
          borderRadius: BorderRadius.circular(6),
          onTap: () => setState(() => _expanded = !_expanded),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 3, horizontal: 2),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.search, size: 13, color: cs.onSurfaceVariant),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    _summary(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: NoklyrTheme.monoStyle(context, fontSize: 10.5),
                  ),
                ),
                const SizedBox(width: 4),
                Icon(
                  _expanded
                      ? Icons.keyboard_arrow_up
                      : Icons.keyboard_arrow_down,
                  size: 14,
                  color: cs.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
        if (_expanded && msg.toolOutput != null) ...[
          const SizedBox(height: 6),
          _PayloadSection(
            label: 'SIGNATURES',
            content: msg.toolOutput!,
            maxHeight: 200,
          ),
        ],
      ],
    );
  }
}

/// Barre de saisie ancrée en bas : **une seule rangée au repos**
/// (`+` · « Votre message » · micro · envoyer/stop). Le champ s'étend de 1 à
/// 5 lignes uniquement quand on écrit.
///
/// Tout le reste est regroupé dans la feuille ouverte par `+` : pièces jointes
/// (image/fichier), dictée, modes d'exécution et d'outils, serveurs MCP, modèle
/// et contexte. La rangée permanente « modèle · Auto · File · % · 📎 · 🎤 »
/// n'existe plus : la jauge de contexte vit dans l'en-tête.
class DockedAgentComposer extends StatelessWidget {
  const DockedAgentComposer({
    super.key,
    required this.controller,
    required this.isStreaming,
    required this.pendingAttachments,
    required this.onRemoveAttachment,
    required this.onPickAttachment,
    this.onPickImage,
    this.isListening = false,
    this.onToggleVoice,
    this.onOpenMcp,
    this.onSelectExecutionMode,
    this.onSelectToolMode,
    this.modelLabel,
    this.executionModeLabel,
    this.toolModeLabel,
    this.contextPercent,
    this.onTapModel,
    this.onCycleMode,
    this.onToggleToolMode,
    this.onTapContext,
    required this.onSend,
    required this.onStop,
  });

  final TextEditingController controller;
  final bool isStreaming;
  final List<AgentAttachment> pendingAttachments;
  final void Function(int index) onRemoveAttachment;

  /// Sélecteur de fichiers (tous types) : entrée « Fichier » de la feuille `+`.
  final VoidCallback onPickAttachment;

  /// Sélecteur d'images : entrée « Image » de la feuille `+`. Retombe sur
  /// [onPickAttachment] quand il n'est pas fourni.
  final VoidCallback? onPickImage;

  final bool isListening;
  final VoidCallback? onToggleVoice;

  /// Gestion des serveurs MCP externes, depuis la feuille `+`.
  final VoidCallback? onOpenMcp;

  /// Choix explicite du mode d'exécution (Auto/Policy/Ask) : la feuille se
  /// ferme puis applique le mode.
  final void Function(AgentExecutionMode mode)? onSelectExecutionMode;

  /// Choix explicite du mode d'outils (File/Code/Classic/Plan).
  final void Function(ToolCallingMode mode)? onSelectToolMode;

  /// Modèle courant, rappelé dans la feuille `+` (la pastille vit dans
  /// l'en-tête).
  final String? modelLabel;

  /// Mode d'exécution courant, coché dans la feuille `+`.
  final String? executionModeLabel;

  /// Mode d'outils courant ; `Plan` verrouille la feuille en lecture seule.
  final String? toolModeLabel;

  /// Usage du contexte en %, rappelé dans la feuille `+`.
  final int? contextPercent;

  final VoidCallback? onTapModel;

  /// Rotation héritée : utilisée seulement si [onSelectExecutionMode] est absent.
  final VoidCallback? onCycleMode;

  /// Rotation héritée : utilisée seulement si [onSelectToolMode] est absent.
  final VoidCallback? onToggleToolMode;

  final VoidCallback? onTapContext;
  final VoidCallback onSend;
  final VoidCallback onStop;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
        child: Container(
          decoration: BoxDecoration(
            color: cs.surface,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: cs.outline.withValues(alpha: 0.8)),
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

              // Au repos : + · champ · micro · envoyer. À la frappe : le champ passe sur
// sa propre ligne et les contrôles (+ · modèle · micro · envoyer) glissent en
// dessous, dans la même carte arrondie, comme une barre de saisie moderne.
              _ComposerInputBar(
                controller: controller,
                isStreaming: isStreaming,
                isListening: isListening,
                modelLabel: modelLabel,
                onOpenTools: () => _openToolsSheet(context),
                onTapModel: onTapModel,
                onToggleVoice: onToggleVoice,
                onSend: onSend,
                onStop: onStop,
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Feuille unique du `+` : pièces jointes, modes, MCP, modèle, contexte.
  Future<void> _openToolsSheet(BuildContext context) async {
    final pct = (contextPercent ?? 0).clamp(0, 100);
    final planActive = toolModeLabel == ToolCallingMode.plan.label;
    final action = await showNoklyrSheet<String>(
      context: context,
      builder: (ctx) {
        final cs = Theme.of(ctx).colorScheme;
        Widget section(String title) => Padding(
          padding: const EdgeInsets.only(top: 12, bottom: 4),
          child: Text(
            title,
            style: NoklyrTheme.monoStyle(ctx, fontSize: 9.5).copyWith(
              color: cs.onSurfaceVariant,
              letterSpacing: 0.8,
              fontWeight: FontWeight.w600,
            ),
          ),
        );
        Widget choice(String label, bool selected, String value) => ChoiceChip(
          label: Text(label),
          selected: selected,
          onSelected: (_) => Navigator.pop(ctx, value),
        );
        return SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Options du message',
                style: Theme.of(ctx).textTheme.titleMedium,
              ),
              section('PIÈCES JOINTES'),
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.image_outlined, size: 20),
                title: const Text('Image'),
                onTap: () => Navigator.pop(ctx, 'image'),
              ),
              ListTile(
                key: const Key('composer-attach'),
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.attach_file, size: 20),
                title: const Text('Fichier'),
                onTap: () => Navigator.pop(ctx, 'file'),
              ),
              if (onToggleVoice != null)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    isListening ? Icons.mic_rounded : Icons.mic_none_rounded,
                    size: 20,
                  ),
                  title: Text(
                    isListening ? 'Arrêter la dictée' : 'Dictée vocale',
                  ),
                  onTap: () => Navigator.pop(ctx, 'voice'),
                ),
              if (onSelectExecutionMode != null || onCycleMode != null) ...[
                section('MODE D’EXÉCUTION'),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final mode in const [
                      AgentExecutionMode.auto,
                      AgentExecutionMode.policy,
                      AgentExecutionMode.ask,
                    ])
                      choice(
                        mode.label,
                        !planActive && executionModeLabel == mode.label,
                        'exec:${mode.name}',
                      ),
                    // Le mode Plan est persisté comme mode d'outils (lecture
                    // seule) : il partage donc la liste d'exécution.
                    choice(
                      ToolCallingMode.plan.label,
                      planActive,
                      'exec:${ToolCallingMode.plan.name}',
                    ),
                  ],
                ),
              ],
              if (onSelectToolMode != null || onToggleToolMode != null) ...[
                section('MODE D’OUTILS'),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final mode in const [
                      ToolCallingMode.fileDriven,
                      ToolCallingMode.code,
                      ToolCallingMode.classic,
                    ])
                      choice(
                        mode.label,
                        toolModeLabel == mode.label,
                        'tool:${mode.name}',
                      ),
                  ],
                ),
              ],
              const Divider(height: 20),
              if (onOpenMcp != null)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.hub_outlined, size: 20),
                  title: const Text('Serveurs MCP'),
                  onTap: () => Navigator.pop(ctx, 'mcp'),
                ),
              if (onTapModel != null && modelLabel != null)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.memory, size: 20),
                  title: Text('Modèle · $modelLabel'),
                  onTap: () => Navigator.pop(ctx, 'model'),
                ),
              if (onTapContext != null)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.donut_large, size: 20),
                  title: Text('Contexte · $pct%'),
                  onTap: () => Navigator.pop(ctx, 'context'),
                ),
            ],
          ),
        );
      },
    );
    if (action == null) return;
    switch (action) {
      case 'image':
        (onPickImage ?? onPickAttachment)();
      case 'file':
        onPickAttachment();
      case 'voice':
        onToggleVoice?.call();
      case 'mcp':
        onOpenMcp?.call();
      case 'model':
        onTapModel?.call();
      case 'context':
        onTapContext?.call();
      case 'exec:plan':
        if (onSelectToolMode != null) {
          onSelectToolMode!(ToolCallingMode.plan);
        } else {
          onToggleToolMode?.call();
        }
      case final String value when value.startsWith('exec:'):
        final select = onSelectExecutionMode;
        if (select != null) {
          select(AgentExecutionMode.fromName(value.substring(5)));
        } else {
          onCycleMode?.call();
        }
      case final String value when value.startsWith('tool:'):
        final select = onSelectToolMode;
        if (select != null) {
          select(ToolCallingMode.fromName(value.substring(5)));
        } else {
          onToggleToolMode?.call();
        }
    }
  }
}

class _ComposerIconButton extends StatelessWidget {
  const _ComposerIconButton({
    super.key,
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
          width: 34,
          height: 32,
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

/// Zone de saisie du composer.
///
/// Deux états, même carte :
/// - **repos** (champ vide, non focalisé) : une rangée `+ · champ · micro · ➤` ;
/// - **frappe** (focalisé ou texte non vide) : le champ prend sa ligne, les
///   contrôles passent en dessous (`+`, pastille modèle, micro, envoyer) — le
///   composer ne rétrécit jamais la timeline à la frappe.
class _ComposerInputBar extends StatefulWidget {
  const _ComposerInputBar({
    required this.controller,
    required this.isStreaming,
    required this.isListening,
    required this.modelLabel,
    required this.onOpenTools,
    required this.onTapModel,
    required this.onToggleVoice,
    required this.onSend,
    required this.onStop,
  });

  final TextEditingController controller;
  final bool isStreaming;
  final bool isListening;
  final String? modelLabel;
  final VoidCallback onOpenTools;
  final VoidCallback? onTapModel;
  final VoidCallback? onToggleVoice;
  final VoidCallback onSend;
  final VoidCallback onStop;

  @override
  State<_ComposerInputBar> createState() => _ComposerInputBarState();
}

class _ComposerInputBarState extends State<_ComposerInputBar> {
  final FocusNode _focus = FocusNode();
  bool _writing = false;

  @override
  void initState() {
    super.initState();
    _focus.addListener(_sync);
    widget.controller.addListener(_sync);
  }

  @override
  void didUpdateWidget(_ComposerInputBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_sync);
      widget.controller.addListener(_sync);
    }
    _sync();
  }

  @override
  void dispose() {
    widget.controller.removeListener(_sync);
    _focus.dispose();
    super.dispose();
  }

  void _sync() {
    final writing =
        _focus.hasFocus || widget.controller.text.trim().isNotEmpty;
    if (writing != _writing && mounted) setState(() => _writing = writing);
  }

  Widget _field(ColorScheme cs) {
    return TextField(
      controller: widget.controller,
      focusNode: _focus,
      minLines: 1,
      maxLines: 6,
      textInputAction: TextInputAction.newline,
      textCapitalization: TextCapitalization.sentences,
      style: TextStyle(fontSize: 14, color: cs.onSurface),
      decoration: InputDecoration(
        hintText: 'Votre message',
        hintStyle: TextStyle(fontSize: 14, color: cs.onSurfaceVariant),
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
        isDense: true,
        contentPadding: const EdgeInsets.fromLTRB(8, 9, 8, 9),
      ),
    );
  }

  Widget _sendButton() => _ComposerIconButton(
    key: const Key('composer-send'),
    tooltip: widget.isStreaming ? 'Arrêter' : 'Envoyer',
    icon: widget.isStreaming ? Icons.stop_rounded : Icons.arrow_upward_rounded,
    highlighted: !widget.isStreaming,
    onPressed: widget.isStreaming ? widget.onStop : widget.onSend,
  );

  Widget? _voiceButton() {
    final voice = widget.onToggleVoice;
    if (voice == null) return null;
    return _ComposerIconButton(
      key: const Key('composer-voice'),
      tooltip: widget.isListening ? 'Arrêter la dictée' : 'Dictée vocale',
      icon: widget.isListening ? Icons.mic_rounded : Icons.mic_none_rounded,
      highlighted: widget.isListening,
      onPressed: voice,
    );
  }

  Widget _modelPill(ColorScheme cs) {
    final label = widget.modelLabel;
    if (label == null || label.isEmpty) return const SizedBox.shrink();
    return Flexible(
      child: Tooltip(
        message: 'Modèle et assistant',
        child: InkWell(
          key: const Key('composer-model'),
          borderRadius: BorderRadius.circular(14),
          onTap: widget.onTapModel ?? widget.onOpenTools,
          child: Container(
            margin: const EdgeInsets.only(left: 8),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: BoxDecoration(
              color: cs.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: cs.outline.withValues(alpha: 0.6)),
            ),
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final voice = _voiceButton();

    if (!_writing) {
      // Repos : une seule rangée, le champ occupe l'espace libre.
      return Padding(
        padding: const EdgeInsets.fromLTRB(6, 5, 6, 5),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            _ComposerIconButton(
              key: const Key('composer-plus'),
              tooltip: 'Pièces jointes, modes et MCP',
              icon: Icons.add_rounded,
              onPressed: widget.onOpenTools,
            ),
            const SizedBox(width: 2),
            Expanded(child: _field(cs)),
            if (voice != null) ...[const SizedBox(width: 4), voice],
            const SizedBox(width: 4),
            _sendButton(),
          ],
        ),
      );
    }

    // Frappe : champ sur sa ligne, contrôles en dessous.
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 4, 6, 6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 2, 4, 0),
            child: _field(cs),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              _ComposerIconButton(
                key: const Key('composer-plus'),
                tooltip: 'Pièces jointes, modes et MCP',
                icon: Icons.add_rounded,
                onPressed: widget.onOpenTools,
              ),
              _modelPill(cs),
              const Spacer(),
              if (voice != null) ...[voice, const SizedBox(width: 6)],
              _sendButton(),
            ],
          ),
        ],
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
                    isMaskCompaction(widget.message)
                        ? 'Tool outputs pruned · zero-LLM save ${_open ? '▴' : '▾'}'
                        : 'Context compacted · earlier turns summarized ${_open ? '▴' : '▾'}',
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
              child: EditorialProse(
                text: widget.message.content,
                baseFontSize: 12.5,
                textColor: cs.onSurfaceVariant,
              ),
            ),
        ],
      ),
    );
  }
}