import 'package:material_ui/material_ui.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/l10n/locale_controller.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/core/widgets/noklyr_primitives.dart';

/// Un port TCP valide (1..65535). Renvoie `null` si la valeur est bonne.
String? validateSshPort(String? raw, {String label = 'Port', bool english = false}) {
  final parsed = int.tryParse((raw ?? '').trim());
  if (parsed == null || parsed < 1 || parsed > 65535) {
    return english ? 'Invalid $label (1–65535)' : '$label invalide (1–65535)';
  }
  return null;
}

/// Durée en secondes : 0 = désactivé, plafond 24 h.
String? validateSshSeconds(
  String? raw, {
  String label = 'Durée',
  bool english = false,
}) {
  final parsed = int.tryParse((raw ?? '').trim());
  if (parsed == null || parsed < 0 || parsed > 86400) {
    return english ? 'Invalid $label (0–86400)' : '$label invalide (0–86400)';
  }
  return null;
}

bool isValidSshPort(int? port) => port != null && port >= 1 && port <= 65535;

/// Un proxy HTTP CONNECT / SOCKS5 exige un hôte ; « Aucun » n'en exige pas.
bool sshProxyNeedsHost(SshProxyKind kind) => kind != SshProxyKind.none;

bool isSshForwardValid(SshPortForward forward) {
  if (!isValidSshPort(forward.bindPort)) return false;
  if (forward.type == SshForwardType.dynamic) return true;
  if ((forward.targetHost ?? '').trim().isEmpty) return false;
  return isValidSshPort(forward.targetPort);
}

/// Panneau « Avancé » d'un nœud SSH : proxy HTTP/SOCKS5, chaîne de bastions
/// multi-sauts, redirections `-L/-R/-D`, variables d'environnement, commande de
/// démarrage, `TERM`, keepalive/timeout, agent forwarding et 2ᵉ secret (2FA).
///
/// Widget contrôlé : chaque modification émet un [SshNode] complet via
/// [onChanged]. Une valeur locale invalide (port hors 1..65535, proxy sans
/// hôte) n'est **jamais** émise : le dernier état valide est conservé et un
/// message FR s'affiche sous le champ.
class SshAdvancedSettings extends StatefulWidget {
  const SshAdvancedSettings({
    super.key,
    required this.node,
    required this.otherNodes,
    required this.onChanged,
    this.initiallyExpanded = false,
  });

  /// Nœud d'amorçage (valeurs affichées au premier rendu).
  final SshNode node;

  /// Autres nœuds proposés comme bastions (le nœud édité est exclu).
  final List<SshNode> otherNodes;

  final ValueChanged<SshNode> onChanged;
  final bool initiallyExpanded;

  @override
  State<SshAdvancedSettings> createState() => _SshAdvancedSettingsState();
}

class _SshAdvancedSettingsState extends State<SshAdvancedSettings> {
  late SshProxyKind _proxyKind;
  late final TextEditingController _proxyHost;
  late final TextEditingController _proxyPort;
  late final TextEditingController _proxyUser;
  late final TextEditingController _proxyPassword;
  late final TextEditingController _startCommand;
  late final TextEditingController _termType;
  late final TextEditingController _keepAlive;
  late final TextEditingController _connectTimeout;
  late final TextEditingController _extraPassword;

  late List<String> _chain;
  late bool _agentForwarding;
  final List<_ForwardControllers> _forwardCtrls = [];
  final List<_EnvControllers> _envCtrls = [];

  bool _obscureProxyPassword = true;
  bool _obscureExtraPassword = true;
  String? _proxyError;

  @override
  void initState() {
    super.initState();
    final node = widget.node;
    final proxy = node.proxy;
    _proxyKind = proxy?.kind ?? SshProxyKind.none;
    _proxyHost = TextEditingController(text: proxy?.host ?? '');
    _proxyPort = TextEditingController(
      text: proxy?.port == null ? '' : '${proxy!.port}',
    );
    _proxyUser = TextEditingController(text: proxy?.username ?? '');
    _proxyPassword = TextEditingController(text: proxy?.password ?? '');
    _startCommand = TextEditingController(text: node.startCommand ?? '');
    _termType = TextEditingController(text: node.termType);
    _keepAlive = TextEditingController(text: '${node.keepAliveSeconds}');
    _connectTimeout = TextEditingController(
      text: '${node.connectTimeoutSeconds}',
    );
    _extraPassword = TextEditingController(text: node.extraPassword ?? '');
    _chain = List<String>.from(node.jumpChainNodeIds);
    _agentForwarding = node.agentForwarding;
    for (final forward in node.forwards) {
      _forwardCtrls.add(_ForwardControllers(forward));
    }
    for (final entry in node.env.entries) {
      _envCtrls.add(_EnvControllers(entry.key, entry.value));
    }
  }

  @override
  void dispose() {
    _proxyHost.dispose();
    _proxyPort.dispose();
    _proxyUser.dispose();
    _proxyPassword.dispose();
    _startCommand.dispose();
    _termType.dispose();
    _keepAlive.dispose();
    _connectTimeout.dispose();
    _extraPassword.dispose();
    for (final row in _forwardCtrls) {
      row.dispose();
    }
    for (final row in _envCtrls) {
      row.dispose();
    }
    super.dispose();
  }

  String _labelForNodeId(BuildContext context, String id) {
    for (final node in widget.otherNodes) {
      if (node.id == id) return '${node.label} (${node.endpointDisplay})';
    }
    return context.tr('Nœud supprimé ($id)', 'Deleted node ($id)');
  }

  SshPortForward _forwardAt(int index) {
    final row = _forwardCtrls[index];
    final bindPort = int.tryParse(row.bindPort.text.trim()) ?? 0;
    final targetPort = int.tryParse(row.targetPort.text.trim()) ?? 0;
    return SshPortForward(
      type: row.type,
      bindHost: row.bindHost.text.trim().isEmpty
          ? '127.0.0.1'
          : row.bindHost.text.trim(),
      bindPort: bindPort,
      targetHost: row.targetHost.text.trim().isEmpty
          ? null
          : row.targetHost.text.trim(),
      targetPort: targetPort == 0 ? null : targetPort,
      enabled: row.enabled,
    );
  }

  Map<String, String> _envMap() {
    final map = <String, String>{};
    for (final row in _envCtrls) {
      final key = row.key.text.trim();
      if (key.isEmpty) continue;
      map[key] = row.value.text;
    }
    return map;
  }

  SshProxyConfig? _proxyDraft() {
    if (_proxyKind == SshProxyKind.none) return null;
    final host = _proxyHost.text.trim();
    if (host.isEmpty) return null;
    final port = int.tryParse(_proxyPort.text.trim());
    if (!isValidSshPort(port)) return null;
    final user = _proxyUser.text.trim();
    final password = _proxyPassword.text;
    return SshProxyConfig(
      kind: _proxyKind,
      host: host,
      port: port,
      username: user.isEmpty ? null : user,
      password: password.isEmpty ? null : password,
    );
  }

  SshNode _draft() {
    final proxy = _proxyDraft();
    final start = _startCommand.text.trim();
    final term = _termType.text.trim();
    final extra = _extraPassword.text;
    return widget.node.copyWith(
      clearProxy: proxy == null,
      proxy: proxy,
      jumpChainNodeIds: List<String>.from(_chain),
      forwards: [for (var i = 0; i < _forwardCtrls.length; i++) _forwardAt(i)],
      env: _envMap(),
      clearStartCommand: start.isEmpty,
      startCommand: start,
      termType: term.isEmpty ? 'xterm-256color' : term,
      keepAliveSeconds: int.tryParse(_keepAlive.text.trim()) ?? 0,
      connectTimeoutSeconds: int.tryParse(_connectTimeout.text.trim()) ?? 0,
      agentForwarding: _agentForwarding,
      clearExtraPassword: extra.isEmpty,
      extraPassword: extra,
    );
  }

  void _emit() => widget.onChanged(_draft());

  void _setProxyKind(SshProxyKind kind) {
    setState(() {
      _proxyKind = kind;
      _proxyError = null;
    });
    _emit();
  }

  void _onProxyField() {
    final host = _proxyHost.text.trim();
    final portErr = validateSshPort(
      _proxyPort.text,
      label: context.tr('Port proxy', 'proxy port'),
      english: context.isEnglish,
    );
    String? error;
    if (sshProxyNeedsHost(_proxyKind) && host.isEmpty) {
      error = context.tr(
        'Hôte proxy requis pour ${_proxyKind.label}.',
        'Proxy host required for ${_proxyKind.label}.',
      );
    } else if (_proxyPort.text.trim().isNotEmpty && portErr != null) {
      error = portErr;
    }
    setState(() => _proxyError = error);
    if (error == null) _emit();
  }

  void _addForward(SshForwardType type) {
    setState(() {
      _forwardCtrls.add(
        _ForwardControllers(
          SshPortForward(
            type: type,
            bindPort: 8080,
            targetHost: type == SshForwardType.dynamic ? null : 'localhost',
            targetPort: type == SshForwardType.dynamic ? null : 80,
          ),
        ),
      );
    });
    _emit();
  }

  void _removeForward(int index) {
    setState(() {
      _forwardCtrls.removeAt(index).dispose();
    });
    _emit();
  }

  void _onForwardChanged() {
    setState(() {});
    _emit();
  }

  void _addEnvRow() {
    setState(() => _envCtrls.add(_EnvControllers('', '')));
  }

  void _removeEnvRow(int index) {
    setState(() => _envCtrls.removeAt(index).dispose());
    _emit();
  }

  void _moveHop(int index, int delta) {
    final target = index + delta;
    if (target < 0 || target >= _chain.length) return;
    setState(() {
      final hop = _chain.removeAt(index);
      _chain.insert(target, hop);
    });
    _emit();
  }

  void _removeHop(int index) {
    setState(() => _chain.removeAt(index));
    _emit();
  }

  void _addHop(String nodeId) {
    if (_chain.contains(nodeId)) return;
    setState(() => _chain.add(nodeId));
    _emit();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return NoklyrSurfaceCard(
      padding: EdgeInsets.zero,
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          key: const Key('ssh-advanced-panel'),
          initiallyExpanded: widget.initiallyExpanded,
          tilePadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
          childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
          title: Text(
            context.tr(
              'Avancé · proxy, bastions, tunnels',
              'Advanced · proxy, bastions, tunnels',
            ),
          ),
          subtitle: Text(
            context.tr(
              'Proxy HTTP/SOCKS5, chaîne de sauts, redirections -L/-R/-D, env, '
              'démarrage, TERM',
              'HTTP/SOCKS5 proxy, jump chain, -L/-R/-D forwards, env, startup, TERM',
            ),
            style: Theme.of(context)
                .textTheme
                .bodySmall
                ?.copyWith(color: cs.onSurfaceVariant),
          ),
          children: [
            _section(context, context.tr('Proxy sortant', 'Outbound proxy')),
            SegmentedButton<SshProxyKind>(
              key: const Key('ssh-proxy-kind'),
              showSelectedIcon: false,
              expandedInsets: EdgeInsets.zero,
              segments: [
                ButtonSegment<SshProxyKind>(
                  value: SshProxyKind.none,
                  label: Text(
                    context.tr('Aucun', 'None'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const ButtonSegment<SshProxyKind>(
                  value: SshProxyKind.http,
                  label: Text(
                    'HTTP CONNECT',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const ButtonSegment<SshProxyKind>(
                  value: SshProxyKind.socks5,
                  label: Text('SOCKS5', maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
              ],
              selected: {_proxyKind},
              onSelectionChanged: (selection) => _setProxyKind(selection.first),
            ),
            if (_proxyKind != SshProxyKind.none) ...[
              const SizedBox(height: 10),
              TextField(
                key: const Key('ssh-proxy-host'),
                controller: _proxyHost,
                onChanged: (_) => _onProxyField(),
                style: NoklyrTheme.monoStyle(context, fontSize: 12)
                    .copyWith(color: cs.onSurface),
                decoration: InputDecoration(
                  labelText: context.tr('Hôte proxy', 'Proxy host'),
                  hintText: context.tr('proxy.exemple.com', 'proxy.example.com'),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  SizedBox(
                    width: 96,
                    child: TextField(
                      key: const Key('ssh-proxy-port'),
                      controller: _proxyPort,
                      keyboardType: TextInputType.number,
                      onChanged: (_) => _onProxyField(),
                      decoration: InputDecoration(
                        labelText: 'Port',
                        hintText:
                            '${_proxyKind == SshProxyKind.http ? 3128 : 1080}',
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      key: const Key('ssh-proxy-user'),
                      controller: _proxyUser,
                      onChanged: (_) => _emit(),
                      decoration: InputDecoration(
                        labelText: context.tr(
                          'Utilisateur (optionnel)',
                          'Username (optional)',
                        ),
                        isDense: true,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              TextField(
                key: const Key('ssh-proxy-password'),
                controller: _proxyPassword,
                obscureText: _obscureProxyPassword,
                onChanged: (_) => _emit(),
                decoration: InputDecoration(
                  labelText: context.tr(
                    'Mot de passe proxy (optionnel)',
                    'Proxy password (optional)',
                  ),
                  isDense: true,
                  suffixIcon: IconButton(
                    tooltip: _obscureProxyPassword
                        ? context.tr('Afficher', 'Show')
                        : context.tr('Masquer', 'Hide'),
                    icon: Icon(
                      _obscureProxyPassword
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
                      size: 18,
                    ),
                    onPressed: () => setState(
                      () => _obscureProxyPassword = !_obscureProxyPassword,
                    ),
                  ),
                ),
              ),
              if (_proxyError != null) ...[
                const SizedBox(height: 6),
                Text(
                  _proxyError!,
                  key: const Key('ssh-proxy-error'),
                  style: Theme.of(context)
                      .textTheme
                      .bodySmall
                      ?.copyWith(color: cs.error),
                ),
              ],
            ],

            const SizedBox(height: 16),
            _section(
              context,
              context.tr(
                'Chaîne de bastions (multi-sauts)',
                'Bastion chain (multi-hop)',
              ),
            ),
            Text(
              context.tr(
                'Ordre d’ouverture des sauts. Vide = connexion directe ou '
                'bastion unique de la section Réseau privé.',
                'Hop connection order. Empty = direct connection or single '
                'bastion from the Private Network section.',
              ),
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: 8),
            if (_chain.isEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  context.tr(
                    'Aucun saut configuré.',
                    'No hops configured.',
                  ),
                  style: NoklyrTheme.monoStyle(context, fontSize: 11),
                ),
              ),
            for (var i = 0; i < _chain.length; i++)
              Padding(
                key: Key('ssh-hop-row-$i'),
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  children: [
                    Text(
                      '${i + 1}.',
                      style: NoklyrTheme.monoStyle(context, fontSize: 11),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        _labelForNodeId(context, _chain[i]),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: NoklyrTheme.monoStyle(context, fontSize: 11)
                            .copyWith(color: cs.onSurface),
                      ),
                    ),
                    IconButton(
                      key: Key('ssh-hop-up-$i'),
                      tooltip: context.tr('Monter', 'Move up'),
                      visualDensity: VisualDensity.compact,
                      onPressed: i == 0 ? null : () => _moveHop(i, -1),
                      icon: const Icon(Icons.arrow_upward, size: 16),
                    ),
                    IconButton(
                      key: Key('ssh-hop-down-$i'),
                      tooltip: context.tr('Descendre', 'Move down'),
                      visualDensity: VisualDensity.compact,
                      onPressed: i == _chain.length - 1
                          ? null
                          : () => _moveHop(i, 1),
                      icon: const Icon(Icons.arrow_downward, size: 16),
                    ),
                    IconButton(
                      key: Key('ssh-hop-remove-$i'),
                      tooltip: context.tr('Retirer le saut', 'Remove hop'),
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _removeHop(i),
                      icon: const Icon(Icons.close, size: 16),
                    ),
                  ],
                ),
              ),
            DropdownButtonFormField<String>(
              key: const Key('ssh-hop-add'),
              isExpanded: true,
              decoration: InputDecoration(
                labelText: context.tr('Ajouter un bastion', 'Add a bastion'),
                isDense: true,
              ),
              items: [
                for (final node in widget.otherNodes)
                  if (!_chain.contains(node.id))
                    DropdownMenuItem(
                      value: node.id,
                      child: Text(
                        '${node.label} (${node.endpointDisplay})',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
              ],
              onChanged: widget.otherNodes
                      .where((n) => !_chain.contains(n.id))
                      .isEmpty
                  ? null
                  : (v) {
                      if (v != null) _addHop(v);
                    },
            ),

            const SizedBox(height: 16),
            _section(
              context,
              context.tr(
                'Redirections de ports (-L / -R / -D)',
                'Port forwarding (-L / -R / -D)',
              ),
            ),
            if (_forwardCtrls.isEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  context.tr(
                    'Aucune règle. Elles s’ouvrent à la connexion.',
                    'No rules. They open on connect.',
                  ),
                  style: Theme.of(context)
                      .textTheme
                      .bodySmall
                      ?.copyWith(color: cs.onSurfaceVariant),
                ),
              ),
            for (var i = 0; i < _forwardCtrls.length; i++)
              _buildForwardRow(context, i),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                OutlinedButton.icon(
                  key: const Key('ssh-forward-add-local'),
                  onPressed: () => _addForward(SshForwardType.local),
                  icon: const Icon(Icons.add, size: 15),
                  label: Text(context.tr('-L locale', '-L local')),
                ),
                OutlinedButton.icon(
                  onPressed: () => _addForward(SshForwardType.remote),
                  icon: const Icon(Icons.add, size: 15),
                  label: Text(context.tr('-R distante', '-R remote')),
                ),
                OutlinedButton.icon(
                  onPressed: () => _addForward(SshForwardType.dynamic),
                  icon: const Icon(Icons.add, size: 15),
                  label: const Text('-D SOCKS'),
                ),
              ],
            ),

            const SizedBox(height: 16),
            _section(
              context,
              context.tr('Variables d’environnement', 'Environment variables'),
            ),
            for (var i = 0; i < _envCtrls.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        key: Key('ssh-env-key-$i'),
                        controller: _envCtrls[i].key,
                        onChanged: (_) => _emit(),
                        style: NoklyrTheme.monoStyle(context, fontSize: 11)
                            .copyWith(color: cs.onSurface),
                        decoration: InputDecoration(
                          labelText: context.tr('Clé', 'Key'),
                          hintText: 'EDITOR',
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: TextField(
                        key: Key('ssh-env-value-$i'),
                        controller: _envCtrls[i].value,
                        onChanged: (_) => _emit(),
                        style: NoklyrTheme.monoStyle(context, fontSize: 11)
                            .copyWith(color: cs.onSurface),
                        decoration: InputDecoration(
                          labelText: context.tr('Valeur', 'Value'),
                          hintText: 'vim',
                          isDense: true,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: context.tr(
                        'Retirer la variable',
                        'Remove variable',
                      ),
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _removeEnvRow(i),
                      icon: const Icon(Icons.close, size: 16),
                    ),
                  ],
                ),
              ),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                key: const Key('ssh-env-add'),
                onPressed: _addEnvRow,
                icon: const Icon(Icons.add, size: 15),
                label: Text(context.tr('Variable', 'Variable')),
              ),
            ),

            const SizedBox(height: 16),
            _section(
              context,
              context.tr('Démarrage & terminal', 'Startup & terminal'),
            ),
            TextField(
              key: const Key('ssh-start-command'),
              controller: _startCommand,
              onChanged: (_) => _emit(),
              style: NoklyrTheme.monoStyle(context, fontSize: 12)
                  .copyWith(color: cs.onSurface),
              decoration: InputDecoration(
                labelText: context.tr(
                  'Commande au démarrage (optionnel)',
                  'Startup command (optional)',
                ),
                hintText: 'tmux attach || tmux new -s noklyr',
                isDense: true,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              key: const Key('ssh-term-type'),
              controller: _termType,
              onChanged: (_) => _emit(),
              style: NoklyrTheme.monoStyle(context, fontSize: 12)
                  .copyWith(color: cs.onSurface),
              decoration: InputDecoration(
                labelText: context.tr(
                  'Type de terminal (TERM)',
                  'Terminal type (TERM)',
                ),
                hintText: 'xterm-256color',
                isDense: true,
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final suggestion in const [
                  'xterm-256color',
                  'screen-256color',
                ])
                  ActionChip(
                    label: Text(
                      suggestion,
                      style: NoklyrTheme.monoStyle(context, fontSize: 10),
                    ),
                    onPressed: () {
                      setState(() => _termType.text = suggestion);
                      _emit();
                    },
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const Key('ssh-keepalive'),
                    controller: _keepAlive,
                    keyboardType: TextInputType.number,
                    onChanged: (_) => _emit(),
                    decoration: InputDecoration(
                      labelText: 'Keepalive (s)',
                      helperText: context.tr('0 = désactivé', '0 = disabled'),
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    key: const Key('ssh-connect-timeout'),
                    controller: _connectTimeout,
                    keyboardType: TextInputType.number,
                    onChanged: (_) => _emit(),
                    decoration: InputDecoration(
                      labelText: context.tr(
                        'Timeout connexion (s)',
                        'Connection timeout (s)',
                      ),
                      helperText: context.tr('0 = illimité', '0 = unlimited'),
                      isDense: true,
                    ),
                  ),
                ),
              ],
            ),

            const SizedBox(height: 16),
            _section(context, context.tr('Sécurité', 'Security')),
            SwitchListTile(
              key: const Key('ssh-agent-forwarding'),
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: Text(
                context.tr(
                  'Agent forwarding',
                  'Agent forwarding',
                ),
              ),
              subtitle: Text(
                context.tr(
                  'Partage les clés déverrouillées du Vault avec le serveur.',
                  'Shares unlocked Vault keys with the server.',
                ),
              ),
              value: _agentForwarding,
              onChanged: (v) {
                setState(() => _agentForwarding = v);
                _emit();
              },
            ),
            if (widget.node.authKind == SshAuthKind.keyboardInteractive) ...[
              const SizedBox(height: 6),
              TextField(
                key: const Key('ssh-extra-password'),
                controller: _extraPassword,
                obscureText: _obscureExtraPassword,
                onChanged: (_) => _emit(),
                decoration: InputDecoration(
                  labelText: context.tr(
                    'Code / 2ᵉ secret (2FA)',
                    'Code / 2nd secret (2FA)',
                  ),
                  helperText: context.tr(
                    'Envoyé aux prompts sans écho (OTP, RADIUS, Duo…).',
                    'Sent to echo-off prompts (OTP, RADIUS, Duo…).',
                  ),
                  isDense: true,
                  suffixIcon: IconButton(
                    tooltip: _obscureExtraPassword
                        ? context.tr('Afficher', 'Show')
                        : context.tr('Masquer', 'Hide'),
                    icon: Icon(
                      _obscureExtraPassword
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
                      size: 18,
                    ),
                    onPressed: () => setState(
                      () => _obscureExtraPassword = !_obscureExtraPassword,
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _section(BuildContext context, String title) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Align(
      alignment: Alignment.centerLeft,
      child: NoklyrSectionHeader(title: title),
    ),
  );

  Widget _buildForwardRow(BuildContext context, int index) {
    final cs = Theme.of(context).colorScheme;
    final row = _forwardCtrls[index];
    final forward = _forwardAt(index);
    final invalid = !isSshForwardValid(forward);
    final isDynamic = row.type == SshForwardType.dynamic;

    return Container(
      key: Key('ssh-forward-row-$index'),
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: NoklyrTheme.semantic(context).surfaceElevated,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: invalid ? cs.error : NoklyrTheme.semantic(context).borderSubtle,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<SshForwardType>(
                  key: Key('ssh-forward-type-$index'),
                  initialValue: row.type,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    isDense: true,
                    labelText: 'Type',
                  ),
                  items: [
                    for (final type in SshForwardType.values)
                      DropdownMenuItem(value: type, child: Text(type.label)),
                  ],
                  onChanged: (v) {
                    if (v == null) return;
                    setState(() => row.type = v);
                    _onForwardChanged();
                  },
                ),
              ),
              const SizedBox(width: 4),
              IconButton(
                key: Key('ssh-forward-remove-$index'),
                tooltip: context.tr('Supprimer la règle', 'Remove rule'),
                visualDensity: VisualDensity.compact,
                onPressed: () => _removeForward(index),
                icon: const Icon(Icons.delete_outline, size: 18),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: Key('ssh-forward-bind-host-$index'),
                  controller: row.bindHost,
                  onChanged: (_) => _onForwardChanged(),
                  style: NoklyrTheme.monoStyle(context, fontSize: 11)
                      .copyWith(color: cs.onSurface),
                  decoration: const InputDecoration(
                    labelText: 'Bind',
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 84,
                child: TextField(
                  key: Key('ssh-forward-bind-port-$index'),
                  controller: row.bindPort,
                  keyboardType: TextInputType.number,
                  onChanged: (_) => _onForwardChanged(),
                  style: NoklyrTheme.monoStyle(context, fontSize: 11)
                      .copyWith(color: cs.onSurface),
                  decoration: const InputDecoration(
                    labelText: 'Port',
                    isDense: true,
                  ),
                ),
              ),
            ],
          ),
          if (!isDynamic) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: Key('ssh-forward-target-host-$index'),
                    controller: row.targetHost,
                    onChanged: (_) => _onForwardChanged(),
                    style: NoklyrTheme.monoStyle(context, fontSize: 11)
                        .copyWith(color: cs.onSurface),
                    decoration: InputDecoration(
                      labelText: context.tr('Cible', 'Target'),
                      hintText: context.tr('db.interne', 'db.internal'),
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 84,
                  child: TextField(
                    key: Key('ssh-forward-target-port-$index'),
                    controller: row.targetPort,
                    keyboardType: TextInputType.number,
                    onChanged: (_) => _onForwardChanged(),
                    style: NoklyrTheme.monoStyle(context, fontSize: 11)
                        .copyWith(color: cs.onSurface),
                    decoration: InputDecoration(
                      labelText: context.tr('Port cible', 'Target port'),
                      isDense: true,
                    ),
                  ),
                ),
              ],
            ),
          ],
          Row(
            children: [
              Expanded(
                child: Text(
                  invalid
                      ? context.tr(
                          'Règle incomplète : ports 1–65535 et cible requis.',
                          'Incomplete rule: ports 1–65535 and target required.',
                        )
                      : forward.spec,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: NoklyrTheme.monoStyle(context, fontSize: 10)
                      .copyWith(color: invalid ? cs.error : cs.onSurfaceVariant),
                ),
              ),
              Switch(
                key: Key('ssh-forward-enabled-$index'),
                value: row.enabled,
                onChanged: (v) {
                  setState(() => row.enabled = v);
                  _onForwardChanged();
                },
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ForwardControllers {
  _ForwardControllers(SshPortForward forward)
    : type = forward.type,
      enabled = forward.enabled,
      bindHost = TextEditingController(text: forward.bindHost),
      bindPort = TextEditingController(text: '${forward.bindPort}'),
      targetHost = TextEditingController(text: forward.targetHost ?? ''),
      targetPort = TextEditingController(
        text: forward.targetPort == null ? '' : '${forward.targetPort}',
      );

  SshForwardType type;
  bool enabled;
  final TextEditingController bindHost;
  final TextEditingController bindPort;
  final TextEditingController targetHost;
  final TextEditingController targetPort;

  void dispose() {
    bindHost.dispose();
    bindPort.dispose();
    targetHost.dispose();
    targetPort.dispose();
  }
}

class _EnvControllers {
  _EnvControllers(String keyValue, String valueValue)
    : key = TextEditingController(text: keyValue),
      value = TextEditingController(text: valueValue);

  final TextEditingController key;
  final TextEditingController value;

  void dispose() {
    key.dispose();
    value.dispose();
  }
}
