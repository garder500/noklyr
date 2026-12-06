import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/repositories/nodes_repository.dart';
import 'package:noklyr/data/services/game_net/game_net_background_service.dart';
import 'package:noklyr/data/services/game_net/game_net_session.dart';
import 'package:noklyr/data/services/game_net/hotspot_game_transport.dart';
import 'package:noklyr/data/services/game_net/relay_host_installer.dart';
import 'package:noklyr/data/services/game_net/relay_preferences.dart';
import 'package:noklyr/data/services/game_net/wifi_direct_game_transport.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/core/widgets/noklyr_error_banner.dart';
import 'package:noklyr/ui/core/widgets/noklyr_primitives.dart';
import 'package:noklyr/ui/features/nodes/views/tofu_dialog.dart';

/// Canal natif ML Kit (`MlKitToolsService.generateQrPng`), appelé directement :
/// `generateQrPng` se court-circuite hors Android (`Platform.isAndroid`), ce qui
/// rendrait le QR intestable hors appareil ; canal absent → `MissingPluginException`.
const String mlKitChannelName = 'com.noklyr.app/mlkit';

/// Sondes de plateforme, injectables dans les tests.
typedef HotspotProbe = Future<({bool supported, bool locationGranted})> Function();
typedef WifiDirectProbe = Future<WifiDirectAvailability> Function();

/// Feuille « partie multijoueur » : héberger (4 modes dont relais public) ou
/// rejoindre par code/URL, QR + lien copiable, SSID/mot de passe en hotspot,
/// et liste des joueurs.
class GameNetSheet extends StatefulWidget {
  const GameNetSheet({
    super.key,
    required this.session,
    required this.game,
    required this.playerName,
    this.onPlayerNameChanged,
    this.hotspotProbe,
    this.wifiDirectProbe,
    this.requestLocation,
    this.relayPreferences,
    this.nodesRepository,
    this.relayInstaller,
    this.loadNodes,
  });

  final GameNetSession session;
  final MiniGame game;
  final String playerName;
  final ValueChanged<String>? onPlayerNameChanged;
  final HotspotProbe? hotspotProbe;
  /// Demande la permission système (Android gate les API Wi-Fi derrière la
  /// proximité/localisation). Injectable pour les tests.
  final Future<bool> Function()? requestLocation;
  final WifiDirectProbe? wifiDirectProbe;
  final RelayPreferences? relayPreferences;
  final NodesRepository? nodesRepository;
  final RelayHostInstaller? relayInstaller;
  final Future<List<SshNode>> Function()? loadNodes;

  static Future<void> show(
    BuildContext context, {
    required GameNetSession session,
    required MiniGame game,
    required String playerName,
    ValueChanged<String>? onPlayerNameChanged,
    NodesRepository? nodesRepository,
  }) => showNoklyrSheet<void>(context: context,
      builder: (_) => GameNetSheet(
        session: session,
        game: game,
        playerName: playerName,
        onPlayerNameChanged: onPlayerNameChanged,
        nodesRepository: nodesRepository,
      ));

  @override
  State<GameNetSheet> createState() => _GameNetSheetState();
}

class _GameNetSheetState extends State<GameNetSheet> {
  static const Map<GameNetMode, (String, String)> _labels = {
    GameNetMode.sharedWifi: ('Wi-Fi partagé', 'Tout le monde sur le même Wi-Fi'),
    GameNetMode.hotspot: ('Hotspot du téléphone', "Ce téléphone crée le réseau, invités sans l'app"),
    GameNetMode.wifiDirect: ('Wi-Fi Direct', 'Deux Android, sans routeur'),
    GameNetMode.relay: ('À distance (relais)', 'Via Internet, invités dans leur navigateur'),
  };

  final _code = TextEditingController();
  final _relayUrl = TextEditingController();
  late final TextEditingController _nameCtrl;
  Uint8List? _qr;
  String? _qrFor, _hotspotReason, _directReason, _relayStatusHint;
  bool _qrLoading = false, _busy = false, _gone = false, _nameDirty = false;
  bool _relayOpen = false, _probingRelay = false, _manualRelay = false;
  bool? _relayHealthy;
  RelayHealthInfo? _relayHealth;
  List<SshNode> _publicHosts = const <SshNode>[];
  SshNode? _selectedHost;
  String? _deniedHint;

  String get _effectivePlayerName =>
      RelayPreferences.normalizePlayerName(_nameCtrl.text) ?? widget.playerName;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.playerName);
    widget.session.addListener(_onSession);
    _code.addListener(_rebuild);
    _relayUrl.addListener(_rebuild);
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncQr());
    _probeModes();
    unawaited(_loadRelayData());
  }

  @override
  void dispose() {
    _gone = true;
    widget.session.removeListener(_onSession);
    _code.dispose();
    _relayUrl.dispose();
    _nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadRelayData() async {
    final prefs = widget.relayPreferences ?? RelayPreferences();
    final savedUrl = await prefs.baseUrl();
    final savedNodeId = await prefs.selectedNodeId();
    final savedPlayerName = await prefs.playerName();
    List<SshNode> allNodes = const <SshNode>[];
    try {
      if (widget.loadNodes != null) {
        allNodes = await widget.loadNodes!();
      } else if (widget.nodesRepository != null) {
        allNodes = await widget.nodesRepository!.listNodes();
      }
    } catch (_) {}
    final eligible = RelayHostInstaller.eligibleHosts(allNodes);
    SshNode? selected;
    if (eligible.isNotEmpty) {
      for (final node in eligible) {
        if (node.id == savedNodeId) {
          selected = node;
          break;
        }
      }
      selected ??= eligible.first;
    }
    if (_gone || !mounted) return;
    setState(() {
      _publicHosts = eligible;
      _selectedHost = selected;
      if (_relayUrl.text.trim().isEmpty && savedUrl != null) {
        _relayUrl.text = savedUrl;
      }
      if (!_nameDirty &&
          savedPlayerName != null &&
          _nameCtrl.text.trim() == 'Hôte') {
        _nameCtrl.text = savedPlayerName;
        widget.onPlayerNameChanged?.call(savedPlayerName);
      }
      if (eligible.isEmpty) {
        _manualRelay = true;
      }
    });
  }

  Future<String> _persistPlayerName() async {
    final clean = _effectivePlayerName;
    widget.onPlayerNameChanged?.call(clean);
    final prefs = widget.relayPreferences ?? RelayPreferences();
    await prefs.setPlayerName(clean);
    return clean;
  }

  void _rebuild() {
    if (mounted && !_gone) setState(() {});
  }

  void _onSession() {
    if (_gone || !mounted) return;
    setState(() {});
    _syncQr();
  }

  /// Un mode indisponible reste affiché — grisé — avec sa raison, jamais masqué.
  Future<void> _probeModes() async {
    String? hotspot = "Point d'accès local indisponible sur cet appareil.";
    String? direct = 'Wi-Fi Direct non pris en charge par cet appareil.';
    try {
      final s = await (widget.hotspotProbe ?? () => HotspotGameTransport.availability())();
      // On ne grise plus sur la localisation : le transport tente la création et
      // remonte le refus réel d'Android (API 33+ n'a parfois pas besoin d'elle).
      if (s.supported) hotspot = null;
    } catch (_) {}
    try {
      final s = await (widget.wifiDirectProbe ?? () => WifiDirectGameTransport.available())();
      if (s.supported) {
        direct = !s.permissionsGranted
            ? 'Autorisez la proximité pour utiliser le Wi-Fi Direct.'
            : (s.wifiP2pEnabled ? null : 'Activez le Wi-Fi pour utiliser le Wi-Fi Direct.');
      }
    } catch (_) {}
    if (_gone || !mounted) return;
    setState(() => _hotspotReason = hotspot);
    setState(() => _directReason = direct);
  }

  String? _reasonFor(GameNetMode mode) => switch (mode) {
    GameNetMode.sharedWifi => null,
    GameNetMode.hotspot => _hotspotReason,
    GameNetMode.wifiDirect => _directReason,
    GameNetMode.relay => null,
  };

  void _syncQr() {
    final url = widget.session.ipUrl ?? widget.session.shareUrl;
    if (url == null || url.isEmpty || url == _qrFor) return;
    _qrFor = url;
    _loadQr(url);
  }

  Future<void> _loadQr(String url) async {
    setState(() => _qrLoading = true);
    Uint8List? bytes;
    try {
      bytes = await const MethodChannel(mlKitChannelName)
          .invokeMethod<Uint8List>('generateQrPng', {'content': url, 'size': 220});
    } catch (_) {} // pas de générateur natif (iOS, tests) : le lien suffit
    if (_gone || !mounted || _qrFor != url) return;
    setState(() {
      _qr = bytes;
      _qrLoading = false;
    });
  }

  Future<void> _host(GameNetMode mode) async {
    if (!_gone && mounted && _deniedHint != null) {
      setState(() => _deniedHint = null);
    }
    if (mode == GameNetMode.relay) {
      setState(() {
        _relayOpen = true;
        if (_publicHosts.isEmpty) _manualRelay = true;
      });
      if (_selectedHost != null && _relayHealthy == null && !_probingRelay) {
        unawaited(_probeSelectedRelay());
      }
      return;
    }
    // Android exige la permission de proximité/localisation pour créer un point
    // d'accès Wi-Fi. On la demande AVANT d'essayer, sinon l'utilisateur n'a qu'un échec.
    if (mode == GameNetMode.hotspot) {
      final ask = widget.requestLocation ?? HotspotGameTransport.requestPermissions;
      final granted = await ask();
      if (!granted) {
        if (!_gone && mounted) {
          setState(() => _deniedHint =
              'Android exige la proximité/localisation pour créer un point d\'accès Wi-Fi '
              '(Noklyr ne lit jamais ta position). Autorise-la puis réessaie.');
        }
        return;
      }
    }
    final name = await _persistPlayerName();
    await _run(() => widget.session.host(
        gameId: widget.game.id, playerName: name, mode: mode));
  }

  Future<void> _selectHost(SshNode host) async {
    setState(() {
      _selectedHost = host;
      _relayHealthy = null;
      _relayHealth = null;
      _relayStatusHint = null;
      _deniedHint = null;
    });
    final prefs = widget.relayPreferences ?? RelayPreferences();
    await prefs.setSelectedNodeId(host.id);
    if (_gone || !mounted) return;
    await _probeSelectedRelay();
  }

  Future<void> _probeSelectedRelay() async {
    final host = _selectedHost;
    if (host == null) return;
    final url = RelayHostInstaller.defaultRelayUrlFor(host);
    setState(() {
      _probingRelay = true;
      _relayHealthy = null;
      _relayHealth = null;
      _relayStatusHint = null;
    });
    final installer = widget.relayInstaller ?? RelayHostInstaller();
    final info = await installer.probeHealthInfo(url);
    if (_gone || !mounted || _selectedHost?.id != host.id) return;
    setState(() {
      _probingRelay = false;
      _relayHealth = info;
      _relayHealthy = info?.ok == true;
    });
  }

  void _replaceHost(SshNode updated) {
    _publicHosts = [
      for (final h in _publicHosts) h.id == updated.id ? updated : h,
    ];
    if (_selectedHost?.id == updated.id) {
      _selectedHost = updated;
    }
  }

  Future<bool> _runRelayHostInstaller({required bool forceUpdate}) async {
    final host = _selectedHost;
    if (host == null || _busy) return false;
    setState(() {
      _busy = true;
      _deniedHint = null;
      _relayStatusHint = forceUpdate
          ? 'Mise à jour de noklyr-relay sur ${host.label} via SSH…'
          : 'Installation de noklyr-relay sur ${host.label} via SSH…';
    });
    final installer = widget.relayInstaller ?? RelayHostInstaller();
    try {
      var currentHost = host;
      var outcome = await installer.installOnNode(
        node: currentHost,
        repository: widget.nodesRepository,
        forceUpdate: forceUpdate,
      );
      if (_gone || !mounted) return false;
      if (outcome.pendingTofuFirstSeen != null) {
        final info = outcome.pendingTofuFirstSeen!;
        final accepted = await showTofuFirstSeenDialog(context, info);
        if (_gone || !mounted) return false;
        if (!accepted) {
          setState(() => _relayStatusHint = 'Empreinte SSH refusée.');
          return false;
        }
        currentHost = currentHost.copyWith(hostKeyFingerprint: info.fingerprint);
        await widget.nodesRepository?.updateNode(currentHost);
        _replaceHost(currentHost);
        outcome = await installer.installOnNode(
          node: currentHost,
          repository: widget.nodesRepository,
          trustFingerprint: info.fingerprint,
          forceUpdate: forceUpdate,
        );
      } else if (outcome.pendingTofuMismatch != null) {
        final info = outcome.pendingTofuMismatch!;
        final accepted = await showTofuMismatchDialog(context, info);
        if (_gone || !mounted) return false;
        if (!accepted) {
          setState(() => _relayStatusHint = 'Connexion SSH bloquée (empreinte modifiée).');
          return false;
        }
        currentHost =
            currentHost.copyWith(hostKeyFingerprint: info.actualFingerprint);
        await widget.nodesRepository?.updateNode(currentHost);
        _replaceHost(currentHost);
        outcome = await installer.installOnNode(
          node: currentHost,
          repository: widget.nodesRepository,
          trustFingerprint: info.actualFingerprint,
          forceUpdate: forceUpdate,
        );
      }
      if (_gone || !mounted) return false;
      if (!outcome.ok) {
        setState(() {
          _relayHealthy = outcome.firewallSuspected ? false : _relayHealthy;
          _deniedHint = outcome.message;
          _relayStatusHint = null;
        });
        return false;
      }
      setState(() {
        _relayHealthy = true;
        _relayHealth = outcome.health ?? _relayHealth;
        _relayStatusHint = outcome.message;
      });
      return true;
    } finally {
      if (!_gone && mounted) setState(() => _busy = false);
    }
  }

  Future<void> _installAndHostOnSelected() async {
    final host = _selectedHost;
    if (host == null) return;
    final ok = await _runRelayHostInstaller(forceUpdate: false);
    if (ok && !_gone && mounted) {
      await _hostRelay(RelayHostInstaller.defaultRelayUrlFor(host));
    }
  }

  Future<void> _updateSelectedRelay() => _runRelayHostInstaller(forceUpdate: true);

  Future<void> _hostRelay([String? explicit]) async {
    final raw = explicit ?? _relayUrl.text;
    final normalized = RelayPreferences.normalizeBaseUrl(raw);
    if (normalized == null) {
      if (!_gone && mounted) {
        setState(() => _deniedHint =
            'Adresse du relais invalide : saisissez une URL http:// ou https:// (ex. https://relay.exemple.fr).');
      }
      return;
    }
    if (!_gone && mounted) {
      setState(() {
        _deniedHint = null;
        _relayUrl.text = normalized;
      });
    }
    final prefs = widget.relayPreferences ?? RelayPreferences();
    await prefs.setBaseUrl(normalized);
    final name = await _persistPlayerName();
    await _run(() => widget.session.host(
      gameId: widget.game.id,
      playerName: name,
      mode: GameNetMode.relay,
      relayBaseUrl: normalized,
    ));
  }

  Future<void> _join() async {
    final name = await _persistPlayerName();
    await _run(() => widget.session.join(code: _code.text.trim(), playerName: name));
  }

  /// Hotspot et découverte durent des secondes : un seul verrou + spinner.
  Future<void> _run(Future<bool> Function() call) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await call();
    } finally {
      if (!_gone && mounted) setState(() => _busy = false);
    }
    _syncQr();
  }

  Future<void> _end() async {
    await widget.session.leave();
    if (mounted) Navigator.of(context).maybePop();
  }

  void _copy(String url) {
    Clipboard.setData(ClipboardData(text: url));
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Lien copié')));
  }

  Future<void> _share(String url) async {
    final shared = await GameNetBackgroundService.shareInviteLink(
      url: url,
      gameTitle: widget.game.title,
    );
    if (!shared && mounted) {
      _copy(url);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.session;
    return ListenableBuilder(
      listenable: s,
      builder: (ctx, _) => SingleChildScrollView(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(Icons.groups_outlined, size: 18, color: NoklyrTheme.semantic(ctx).accent),
            const SizedBox(width: 8),
            Expanded(child: Text(s.isActive ? 'Partie multijoueur' : 'Multijoueur',
                style: Theme.of(ctx).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600))),
            IconButton(tooltip: 'Fermer', visualDensity: VisualDensity.compact, icon: const Icon(Icons.close, size: 18),
                onPressed: () => Navigator.of(ctx).maybePop()),
          ]),
          if (_deniedHint != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: NoklyrErrorBanner(message: _deniedHint!),
        ),
      if (_busy)
            Padding(padding: const EdgeInsets.only(bottom: 10), child: Row(children: [
              const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
              const SizedBox(width: 10),
              Text('Connexion en cours…', style: Theme.of(ctx).textTheme.bodySmall),
            ])),
          if (s.error != null)
            Padding(padding: const EdgeInsets.only(bottom: 10), child: NoklyrErrorBanner(message: s.error!)),
          if (!s.isActive) _choice(ctx) else if (s.role == GameNetRole.host) _hostBody(ctx, s) else _guestBody(ctx, s),
        ]),
      ),
    );
  }

  Widget _choice(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    TextField(
      key: const Key('game-net-player-name'),
      controller: _nameCtrl,
      enabled: !_busy,
      maxLength: 40,
      decoration: const InputDecoration(
        labelText: 'Ton pseudo',
        hintText: 'Utilisé par défaut pour tes parties',
        border: OutlineInputBorder(),
        isDense: true,
        counterText: '',
      ),
      onChanged: (value) {
        _nameDirty = true;
        final clean = RelayPreferences.normalizePlayerName(value);
        if (clean != null) {
          widget.onPlayerNameChanged?.call(clean);
          unawaited(
            (widget.relayPreferences ?? RelayPreferences()).setPlayerName(clean),
          );
        }
      },
    ),
    const SizedBox(height: 12),
    const NoklyrSectionHeader(title: 'Héberger une partie'),
    for (final mode in GameNetMode.values) ...[
      _modeTile(context, mode),
      if (mode == GameNetMode.relay) _relayControls(context),
      const SizedBox(height: 8),
    ],
    const SizedBox(height: 4),
    const NoklyrSectionHeader(title: 'Rejoindre une partie'),
    Row(children: [
      Expanded(child: TextField(
        key: const Key('game-net-code'), controller: _code, enabled: !_busy, onSubmitted: (_) => _join(),
        style: NoklyrTheme.monoStyle(context, fontSize: 12),
        decoration: const InputDecoration(labelText: "Code d'invitation", hintText: 'noklyr-mp:… ou https://…/r/…',
            border: OutlineInputBorder(), isDense: true),
      )),
      const SizedBox(width: 8),
      FilledButton(onPressed: _code.text.trim().isEmpty || _busy ? null : _join, child: const Text('Rejoindre')),
    ]),
    const SizedBox(height: 6),
    Text("Collez le code affiché par l'hôte, ou scannez son QR.", style: Theme.of(context).textTheme.bodySmall),
  ]);

  Widget _relayControls(BuildContext context) {
    if (!_relayOpen) return const SizedBox.shrink();
    final small = Theme.of(context).textTheme.bodySmall;
    final mono = NoklyrTheme.monoStyle(context, fontSize: 11);
    final selected = _selectedHost;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: NoklyrSurfaceCard(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_publicHosts.isNotEmpty) ...[
              Text('Serveurs publics (Nodes)',
                  style: Theme.of(context)
                      .textTheme
                      .labelMedium
                      ?.copyWith(fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final host in _publicHosts)
                    ChoiceChip(
                      key: Key('game-net-relay-node-${host.id}'),
                      label: Text('${host.label} (${host.host})'),
                      selected: selected?.id == host.id,
                      onSelected: _busy ? null : (_) => _selectHost(host),
                    ),
                ],
              ),
              if (selected != null) ...[
                const SizedBox(height: 10),
                if (_probingRelay)
                  Row(children: [
                    const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Vérification de ${RelayHostInstaller.defaultRelayUrlFor(selected)}…',
                        style: mono,
                      ),
                    ),
                  ])
                else if (_relayHealthy == true) ...[
                  Row(children: [
                    const NoklyrStatusPill(
                        label: 'RELAIS ACTIF',
                        tone: NoklyrTone.success,
                        showDot: true),
                    const SizedBox(width: 6),
                    if (_relayHealth?.isOutdated == true)
                      NoklyrStatusPill(
                        label: _relayHealth?.version != null
                            ? 'v${_relayHealth!.version} · MAJ'
                            : 'MAJ dispo',
                        tone: NoklyrTone.warning,
                      )
                    else if (_relayHealth?.version != null)
                      NoklyrStatusPill(
                        label: 'v${_relayHealth!.version!}',
                        tone: NoklyrTone.neutral,
                      ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        RelayHostInstaller.defaultRelayUrlFor(selected),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: mono,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Re-vérifier',
                      visualDensity: VisualDensity.compact,
                      onPressed: _busy ? null : _probeSelectedRelay,
                      icon: const Icon(Icons.refresh, size: 17),
                    ),
                  ]),
                  if (_relayStatusHint != null) ...[
                    const SizedBox(height: 4),
                    Text(_relayStatusHint!, style: small),
                  ],
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      key: const Key('game-net-relay-host-btn'),
                      onPressed: _busy
                          ? null
                          : () => _hostRelay(
                              RelayHostInstaller.defaultRelayUrlFor(selected)),
                      child: Text('Héberger sur ${selected.label}'),
                    ),
                  ),
                  if (_relayHealth?.isOutdated == true) ...[
                    const SizedBox(height: 6),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        key: const Key('game-net-relay-update-btn'),
                        onPressed: _busy ? null : _updateSelectedRelay,
                        icon: const Icon(Icons.system_update_alt_outlined,
                            size: 16),
                        label: Text(
                            'Mettre à jour le relais (v$targetRelayVersion)'),
                      ),
                    ),
                  ],
                ] else ...[
                  Text(
                    _relayStatusHint ??
                        'Relais non détecté sur ${selected.host}:8099',
                    style: small,
                  ),
                  const SizedBox(height: 8),
                  Row(children: [
                    Expanded(
                      child: FilledButton.icon(
                        key: const Key('game-net-relay-install-btn'),
                        onPressed: _busy ? null : _installAndHostOnSelected,
                        icon: const Icon(Icons.download_outlined, size: 16),
                        label: Text('Installer le relais sur ${selected.label}'),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Re-vérifier',
                      onPressed: _busy ? null : _probeSelectedRelay,
                      icon: const Icon(Icons.refresh, size: 18),
                    ),
                  ]),
                ],
              ],
            ] else
              Text(
                "Aucun serveur public dans l'onglet Nodes (les hôtes VPN/Mesh et locaux sont exclus).",
                style: small,
              ),
            if (_publicHosts.isNotEmpty && !_manualRelay)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  key: const Key('game-net-relay-manual-toggle'),
                  onPressed: _busy ? null : () => setState(() => _manualRelay = true),
                  child: const Text('URL personnalisée (HTTPS / manuelle)'),
                ),
              ),
            if (_manualRelay || _publicHosts.isEmpty) ...[
              const SizedBox(height: 8),
              Row(children: [
                Expanded(
                  child: TextField(
                    key: const Key('game-net-relay-url'),
                    controller: _relayUrl,
                    enabled: !_busy,
                    keyboardType: TextInputType.url,
                    onSubmitted: (_) => _hostRelay(),
                    style: NoklyrTheme.monoStyle(context, fontSize: 12),
                    decoration: const InputDecoration(
                      labelText: 'Adresse du relais',
                      hintText: 'https://relay.exemple.fr',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  key: const Key('game-net-relay-go'),
                  onPressed:
                      _relayUrl.text.trim().isEmpty || _busy ? null : () => _hostRelay(),
                  child: const Text('Héberger'),
                ),
              ]),
            ],
          ],
        ),
      ),
    );
  }

  /// Bouton de mode : grisé (mais visible) dès que la plateforme le refuse.
  Widget _modeTile(BuildContext context, GameNetMode mode) {
    final (title, subtitle) = _labels[mode]!;
    final reason = _reasonFor(mode);
    final enabled = reason == null && !_busy;
    final cs = Theme.of(context).colorScheme;
    return OutlinedButton(
      key: Key('game-net-mode-${mode.name}'),
      onPressed: enabled ? () => _host(mode) : null,
      style: OutlinedButton.styleFrom(
          alignment: Alignment.centerLeft, padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10)),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: enabled ? cs.onSurface : cs.onSurfaceVariant)),
        Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
        if (reason != null)
          Text(reason, style: NoklyrTheme.monoStyle(context, fontSize: 10.5).copyWith(color: NoklyrTheme.semantic(context).warning)),
      ]),
    );
  }

  Widget _hostBody(BuildContext context, GameNetSession s) {
    // IP d'abord : un navigateur sans mDNS n'a que celle-là.
    final url = s.ipUrl ?? s.shareUrl;
    final small = Theme.of(context).textTheme.bodySmall;
    final mono = NoklyrTheme.monoStyle(context, fontSize: 11);
    final bytes = url != null && _qrFor == url ? _qr : null;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(widget.game.title, maxLines: 2, overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
      Text('Hébergé par $_effectivePlayerName · ${_labels[s.mode]!.$1}', style: small),
      const SizedBox(height: 12),
      Center(
        child: _qrLoading
            ? const SizedBox(width: 220, height: 220, child: CircularProgressIndicator(strokeWidth: 2))
            : bytes != null
                ? Image.memory(bytes, width: 220, height: 220, filterQuality: FilterQuality.none, gaplessPlayback: true)
                : SizedBox(width: 220, child: Text('QR indisponible — partagez le lien ci-dessous.', textAlign: TextAlign.center, style: small)),
      ),
      const SizedBox(height: 8),
      if (url != null)
        Row(children: [
          Expanded(child: SelectableText(url, style: mono)),
          TextButton(onPressed: () => _copy(url), child: const Text('Copier')),
          IconButton(
            key: const Key('game-net-share-btn'),
            tooltip: 'Partager le lien',
            visualDensity: VisualDensity.compact,
            onPressed: () => _share(url),
            icon: const Icon(Icons.share_outlined, size: 18),
          ),
        ]),
      const SizedBox(height: 6),
      if (s.mode == GameNetMode.hotspot && s.hubInfo != null)
        _hotspotBox(context, s.hubInfo!)
      else if (s.mode == GameNetMode.relay && s.shareName.isNotEmpty)
        Text('Relais : ${s.shareName}', style: mono)
      else if (s.shareName.isNotEmpty)
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Réseau : ${s.shareName}', style: mono),
          if (s.shareUrl != null && s.shareUrl != url)
            Text(
              'Nom mDNS (uniquement si l\'appareil invité le gère) : ${s.shareUrl}',
              style: mono,
            ),
        ]),
      const SizedBox(height: 12),
      _players(context, s, GameNetRole.host),
      const SizedBox(height: 12),
      SizedBox(width: double.infinity, child: OutlinedButton(onPressed: _end, child: const Text('Terminer la partie'))),
    ]);
  }

  /// Mot de passe d'AP temporaire, pas un secret utilisateur : affiché en clair.
  Widget _hotspotBox(BuildContext context, HotspotHubInfo hub) => NoklyrSurfaceCard(
    padding: const EdgeInsets.all(10),
    child: SelectableText('Réseau (SSID) : ${hub.ssid}\nMot de passe : ${hub.password.isEmpty ? '—' : hub.password}',
        style: NoklyrTheme.monoStyle(context, fontSize: 12)),
  );

  Widget _guestBody(BuildContext context, GameNetSession s) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(children: [
        const NoklyrStatusPill(label: 'CONNECTÉ', tone: NoklyrTone.success, showDot: true),
        const SizedBox(width: 8),
        Expanded(child: Text('Invité chez ${s.invite?.hostName ?? s.shareName}', maxLines: 1, overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600))),
      ]),
      const SizedBox(height: 4),
      Text('${widget.game.title} · ${_labels[s.mode]!.$1}', style: Theme.of(context).textTheme.bodySmall),
      const SizedBox(height: 8),
      _players(context, s, GameNetRole.guest),
      const SizedBox(height: 12),
      SizedBox(width: double.infinity, child: OutlinedButton(onPressed: _end, child: const Text('Quitter'))),
    ],
  );

  Widget _players(BuildContext context, GameNetSession s, GameNetRole role) {
    final seenIds = <String>{};
    String? hostLabel;
    for (final p in s.players) {
      if (p.id == 'host' && p.name.trim().isNotEmpty) {
        hostLabel = p.name.trim();
        break;
      }
    }
    hostLabel ??= s.invite?.hostName;
    final rows = <(String, bool)>[
      if (role == GameNetRole.host) (_effectivePlayerName, true),
      if (role != GameNetRole.host && (hostLabel ?? '').trim().isNotEmpty)
        (hostLabel!.trim(), false),
      if (role != GameNetRole.host) (_effectivePlayerName, true),
      for (final p in s.players)
        if (seenIds.add(p.id) &&
            !(role != GameNetRole.host && p.id == 'host'))
          (p.name, false),
    ].where((r) => r.$1.trim().isNotEmpty).toList();
    final count = s.playerCount;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      NoklyrSectionHeader(title: 'Joueurs', trailing: NoklyrStatusPill(label: '$count ${count > 1 ? 'JOUEURS' : 'JOUEUR'}')),
      for (final (name, you) in rows)
        Padding(padding: const EdgeInsets.only(bottom: 6), child: _playerRow(context, you ? '$name (vous)' : name)),
    ]);
  }

  Widget _playerRow(BuildContext context, String label) => Row(children: [
    Icon(Icons.person_outline, size: 15, color: Theme.of(context).colorScheme.onSurfaceVariant),
    const SizedBox(width: 8),
    Expanded(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis)),
  ]);
}
