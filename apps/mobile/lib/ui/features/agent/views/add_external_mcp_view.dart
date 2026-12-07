import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/services/external_mcp_client.dart';
import 'package:noklyr/data/services/mcp_oauth_models.dart';
import 'package:noklyr/data/services/mlkit_tools_service.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/l10n/locale_controller.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/core/widgets/noklyr_error_banner.dart';
import 'package:noklyr/ui/features/agent/view_models/agent_view_model.dart';
import 'package:noklyr/ui/features/agent/views/mcp_oauth_login_view.dart';
import 'package:noklyr/ui/features/agent/views/mcp_oauth_status_card.dart';

enum _McpAuthMode { none, bearer, headers, oauth }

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
  final _manualClientIdCtrl = TextEditingController();
  final _manualClientSecretCtrl = TextEditingController();
  final _manualScopesCtrl = TextEditingController();
  final List<_HeaderEntry> _headers = [];

  _McpAuthMode _authMode = _McpAuthMode.none;
  ToolPolicy _policy = ToolPolicy.confirm;
  bool _obscureBearer = true;
  bool _obscureManualSecret = true;
  bool _showJsonImport = false;
  bool _showManualOAuth = false;
  bool _probing = false;
  bool _saving = false;
  bool _oauthBusy = false;
  McpProbeResult? _probeResult;
  String? _error;

  /// Row created on the fly so the OAuth flow can store tokens before the form
  /// itself is saved. Deleted again if that flow fails or is cancelled.
  ExternalMcpServer? _draftServer;
  String? _draftServerId;

  bool get _isEditing => widget.existing != null;

  /// Latest persisted row for this form: the edited server, or the OAuth draft
  /// (refreshed after connect/disconnect) which takes precedence.
  ExternalMcpServer? get _currentServer => _draftServer ?? widget.existing;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    if (existing != null) {
      _labelCtrl.text = existing.label;
      _urlCtrl.text = existing.url;
      _policy = existing.defaultPolicy;
      final parsed = ExternalMcpClient.parseStoredHeaders(existing.authHeader);
      if (existing.oauth != null || isOAuthChallenge(existing.authHeader)) {
        _authMode = _McpAuthMode.oauth;
        if (existing.oauth != null && existing.oauth!.scopes.isNotEmpty) {
          _manualScopesCtrl.text = existing.oauth!.scopes.join(' ');
        }
      } else if (parsed.isEmpty) {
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
    _manualClientIdCtrl.dispose();
    _manualClientSecretCtrl.dispose();
    _manualScopesCtrl.dispose();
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
      case _McpAuthMode.oauth:
        // Tokens live in the OAuth columns, never in the header field.
        return null;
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
        throw FormatException(
          context.tr('Objet JSON attendu', 'Expected a JSON object'),
        );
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
        throw FormatException(
          context.tr(
            'Aucun champ "url" ou "serverUrl" trouvé',
            'No "url" or "serverUrl" field found',
          ),
        );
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
      setState(
        () => _error = context.tr(
          'Import JSON impossible : $e',
          'JSON import failed: $e',
        ),
      );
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
        if (mounted) {
          setState(
            () => _error = context.tr(
              'Aucun QR code détecté.',
              'No QR code detected.',
            ),
          );
        }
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
      if (mounted) {
        setState(
          () => _error = context.tr(
            'Échec du scan QR : $e',
            'QR scan failed: $e',
          ),
        );
      }
    }
  }

  Future<void> _probe() async {
    final url = _urlCtrl.text.trim();
    if (url.isEmpty) {
      setState(
        () => _error = context.tr(
          'Saisissez d’abord l’URL du serveur MCP.',
          'Enter an MCP Server URL first.',
        ),
      );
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
        existingServer: _authMode == _McpAuthMode.oauth ? _currentServer : null,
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
      setState(
        () => _error = context.tr(
          'L’URL du serveur MCP est obligatoire.',
          'MCP Server URL is required.',
        ),
      );
      return;
    }
    final label = _labelCtrl.text.trim().isNotEmpty
        ? _labelCtrl.text.trim()
        : _deriveLabelFromUrl(url);
    final authHeader = _serializeAuthHeader();
    final target = _currentServer;

    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      if (target != null) {
        if (_authMode != _McpAuthMode.oauth && target.oauth != null) {
          await widget.viewModel.disconnectMcpOAuth(target.id);
        }
        var updated = ExternalMcpServer(
          id: target.id,
          label: label,
          url: url,
          // OAuth tokens live in their own columns: never in authHeader.
          authHeader: _authMode == _McpAuthMode.oauth
              ? null
              : (authHeader ?? ''),
          defaultPolicy: _policy,
          cachedToolsJson: target.cachedToolsJson,
          lastSyncedAt: target.lastSyncedAt,
          createdAt: target.createdAt,
          enabled: target.enabled,
          oauth: _authMode == _McpAuthMode.oauth ? target.oauth : null,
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
          authHeader: _authMode == _McpAuthMode.oauth ? null : authHeader,
          defaultPolicy: _policy,
          discoveredTools: _probeResult?.tools,
        );
      }
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        setState(
          () => _error = context.tr(
            'Enregistrement impossible : $e',
            'Unable to save: $e',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// Creates the draft row when needed, runs the authorize page, exchanges the
  /// loopback redirect, then shows the refreshed server. Any failure deletes a
  /// draft created here so no tokenless server is left behind.
  Future<void> _connectOAuth() async {
    if (_oauthBusy) return;
    final url = _urlCtrl.text.trim();
    if (url.isEmpty) {
      setState(
        () => _error = context.tr(
          'L’URL du serveur MCP est obligatoire.',
          'MCP Server URL is required.',
        ),
      );
      return;
    }
    final label = _labelCtrl.text.trim().isNotEmpty
        ? _labelCtrl.text.trim()
        : _deriveLabelFromUrl(url);
    final challengeHint = _probeResult?.authHint;

    setState(() {
      _oauthBusy = true;
      _error = null;
      _authMode = _McpAuthMode.oauth;
    });

    var createdHere = false;
    try {
      var server = _currentServer;
      if (server == null) {
        server = await widget.viewModel.addExternalMcpServer(
          label: label,
          url: url,
          defaultPolicy: _policy,
          discoveredTools: _probeResult?.tools,
        );
        createdHere = true;
        _draftServer = server;
        _draftServerId = server.id;
      }
      // Discovery must follow the URL typed in the form, without persisting an
      // unsaved edit: the detached copy keeps the real row id for the tokens.
      final authorizeTarget = server.url == url
          ? server
          : server.copyWith(url: url);
      final manualClientId = _manualClientIdCtrl.text.trim();
      final manualClientSecret = _manualClientSecretCtrl.text.trim();
      final manualScopes = _manualScopesCtrl.text
          .split(RegExp(r'[\s,]+'))
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty)
          .toList();
      final request = await widget.viewModel.beginMcpOAuth(
        authorizeTarget,
        manualClientId: manualClientId.isEmpty ? null : manualClientId,
        manualClientSecret: manualClientSecret.isEmpty
            ? null
            : manualClientSecret,
        manualScopes: manualScopes.isEmpty ? null : manualScopes,
        wwwAuthenticate: challengeHint,
      );
      if (!mounted) return;
      final redirect = await McpOAuthLoginView.show(
        context,
        request.authorizeUrl,
      );
      if (redirect == null) {
        await _discardDraft(createdHere);
        return;
      }
      final updated = await widget.viewModel.completeMcpOAuth(
        server,
        request,
        redirect,
      );
      if (!mounted) return;
      final connected = updated ?? server;
      setState(() {
        _draftServer = connected;
        _probeResult = null;
      });
      await _probe();
      if (!mounted) return;
      final probedTools = _probeResult?.tools ?? const <Map<String, dynamic>>[];
      if (_probeResult != null &&
          !_probeResult!.requiresAuth &&
          probedTools.isNotEmpty) {
        final withTools = connected.copyWith(
          cachedToolsJson: jsonEncode(probedTools),
          lastSyncedAt: DateTime.now(),
        );
        await widget.viewModel.updateExternalMcpServer(withTools);
        if (mounted) setState(() => _draftServer = withTools);
      }
    } on McpOAuthException catch (e) {
      await _discardDraft(createdHere);
      if (mounted) {
        setState(() {
          if (e.code == 'registration_not_supported') {
            _showManualOAuth = true;
            _error = context.tr(
              'Ce serveur ne supporte pas DCR (RFC 7591). Renseignez un Client ID ci-dessous puis réessayez.',
              'This server does not support DCR (RFC 7591). Enter a Client ID below and try again.',
            );
          } else {
            _error = 'OAuth ${e.code} : ${e.message}';
          }
        });
      }
    } catch (e) {
      await _discardDraft(createdHere);
      if (mounted) {
        setState(
          () => _error = context.tr(
            'Connexion OAuth impossible : $e',
            'OAuth sign-in failed: $e',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _oauthBusy = false);
    }
  }

  Future<void> _refreshOAuth() async {
    final server = _currentServer;
    if (server == null || _oauthBusy) return;
    setState(() {
      _oauthBusy = true;
      _error = null;
    });
    try {
      await widget.viewModel.refreshMcpOAuth(server);
      final refreshed = widget.viewModel.mcpServers
          .where((s) => s.id == server.id)
          .firstOrNull;
      if (mounted) setState(() => _draftServer = refreshed ?? _draftServer);
    } on McpOAuthException catch (e) {
      if (mounted) setState(() => _error = 'OAuth ${e.code} : ${e.message}');
    } catch (e) {
      if (mounted) {
        setState(
          () => _error = context.tr(
            'Refresh OAuth impossible : $e',
            'OAuth refresh failed: $e',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _oauthBusy = false);
    }
  }

  Future<void> _disconnectOAuth() async {
    final server = _currentServer;
    if (server == null || _oauthBusy) return;
    setState(() {
      _oauthBusy = true;
      _error = null;
    });
    try {
      await widget.viewModel.disconnectMcpOAuth(server.id);
      final refreshed = widget.viewModel.mcpServers
          .where((s) => s.id == server.id)
          .firstOrNull;
      if (mounted) setState(() => _draftServer = refreshed ?? _draftServer);
    } catch (e) {
      if (mounted) {
        setState(
          () => _error = context.tr(
            'Déconnexion OAuth impossible : $e',
            'OAuth disconnect failed: $e',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _oauthBusy = false);
    }
  }

  Future<void> _discardDraft(bool createdHere) async {
    final id = _draftServerId;
    if (!createdHere || widget.existing != null || id == null) return;
    try {
      await widget.viewModel.deleteExternalMcpServer(id);
    } catch (e) {
      debugPrint('Suppression du brouillon MCP $id impossible : $e');
    }
    _draftServer = null;
    _draftServerId = null;
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      resizeToAvoidBottomInset: true,
      appBar: AppBar(
        title: Text(
          _isEditing
              ? context.tr('Modifier le serveur MCP', 'Edit MCP Server')
              : context.tr('Ajouter un serveur MCP', 'Add MCP Server'),
        ),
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
              child: Text(_saving ? '...' : context.l10n.actionSave),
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
              label: Text(
                context.tr('Scanner un QR MCP (ML Kit)', 'Scan MCP QR (ML Kit)'),
              ),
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
                              context.tr(
                                'Coller un JSON MCP (Claude / Antigravity)',
                                'Paste MCP JSON (Claude / Antigravity)',
                              ),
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
                            child: Text(
                              context.tr(
                                'Analyser & remplir les champs',
                                'Parse & fill fields',
                              ),
                            ),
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
              context.tr(
                'POINT D’ACCÈS & DÉTECTION AUTOMATIQUE',
                'ENDPOINT & AUTO-DETECT',
              ),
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
                      decoration: InputDecoration(
                        labelText: context.tr('URL du serveur MCP', 'MCP Server URL'),
                        hintText: 'https://mcp.example.com/mcp',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _labelCtrl,
                      decoration: InputDecoration(
                        labelText: context.tr(
                          'Libellé (détecté si vide)',
                          'Label (auto-detected if blank)',
                        ),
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
                            ? context.tr(
                                'Analyse du serveur & des outils…',
                                'Probing server & tools…',
                              )
                            : context.tr(
                                'Tester & détecter les outils',
                                'Test & detect tools',
                              ),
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
              McpProbeResultCard(
                result: _probeResult!,
                onConfigureBearer: () =>
                    setState(() => _authMode = _McpAuthMode.bearer),
                onConfigureHeaders: () =>
                    setState(() => _authMode = _McpAuthMode.headers),
                onConnectOAuth: _probeResult!.oauthMetadataUrl == null
                    ? null
                    : _connectOAuth,
              ),
            ],

            const SizedBox(height: 16),

            // Optional Authentication & Custom Headers
            Text(
              context.tr(
                'AUTHENTIFICATION (FACULTATIVE)',
                'AUTHENTICATION (OPTIONAL)',
              ),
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
                      style: const ButtonStyle(
                        visualDensity: VisualDensity.compact,
                        padding: WidgetStatePropertyAll(
                          EdgeInsets.symmetric(horizontal: 2),
                        ),
                      ),
                      segments: [
                        ButtonSegment(
                          value: _McpAuthMode.none,
                          label: Text(
                            context.tr('Aucune', 'None'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const ButtonSegment(
                          value: _McpAuthMode.bearer,
                          label: Text(
                            'Bearer',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        ButtonSegment(
                          value: _McpAuthMode.headers,
                          label: Text(
                            context.tr('En-têtes', 'Headers'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const ButtonSegment(
                          value: _McpAuthMode.oauth,
                          label: Text(
                            'OAuth',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                      selected: {_authMode},
                      onSelectionChanged: (v) =>
                          setState(() => _authMode = v.first),
                    ),
                    const SizedBox(height: 12),
                    if (_authMode == _McpAuthMode.none)
                      Text(
                        context.tr(
                          'Aucun jeton ni en-tête ne sera envoyé. Idéal pour les serveurs MCP publics, locaux ou Tailscale.',
                          'No token or headers will be sent. Ideal for public, local, or Tailscale MCP servers.',
                        ),
                        style: NoklyrTheme.monoStyle(context, fontSize: 11),
                      )
                    else if (_authMode == _McpAuthMode.oauth)
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          McpOAuthStatusCard(
                            server: _currentServer,
                            busy: _oauthBusy,
                            transientRefreshFailed: _currentServer != null &&
                                widget.viewModel.isMcpOAuthTransientlyFailed(
                                  _currentServer!.id,
                                ),
                            onConnect: _connectOAuth,
                            onRefresh: _refreshOAuth,
                            onReconnect: _connectOAuth,
                            onDisconnect: _disconnectOAuth,
                          ),
                          const SizedBox(height: 10),
                          InkWell(
                            borderRadius: BorderRadius.circular(8),
                            onTap: () => setState(
                              () => _showManualOAuth = !_showManualOAuth,
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 6),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      context.tr(
                                        'Configuration OAuth manuelle (sans DCR)',
                                        'Manual OAuth setup (without DCR)',
                                      ),
                                      style: NoklyrTheme.monoStyle(
                                        context,
                                        fontSize: 11,
                                      ).copyWith(color: cs.onSurfaceVariant),
                                    ),
                                  ),
                                  Icon(
                                    _showManualOAuth
                                        ? Icons.keyboard_arrow_up
                                        : Icons.keyboard_arrow_down,
                                    size: 18,
                                    color: cs.onSurfaceVariant,
                                  ),
                                ],
                              ),
                            ),
                          ),
                          if (_showManualOAuth) ...[
                            const SizedBox(height: 8),
                            TextField(
                              controller: _manualClientIdCtrl,
                              style: NoklyrTheme.monoStyle(
                                context,
                                fontSize: 12,
                              ).copyWith(color: cs.onSurface),
                              decoration: InputDecoration(
                                labelText: context.tr(
                                  'Client ID (optionnel)',
                                  'Client ID (optional)',
                                ),
                                hintText: context.tr(
                                  'Laisser vide pour DCR automatique',
                                  'Leave blank for automatic DCR',
                                ),
                              ),
                            ),
                            const SizedBox(height: 10),
                            TextField(
                              controller: _manualClientSecretCtrl,
                              obscureText: _obscureManualSecret,
                              style: NoklyrTheme.monoStyle(
                                context,
                                fontSize: 12,
                              ).copyWith(color: cs.onSurface),
                              decoration: InputDecoration(
                                labelText: context.tr(
                                  'Client Secret (optionnel)',
                                  'Client Secret (optional)',
                                ),
                                suffixIcon: IconButton(
                                  icon: Icon(
                                    _obscureManualSecret
                                        ? Icons.visibility_outlined
                                        : Icons.visibility_off_outlined,
                                    size: 18,
                                  ),
                                  onPressed: () => setState(
                                    () => _obscureManualSecret =
                                        !_obscureManualSecret,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 10),
                            TextField(
                              controller: _manualScopesCtrl,
                              style: NoklyrTheme.monoStyle(
                                context,
                                fontSize: 12,
                              ).copyWith(color: cs.onSurface),
                              decoration: InputDecoration(
                                labelText: context.tr(
                                  'Scopes (optionnel)',
                                  'Scopes (optional)',
                                ),
                                hintText: 'mcp:tools offline_access',
                              ),
                            ),
                          ],
                        ],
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
                          labelText: context.tr('Jeton Bearer', 'Bearer token'),
                          hintText: context.tr(
                            'Envoyé via Authorization: Bearer <jeton>',
                            'Sent via Authorization: Bearer <token>',
                          ),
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
                                      decoration: InputDecoration(
                                        labelText: context.tr(
                                          'Nom de l’en-tête',
                                          'Header name',
                                        ),
                                        hintText: 'X-API-Key / Authorization',
                                      ),
                                    ),
                                  ),
                                  if (_headers.length > 1) ...[
                                    const SizedBox(width: 6),
                                    IconButton(
                                      tooltip: context.tr(
                                        'Supprimer l’en-tête',
                                        'Remove header',
                                      ),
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
                                decoration: InputDecoration(
                                  labelText: context.tr(
                                    'Valeur de l’en-tête',
                                    'Header value',
                                  ),
                                  hintText: context.tr(
                                    'Clé secrète ou valeur',
                                    'Secret key or value',
                                  ),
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
                        label: Text(context.tr('Ajouter un en-tête', 'Add header')),
                      ),
                    ],
                  ],
                ),
              ),
            ),

            const SizedBox(height: 16),

            // Default Tool Policy
            Text(
              context.tr(
                'POLITIQUE D’EXÉCUTION DES OUTILS',
                'DEFAULT TOOL EXECUTION POLICY',
              ),
              style: NoklyrTheme.monoStyle(context, fontSize: 10),
            ),
            const SizedBox(height: 8),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: SegmentedButton<ToolPolicy>(
                  showSelectedIcon: false,
                  segments: [
                    ButtonSegment(
                      value: ToolPolicy.confirm,
                      label: Text(context.l10n.actionConfirm, maxLines: 1),
                    ),
                    const ButtonSegment(
                      value: ToolPolicy.auto,
                      label: Text('Auto', maxLines: 1),
                    ),
                    ButtonSegment(
                      value: ToolPolicy.deny,
                      label: Text(context.l10n.actionDeny, maxLines: 1),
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

/// Outcome of a `Test & Detect` probe. Public so widget tests can mount the
/// 401 + OAuth case without any network round-trip.
class McpProbeResultCard extends StatelessWidget {
  const McpProbeResultCard({
    super.key,
    required this.result,
    required this.onConfigureBearer,
    required this.onConfigureHeaders,
    this.onConnectOAuth,
  });

  final McpProbeResult result;
  final VoidCallback onConfigureBearer;
  final VoidCallback onConfigureHeaders;

  /// Non-null only when the probe found OAuth metadata to start a flow with.
  final VoidCallback? onConnectOAuth;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final sem = NoklyrTheme.semantic(context);

    if (result.requiresAuth) {
      return Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: sem.warningBg,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: sem.warning.withValues(alpha: 0.45)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.lock_outline, size: 16, color: sem.warning),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    context.tr(
                      'Authentification requise',
                      'Authentication required',
                    ),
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
            if (onConnectOAuth != null) ...[
              const SizedBox(height: 10),
              FilledButton.icon(
                onPressed: onConnectOAuth,
                icon: const Icon(Icons.login, size: 16),
                label: Text(
                  context.tr('Se connecter avec OAuth', 'Sign in with OAuth'),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                context.tr(
                  'Le serveur a annoncé un point d’autorisation OAuth 2.1.',
                  'Server advertised an OAuth 2.1 authorization endpoint.',
                ),
                style: NoklyrTheme.monoStyle(
                  context,
                  fontSize: 10,
                ).copyWith(color: cs.onSurfaceVariant),
              ),
            ],
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                OutlinedButton(
                  onPressed: onConfigureBearer,
                  child: Text(context.tr('Jeton Bearer', 'Bearer token')),
                ),
                OutlinedButton(
                  onPressed: onConfigureHeaders,
                  child: Text(
                    context.tr('En-têtes personnalisés', 'Custom headers'),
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
        color: sem.successBg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: sem.success.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.check_circle_outline, size: 16, color: sem.success),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  context.tr(
                    '$name$ver · ${result.tools.length} outil(s)',
                    '$name$ver · ${result.tools.length} tool(s)',
                  ),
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
                context.tr(
                  '+${result.tools.length - 12} autres outils',
                  '+${result.tools.length - 12} more tools',
                ),
                style: NoklyrTheme.monoStyle(context, fontSize: 10),
              ),
            ],
          ],
        ],
      ),
    );
  }
}
