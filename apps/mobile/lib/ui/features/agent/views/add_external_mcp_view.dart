import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/services/external_mcp_client.dart';
import 'package:noklyr/data/services/mlkit_tools_service.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/core/widgets/noklyr_error_banner.dart';
import 'package:noklyr/ui/features/agent/view_models/agent_view_model.dart';

enum _McpAuthMode { none, bearer, headers }

class _HeaderEntry {
  _HeaderEntry({String key = '', String value = ''})
    : keyCtrl = TextEditingController(text: key),
      valueCtrl = TextEditingController(text: value);

  final TextEditingController keyCtrl;
  final TextEditingController valueCtrl;

  void dispose() {
    keyCtrl.dispose();
    valueCtrl.dispose();
  }
}

/// Full-screen Antigravity / Claude Code-style MCP Server configuration view:
/// - Optional auth (no token required by default)
/// - Live `Test & Detect` probe (auto-detects server name, 401/OAuth requirements & tools)
/// - Full multi-row Custom Headers editor
/// - One-tap `mcpServers` JSON paste/import
class AddExternalMcpView extends StatefulWidget {
  const AddExternalMcpView({super.key, required this.viewModel, this.existing});

  final AgentViewModel viewModel;
  final ExternalMcpServer? existing;

  @override
  State<AddExternalMcpView> createState() => _AddExternalMcpViewState();
}

class _AddExternalMcpViewState extends State<AddExternalMcpView> {
  final _labelCtrl = TextEditingController();
  final _urlCtrl = TextEditingController();
  final _bearerCtrl = TextEditingController();
  final _jsonImportCtrl = TextEditingController();
  final List<_HeaderEntry> _headers = [];

  _McpAuthMode _authMode = _McpAuthMode.none;
  ToolPolicy _policy = ToolPolicy.confirm;
  bool _obscureBearer = true;
  bool _showJsonImport = false;
  bool _probing = false;
  bool _saving = false;
  McpProbeResult? _probeResult;
  String? _error;

  bool get _isEditing => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    if (existing != null) {
      _labelCtrl.text = existing.label;
      _urlCtrl.text = existing.url;
      _policy = existing.defaultPolicy;
      final parsed = ExternalMcpClient.parseStoredHeaders(existing.authHeader);
      if (parsed.isEmpty) {
        _authMode = _McpAuthMode.none;
      } else if (parsed.length == 1 &&
          parsed.keys.first.toLowerCase() == 'authorization' &&
          parsed.values.first.startsWith('Bearer ')) {
        _authMode = _McpAuthMode.bearer;
        _bearerCtrl.text = parsed.values.first.substring('Bearer '.length);
      } else {
        _authMode = _McpAuthMode.headers;
        for (final entry in parsed.entries) {
          _headers.add(_HeaderEntry(key: entry.key, value: entry.value));
        }
      }
    }
    if (_headers.isEmpty) {
      _headers.add(_HeaderEntry(key: 'X-API-Key'));
    }
  }

  @override
  void dispose() {
    _labelCtrl.dispose();
    _urlCtrl.dispose();
    _bearerCtrl.dispose();
    _jsonImportCtrl.dispose();
    for (final h in _headers) {
      h.dispose();
    }
    super.dispose();
  }

  String? _serializeAuthHeader() {
    switch (_authMode) {
      case _McpAuthMode.none:
        return null;
      case _McpAuthMode.bearer:
        final token = _bearerCtrl.text.trim();
        return token.isEmpty ? null : token;
      case _McpAuthMode.headers:
        final map = <String, String>{};
        for (final h in _headers) {
          final k = h.keyCtrl.text.trim();
          final v = h.valueCtrl.text.trim();
          if (k.isNotEmpty && v.isNotEmpty) {
            map[k] = v;
          }
        }
        return map.isEmpty ? null : jsonEncode(map);
    }
  }

  String _deriveLabelFromUrl(String rawUrl) {
    final uri = Uri.tryParse(rawUrl.trim());
    if (uri == null || uri.host.isEmpty) return 'mcp-server';
    final host = uri.host
        .replaceFirst(RegExp(r'^mcp\.'), '')
        .replaceFirst(RegExp(r'^api\.'), '');
    final parts = host.split('.');
    return parts.length >= 2 ? parts.first : host;
  }

  void _importJsonSnippet() {
    final raw = _jsonImportCtrl.text.trim();
    if (raw.isEmpty) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('Expected a JSON object');
      }

      String? label;
      Map<String, dynamic> cfg = decoded;

      // Support {"mcpServers": {"name": {"url": ..., "headers": ...}}}
      if (decoded['mcpServers'] is Map<String, dynamic>) {
        final servers = decoded['mcpServers'] as Map<String, dynamic>;
        if (servers.isNotEmpty) {
          label = servers.keys.first;
          final firstVal = servers.values.first;
          if (firstVal is Map<String, dynamic>) {
            cfg = firstVal;
          }
        }
      } else if (decoded['url'] == null &&
          decoded['serverUrl'] == null &&
          decoded.values.firstOrNull is Map<String, dynamic>) {
        // Support {"my-server": {"url": ..., "headers": ...}}
        label = decoded.keys.first;
        cfg = decoded.values.first as Map<String, dynamic>;
      }

      final url = (cfg['url'] ?? cfg['serverUrl'] ?? cfg['httpUrl'])
          ?.toString();
      if (url == null || url.trim().isEmpty) {
        throw const FormatException('No "url" or "serverUrl" field found');
      }

      setState(() {
        _error = null;
        _urlCtrl.text = url.trim();
        if (label != null && label.trim().isNotEmpty) {
          _labelCtrl.text = label.trim();
        }
        final headersObj = cfg['headers'];
        if (headersObj is Map && headersObj.isNotEmpty) {
          for (final h in _headers) {
            h.dispose();
          }
          _headers.clear();
          for (final entry in headersObj.entries) {
            _headers.add(
              _HeaderEntry(
                key: entry.key.toString(),
                value: entry.value?.toString() ?? '',
              ),
            );
          }
          _authMode = _McpAuthMode.headers;
        } else {
          _authMode = _McpAuthMode.none;
        }
        _showJsonImport = false;
      });
    } catch (e) {
      setState(() => _error = 'JSON import failed: $e');
    }
  }

  Future<void> _scanQrMcp() async {
    final mlKit = MlKitToolsService();
    setState(() => _error = null);
    try {
      final path = await mlKit.capturePhoto();
      if (path == null) return;
      final codes = await mlKit.scanBarcodeFromFile(path);
      if (codes.isEmpty) {
        if (mounted) setState(() => _error = 'No QR code detected.');
        return;
      }
      final raw = codes.first.rawValue.trim();
      if (raw.startsWith('{')) {
        _jsonImportCtrl.text = raw;
        _importJsonSnippet();
      } else {
        setState(() => _urlCtrl.text = raw);
      }
      await _probe();
    } catch (e) {
      if (mounted) setState(() => _error = 'QR scan failed: $e');
    }
  }

  Future<void> _probe() async {
    final url = _urlCtrl.text.trim();
    if (url.isEmpty) {
      setState(() => _error = 'Enter an MCP Server URL first.');
      return;
    }
    setState(() {
      _probing = true;
      _error = null;
      _probeResult = null;
    });
    try {
      final res = await widget.viewModel.probeExternalMcpServer(
        url: url,
        authHeader: _serializeAuthHeader(),
      );
      if (!mounted) return;
      setState(() {
        _probeResult = res;
        if (_labelCtrl.text.trim().isEmpty) {
          _labelCtrl.text =
              (res.serverName != null && res.serverName!.trim().isNotEmpty)
              ? res.serverName!.trim()
              : _deriveLabelFromUrl(url);
        }
      });
    } catch (e) {
      if (mounted) {
        setState(() => _error = e.toString());
      }
    } finally {
      if (mounted) setState(() => _probing = false);
    }
  }

  Future<void> _save() async {
    final url = _urlCtrl.text.trim();
    if (url.isEmpty) {
      setState(() => _error = 'MCP Server URL is required.');
      return;
    }
    final label = _labelCtrl.text.trim().isNotEmpty
        ? _labelCtrl.text.trim()
        : _deriveLabelFromUrl(url);
    final authHeader = _serializeAuthHeader();

    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      if (_isEditing) {
        var updated = widget.existing!.copyWith(
          label: label,
          url: url,
          authHeader: authHeader ?? '',
          defaultPolicy: _policy,
        );
        if (_probeResult != null && _probeResult!.tools.isNotEmpty) {
          updated = updated.copyWith(
            cachedToolsJson: jsonEncode(_probeResult!.tools),
            lastSyncedAt: DateTime.now(),
          );
        }
        await widget.viewModel.updateExternalMcpServer(updated);
      } else {
        await widget.viewModel.addExternalMcpServer(
          label: label,
          url: url,
          authHeader: authHeader,
          defaultPolicy: _policy,
          discoveredTools: _probeResult?.tools,
        );
      }
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: Text(_isEditing ? 'Edit MCP Server' : 'Add MCP Server'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton(
              onPressed: _saving ? null : _save,
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 8,
                ),
                minimumSize: Size.zero,
              ),
              child: Text(_saving ? '...' : 'Save'),
            ),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 32),
          children: [
            // Scan QR shortcut (ML Kit)
            OutlinedButton.icon(
              onPressed: _probing ? null : _scanQrMcp,
              icon: const Icon(Icons.qr_code_scanner, size: 16),
              label: const Text('Scan MCP QR (ML Kit)'),
            ),
            const SizedBox(height: 10),

            // Quick JSON Paste / Import (Claude Code / Antigravity format)
            Card(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () =>
                        setState(() => _showJsonImport = !_showJsonImport),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.data_object,
                            size: 16,
                            color: cs.onSurfaceVariant,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Paste MCP JSON (Claude / Antigravity)',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                                color: cs.onSurface,
                              ),
                            ),
                          ),
                          Icon(
                            _showJsonImport
                                ? Icons.keyboard_arrow_up
                                : Icons.keyboard_arrow_down,
                            size: 18,
                            color: cs.onSurfaceVariant,
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (_showJsonImport)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          TextField(
                            controller: _jsonImportCtrl,
                            maxLines: 5,
                            style: NoklyrTheme.monoStyle(
                              context,
                              fontSize: 11,
                            ).copyWith(color: cs.onSurface),
                            decoration: const InputDecoration(
                              hintText: '{"mcpServers": {"my-mcp": {"url": "https://...", "headers": {"X-API-Key": "..."}}}}',
                            ),
                          ),
                          const SizedBox(height: 8),
                          OutlinedButton(
                            onPressed: _importJsonSnippet,
                            child: const Text('Parse & Fill Fields'),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),

            const SizedBox(height: 14),

            // Endpoint & Live Auto-Detect
            Text(
              'ENDPOINT & AUTO-DETECT',
              style: NoklyrTheme.monoStyle(context, fontSize: 10),
            ),
            const SizedBox(height: 8),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      controller: _urlCtrl,
                      keyboardType: TextInputType.url,
                      style: NoklyrTheme.monoStyle(
                        context,
                        fontSize: 12,
                      ).copyWith(color: cs.onSurface),
                      decoration: const InputDecoration(
                        labelText: 'MCP Server URL',
                        hintText: 'https://mcp.example.com/mcp',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _labelCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Label (auto-detected if empty)',
                        hintText: 'context7 / linear / noklyr-vps',
                      ),
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: _probing ? null : _probe,
                      icon: _probing
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.radar_outlined, size: 16),
                      label: Text(
                        _probing
                            ? 'Probing server & tools...'
                            : 'Test & Detect Tools',
                      ),
                    ),
                  ],
                ),
              ),
            ),

            if (_error != null) ...[
              const SizedBox(height: 12),
              NoklyrErrorBanner(
                message: _error!,
                onDismiss: () => setState(() => _error = null),
              ),
            ],

            if (_probeResult != null) ...[
              const SizedBox(height: 12),
              _ProbeResultCard(
                result: _probeResult!,
                onConfigureBearer: () =>
                    setState(() => _authMode = _McpAuthMode.bearer),
                onConfigureHeaders: () =>
                    setState(() => _authMode = _McpAuthMode.headers),
              ),
            ],

            const SizedBox(height: 16),

            // Optional Authentication & Custom Headers
            Text(
              'AUTHENTICATION (OPTIONAL)',
              style: NoklyrTheme.monoStyle(context, fontSize: 10),
            ),
            const SizedBox(height: 8),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SegmentedButton<_McpAuthMode>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(
                          value: _McpAuthMode.none,
                          label: Text('None', maxLines: 1),
                        ),
                        ButtonSegment(
                          value: _McpAuthMode.bearer,
                          label: Text('Bearer', maxLines: 1),
                        ),
                        ButtonSegment(
                          value: _McpAuthMode.headers,
                          label: Text('Headers', maxLines: 1),
                        ),
                      ],
                      selected: {_authMode},
                      onSelectionChanged: (v) =>
                          setState(() => _authMode = v.first),
                    ),
                    const SizedBox(height: 12),
                    if (_authMode == _McpAuthMode.none)
                      Text(
                        'No token or auth header will be sent. Ideal for public, local, or Tailscale MCP servers.',
                        style: NoklyrTheme.monoStyle(context, fontSize: 11),
                      )
                    else if (_authMode == _McpAuthMode.bearer)
                      TextField(
                        controller: _bearerCtrl,
                        obscureText: _obscureBearer,
                        style: NoklyrTheme.monoStyle(
                          context,
                          fontSize: 12,
                        ).copyWith(color: cs.onSurface),
                        decoration: InputDecoration(
                          labelText: 'Bearer Token',
                          hintText: 'Sent as Authorization: Bearer <token>',
                          suffixIcon: IconButton(
                            icon: Icon(
                              _obscureBearer
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                              size: 18,
                            ),
                            onPressed: () => setState(
                              () => _obscureBearer = !_obscureBearer,
                            ),
                          ),
                        ),
                      )
                    else ...[
                      for (var i = 0; i < _headers.length; i++) ...[
                        if (i > 0) const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: cs.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: cs.outline),
                          ),
                          child: Column(
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: TextField(
                                      controller: _headers[i].keyCtrl,
                                      style: NoklyrTheme.monoStyle(
                                        context,
                                        fontSize: 12,
                                      ).copyWith(color: cs.onSurface),
                                      decoration: const InputDecoration(
                                        labelText: 'Header Name',
                                        hintText: 'X-API-Key / Authorization',
                                      ),
                                    ),
                                  ),
                                  if (_headers.length > 1) ...[
                                    const SizedBox(width: 6),
                                    IconButton(
                                      tooltip: 'Remove header',
                                      icon: const Icon(Icons.close, size: 18),
                                      onPressed: () {
                                        setState(() {
                                          _headers[i].dispose();
                                          _headers.removeAt(i);
                                        });
                                      },
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 8),
                              TextField(
                                controller: _headers[i].valueCtrl,
                                style: NoklyrTheme.monoStyle(
                                  context,
                                  fontSize: 12,
                                ).copyWith(color: cs.onSurface),
                                decoration: const InputDecoration(
                                  labelText: 'Header Value',
                                  hintText: 'Secret key or value',
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        onPressed: () =>
                            setState(() => _headers.add(_HeaderEntry())),
                        icon: const Icon(Icons.add, size: 16),
                        label: const Text('Add Custom Header'),
                      ),
                    ],
                  ],
                ),
              ),
            ),

            const SizedBox(height: 16),

            // Default Tool Policy
            Text(
              'DEFAULT TOOL EXECUTION POLICY',
              style: NoklyrTheme.monoStyle(context, fontSize: 10),
            ),
            const SizedBox(height: 8),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: SegmentedButton<ToolPolicy>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(
                      value: ToolPolicy.confirm,
                      label: Text('Confirm', maxLines: 1),
                    ),
                    ButtonSegment(
                      value: ToolPolicy.auto,
                      label: Text('Auto', maxLines: 1),
                    ),
                    ButtonSegment(
                      value: ToolPolicy.deny,
                      label: Text('Deny', maxLines: 1),
                    ),
                  ],
                  selected: {_policy},
                  onSelectionChanged: (v) => setState(() => _policy = v.first),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ProbeResultCard extends StatelessWidget {
  const _ProbeResultCard({
    required this.result,
    required this.onConfigureBearer,
    required this.onConfigureHeaders,
  });

  final McpProbeResult result;
  final VoidCallback onConfigureBearer;
  final VoidCallback onConfigureHeaders;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    if (result.requiresAuth) {
      return Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: const Color(0xFFFBBF24).withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: const Color(0xFFFBBF24).withValues(alpha: 0.45),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.lock_outline,
                  size: 16,
                  color: Color(0xFFFBBF24),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Authentication Required',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: cs.onSurface,
                    ),
                  ),
                ),
              ],
            ),
            if (result.authHint != null) ...[
              const SizedBox(height: 6),
              SelectableText(
                result.authHint!,
                style: NoklyrTheme.monoStyle(
                  context,
                  fontSize: 11,
                ).copyWith(color: cs.onSurface),
              ),
            ],
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: onConfigureBearer,
                    child: const Text('Add Bearer'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton(
                    onPressed: onConfigureHeaders,
                    child: const Text('Custom Headers'),
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    }

    final name = result.serverName ?? 'MCP Server';
    final ver = result.serverVersion != null ? ' v${result.serverVersion}' : '';
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF4ADE80).withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: const Color(0xFF4ADE80).withValues(alpha: 0.45),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.check_circle_outline,
                size: 16,
                color: Color(0xFF4ADE80),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '$name$ver · ${result.tools.length} tool(s)',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: cs.onSurface,
                  ),
                ),
              ),
            ],
          ),
          if (result.tools.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: result.tools.take(12).map((t) {
                final toolName = t['name']?.toString() ?? 'tool';
                return Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: cs.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: cs.outline),
                  ),
                  child: Text(
                    toolName,
                    style: NoklyrTheme.monoStyle(
                      context,
                      fontSize: 10.5,
                    ).copyWith(color: cs.onSurface),
                  ),
                );
              }).toList(),
            ),
            if (result.tools.length > 12) ...[
              const SizedBox(height: 6),
              Text(
                '+${result.tools.length - 12} more tool(s)',
                style: NoklyrTheme.monoStyle(context, fontSize: 10),
              ),
            ],
          ],
        ],
      ),
    );
  }
}
