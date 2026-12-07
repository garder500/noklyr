import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/repositories/nodes_repository.dart';
import 'package:noklyr/data/services/ssh_service.dart';
import 'package:noklyr/data/services/ssh_session_manager.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/l10n/locale_controller.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/features/nodes/view_models/nodes_view_model.dart';
import 'package:noklyr/ui/features/nodes/views/tofu_dialog.dart';
import 'package:xterm/xterm.dart';

/// Multi-session interactive SSH Terminal with mobile accessory bar & snippets drawer.
class SshTerminalView extends StatefulWidget {
  const SshTerminalView({
    super.key,
    required this.initialNode,
    required this.nodesViewModel,
    required this.repository,
    required this.sessionManager,
  });

  final SshNode initialNode;
  final NodesViewModel nodesViewModel;
  final NodesRepository repository;
  final SshSessionManager sessionManager;

  @override
  State<SshTerminalView> createState() => _SshTerminalViewState();
}

class _SshTerminalViewState extends State<SshTerminalView> {
  late String _activeNodeId;
  bool _connecting = false;
  String? _error;
  double _fontSize = 12;
  bool _ctrlArmed = false;
  bool _showSnippets = false;
  bool _started = false;
  List<SshSnippet> _snippets = const [];

  @override
  void initState() {
    super.initState();
    _activeNodeId = widget.initialNode.id;
    _loadSnippets(_activeNodeId);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      _ensureConnected(widget.initialNode);
    }
  }

  Future<void> _loadSnippets(String nodeId) async {
    final list = await widget.repository.listSnippetsForNode(nodeId);
    if (mounted) {
      setState(() => _snippets = list);
    }
  }

  Future<void> _ensureConnected(
    SshNode node, {
    String? trustFingerprint,
    String? jumpTrustFingerprint,
  }) async {
    if (widget.sessionManager.hasSession(node.id)) return;

    final notTrustedMsg = context.tr(
      'Connexion annulée (clé hôte non approuvée).',
      'Connection cancelled (host key not trusted).',
    );
    final mismatchMsg = context.tr(
      'Connexion bloquée : empreinte SSH incompatible.',
      'Connection blocked: SSH host key mismatch.',
    );

    setState(() {
      _connecting = true;
      _error = null;
    });

    try {
      final ctx = await widget.repository.resolveConnectionContext(node);
      final result = await widget.sessionManager.openOrReuse(
        ctx.node,
        key: ctx.key,
        trustFingerprint: trustFingerprint,
        jumpNode: ctx.jumpNode,
        jumpKey: ctx.jumpKey,
        jumpTrustFingerprint: jumpTrustFingerprint,
      );

      if (result.verifiedJumpFingerprint != null &&
          result.verifiedJumpFingerprint!.isNotEmpty &&
          ctx.jumpNode != null &&
          result.verifiedJumpFingerprint != ctx.jumpNode!.hostKeyFingerprint) {
        await widget.nodesViewModel.updateNode(
          ctx.jumpNode!
              .copyWith(hostKeyFingerprint: result.verifiedJumpFingerprint),
        );
      }

      if (result.verifiedFingerprint != null &&
          result.verifiedFingerprint!.isNotEmpty &&
          result.verifiedFingerprint != node.hostKeyFingerprint) {
        await widget.nodesViewModel.updateNode(
          node.copyWith(hostKeyFingerprint: result.verifiedFingerprint),
        );
      }
    } on HostKeyFirstSeenException catch (e) {
      if (!mounted) return;
      final trusted = await showTofuFirstSeenDialog(context, e);
      if (trusted && mounted) {
        await _ensureConnected(
          node,
          trustFingerprint: e.isJumpHost ? trustFingerprint : e.fingerprint,
          jumpTrustFingerprint:
              e.isJumpHost ? e.fingerprint : jumpTrustFingerprint,
        );
        return;
      }
      setState(() => _error = notTrustedMsg);
    } on HostKeyMismatchException catch (e) {
      if (!mounted) return;
      final accept = await showTofuMismatchDialog(context, e);
      if (accept && mounted) {
        await _ensureConnected(
          node,
          trustFingerprint:
              e.isJumpHost ? trustFingerprint : e.actualFingerprint,
          jumpTrustFingerprint:
              e.isJumpHost ? e.actualFingerprint : jumpTrustFingerprint,
        );
        return;
      }
      setState(() => _error = mismatchMsg);
    } catch (e) {
      if (mounted) {
        setState(() => _error = e.toString());
      }
    } finally {
      if (mounted) {
        setState(() => _connecting = false);
      }
    }
  }

  void _sendRaw(String data) {
    final session = widget.sessionManager.sessionFor(_activeNodeId);
    if (session == null) return;
    if (_ctrlArmed && data.length == 1) {
      final code = data.toUpperCase().codeUnitAt(0) - 64;
      if (code >= 1 && code <= 26) {
        session.sendBytes([code]);
        setState(() => _ctrlArmed = false);
        return;
      }
    }
    session.sendText(data);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return ListenableBuilder(
      listenable: widget.sessionManager,
      builder: (context, _) {
        final sessions = widget.sessionManager.activeSessions;
        final activeSession = widget.sessionManager.sessionFor(_activeNodeId);

        final termTheme = TerminalTheme(
          cursor: cs.onSurface,
          selection: cs.onSurface.withValues(alpha: 0.25),
          foreground: cs.onSurface,
          background: Theme.of(context).scaffoldBackgroundColor,
          black: isDark ? const Color(0xFF0B0D10) : const Color(0xFF1F2329),
          red: const Color(0xFFF87171),
          green: const Color(0xFF4ADE80),
          yellow: const Color(0xFFFBBF24),
          blue: const Color(0xFF60A5FA),
          magenta: const Color(0xFFC084FC),
          cyan: const Color(0xFF22D3EE),
          white: const Color(0xFFF3F5F7),
          brightBlack: const Color(0xFF5D6675),
          brightRed: const Color(0xFFFCA5A5),
          brightGreen: const Color(0xFF86EFAC),
          brightYellow: const Color(0xFFFDE68A),
          brightBlue: const Color(0xFF93C5FD),
          brightMagenta: const Color(0xFFD8B4FE),
          brightCyan: const Color(0xFF67E8F9),
          brightWhite: const Color(0xFFFFFFFF),
          searchHitBackground: const Color(0xFFFBBF24),
          searchHitBackgroundCurrent: const Color(0xFF4ADE80),
          searchHitForeground: const Color(0xFF0B0D10),
        );

        // SafeArea-exempt: terminal plein ecran volontaire (scrollback sous la barre de gestes)
        return Scaffold(
          appBar: AppBar(
            titleSpacing: 0,
            title: SizedBox(
              height: 36,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  if (sessions.isEmpty)
                    Center(
                      child: Text(
                        widget.initialNode.label,
                        style: NoklyrTheme.monoStyle(context, fontSize: 13)
                            .copyWith(color: cs.onSurface),
                      ),
                    ),
                  for (final s in sessions)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: InputChip(
                        selected: s.node.id == _activeNodeId,
                        label: Text(
                          s.node.label,
                          style: NoklyrTheme.monoStyle(context, fontSize: 11)
                              .copyWith(color: cs.onSurface),
                        ),
                        onSelected: (_) {
                          setState(() => _activeNodeId = s.node.id);
                          _loadSnippets(s.node.id);
                        },
                        onDeleted: () async {
                          await widget.sessionManager.closeSession(s.node.id);
                          if (!context.mounted) return;
                          final remaining =
                              widget.sessionManager.activeSessions;
                          if (remaining.isEmpty) {
                            Navigator.of(context).pop();
                          } else {
                            setState(
                              () => _activeNodeId = remaining.first.node.id,
                            );
                          }
                        },
                      ),
                    ),
                ],
              ),
            ),
            actions: [
              IconButton(
                tooltip: context.tr(
                  'Réduire la taille de police',
                  'Decrease font size',
                ),
                onPressed: () => setState(
                  () => _fontSize = (_fontSize - 1).clamp(9, 20),
                ),
                icon: const Icon(Icons.text_decrease, size: 18),
              ),
              IconButton(
                tooltip: context.tr(
                  'Augmenter la taille de police',
                  'Increase font size',
                ),
                onPressed: () => setState(
                  () => _fontSize = (_fontSize + 1).clamp(9, 20),
                ),
                icon: const Icon(Icons.text_increase, size: 18),
              ),
            ],
          ),
          body: Column(
            children: [
              Expanded(
                child: _connecting
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const CircularProgressIndicator(strokeWidth: 2),
                            const SizedBox(height: 12),
                            Text(
                              context.tr(
                                'Connexion à ${widget.initialNode.endpointDisplay}...',
                                'Connecting to ${widget.initialNode.endpointDisplay}...',
                              ),
                              style: NoklyrTheme.monoStyle(context),
                            ),
                          ],
                        ),
                      )
                    : _error != null
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    _error!,
                                    textAlign: TextAlign.center,
                                    style: NoklyrTheme.monoStyle(context)
                                        .copyWith(color: cs.error),
                                  ),
                                  const SizedBox(height: 16),
                                  FilledButton(
                                    onPressed: () =>
                                        _ensureConnected(widget.initialNode),
                                    child: Text(context.l10n.actionRetry),
                                  ),
                                ],
                              ),
                            ),
                          )
                        : activeSession == null
                            ? Center(
                                child: Text(
                                  context.tr(
                                    'Aucune session active',
                                    'No active session',
                                  ),
                                ),
                              )
                            : TerminalView(
                                activeSession.terminal,
                                theme: termTheme,
                                textStyle: TerminalStyle(
                                  fontFamily: NoklyrTheme.monoFontFamily,
                                  fontSize: _fontSize,
                                ),
                                autofocus: true,
                              ),
              ),

              // Optional Snippets Drawer inside Terminal
              if (_showSnippets)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: cs.surfaceContainerHighest,
                    border: Border(top: BorderSide(color: cs.outline)),
                  ),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: _snippets
                        .map(
                          (sn) => ActionChip(
                            label: Text(
                              sn.name,
                              style: NoklyrTheme.monoStyle(context, fontSize: 11)
                                  .copyWith(color: cs.onSurface),
                            ),
                            onPressed: () {
                              activeSession?.sendText('${sn.command}\n');
                              setState(() => _showSnippets = false);
                            },
                          ),
                        )
                        .toList(),
                  ),
                ),

              // Sticky Mobile Accessory Bar
              SafeArea(
                top: false,
                child: Container(
                  height: 44,
                  decoration: BoxDecoration(
                    color: cs.surface,
                    border: Border(top: BorderSide(color: cs.outline)),
                  ),
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 6,
                    ),
                    children: [
                      _AccessoryKey(
                        label: 'Esc',
                        onTap: () => _sendRaw('\x1b'),
                      ),
                      _AccessoryKey(
                        label: 'Tab',
                        onTap: () => _sendRaw('\t'),
                      ),
                      _AccessoryKey(
                        label: 'Ctrl',
                        active: _ctrlArmed,
                        onTap: () => setState(() => _ctrlArmed = !_ctrlArmed),
                      ),
                      _AccessoryKey(
                        label: '^C',
                        onTap: () => activeSession?.sendBytes([3]),
                      ),
                      _AccessoryKey(
                        label: '↑',
                        onTap: () => _sendRaw('\x1b[A'),
                      ),
                      _AccessoryKey(
                        label: '↓',
                        onTap: () => _sendRaw('\x1b[B'),
                      ),
                      _AccessoryKey(
                        label: '←',
                        onTap: () => _sendRaw('\x1b[D'),
                      ),
                      _AccessoryKey(
                        label: '→',
                        onTap: () => _sendRaw('\x1b[C'),
                      ),
                      _AccessoryKey(
                        label: '|',
                        onTap: () => _sendRaw('|'),
                      ),
                      _AccessoryKey(
                        label: '/',
                        onTap: () => _sendRaw('/'),
                      ),
                      _AccessoryKey(
                        label: '~',
                        onTap: () => _sendRaw('~'),
                      ),
                      _AccessoryKey(
                        label: 'Snippets',
                        active: _showSnippets,
                        onTap: () =>
                            setState(() => _showSnippets = !_showSnippets),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _AccessoryKey extends StatelessWidget {
  const _AccessoryKey({
    required this.label,
    required this.onTap,
    this.active = false,
  });

  final String label;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: active ? cs.primary : cs.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: cs.outline),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontFamily: NoklyrTheme.monoFontFamily,
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: active ? cs.onPrimary : cs.onSurface,
            ),
          ),
        ),
      ),
    );
  }
}
