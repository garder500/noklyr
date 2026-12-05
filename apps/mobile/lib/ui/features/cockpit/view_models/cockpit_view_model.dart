import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:noklyr/data/repositories/cockpit_repository.dart';
import 'package:noklyr/data/services/on_device_ai_service.dart';
import 'package:noklyr/data/services/panel_source_service.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

/// Presentation state & commands for the Business Cockpit tab
/// (Projects, AI-generated declarative Panels/Charts, & AICore Quick Translate).
class CockpitViewModel extends ChangeNotifier {
  CockpitViewModel({
    required this._repository,
    required this.onDeviceAi,
    PanelSourceService? panelSources,
  }) : _panelSources = panelSources ?? PanelSourceService();

  final CockpitRepository _repository;
  final OnDeviceAiService onDeviceAi;
  final PanelSourceService _panelSources;

  List<NoklyrProject> _projects = const [];
  List<DashboardPanel> _panels = const [];
  String? _selectedProjectId; // null = All
  bool _aiCoreAvailable = false;
  bool _isLoading = false;

  /// Live panels: which ones are fetching, when they last succeeded, and the
  /// last error. Kept per panel so one dead endpoint never hides the others.
  final Set<String> _refreshing = {};
  final Map<String, DateTime> _lastRefresh = {};
  final Map<String, String> _panelErrors = {};
  Timer? _ticker;

  List<NoklyrProject> get projects => _projects;
  List<DashboardPanel> get panels => _panels;
  String? get selectedProjectId => _selectedProjectId;
  bool get aiCoreAvailable => _aiCoreAvailable;
  bool get isLoading => _isLoading;

  bool isPanelRefreshing(String id) => _refreshing.contains(id);
  DateTime? lastRefreshFor(String id) => _lastRefresh[id];
  String? panelErrorFor(String id) => _panelErrors[id];

  /// A panel is live when it carries a usable source binding.
  static PanelDataSource? sourceOf(DashboardPanel panel) =>
      PanelDataSource.parse(panel.dataSourceJson);

  /// Polls every live panel. The tick is a cheap check: each panel is fetched
  /// only when its own interval has elapsed, so they can differ.
  void startAutoRefresh() {
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(seconds: 20), (_) {
      refreshLivePanels();
    });
    refreshLivePanels();
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  Future<void> refreshLivePanels({bool force = false}) async {
    final now = DateTime.now();
    for (final panel in List<DashboardPanel>.of(_panels)) {
      final source = sourceOf(panel);
      if (source == null) continue;
      final last = _lastRefresh[panel.id];
      final due =
          last == null ||
          now.difference(last).inSeconds >= source.refreshSeconds;
      if (!due && !force) continue;
      // Do not queue a second fetch while one is in flight.
      if (_refreshing.contains(panel.id)) continue;
      await refreshPanel(panel.id);
    }
  }

  Future<void> refreshPanel(String id) async {
    final panel = _panels.where((p) => p.id == id).firstOrNull;
    if (panel == null) return;
    final source = sourceOf(panel);
    if (source == null) return;
    _refreshing.add(id);
    _panelErrors.remove(id);
    notifyListeners();
    try {
      final payload = await _panelSources.fetchPayload(source);
      await _repository.updatePanelPayload(id, payload);
      _lastRefresh[id] = DateTime.now();
      _panels = await _repository.listPanels(projectId: _selectedProjectId);
    } on PanelSourceException catch (error) {
      _panelErrors[id] = error.message;
    } catch (error) {
      _panelErrors[id] = 'Échec du rafraîchissement : $error';
    } finally {
      _refreshing.remove(id);
      notifyListeners();
    }
  }

  /// Attaches (or clears) the live source of a panel, then fetches once.
  Future<void> updatePanelSource(String id, String? dataSourceJson) async {
    await _repository.updatePanelSource(id, dataSourceJson);
    await reload();
    if (dataSourceJson != null) await refreshPanel(id);
  }

  Future<void> initialize() async {
    _isLoading = true;
    notifyListeners();
    try {
      _projects = await _repository.listProjects();
      _panels = await _repository.listPanels(projectId: _selectedProjectId);
      _aiCoreAvailable = await onDeviceAi.isAiCoreAvailable();
    } finally {
      _isLoading = false;
      notifyListeners();
    }
    startAutoRefresh();
  }

  Future<void> reload() async {
    _projects = await _repository.listProjects();
    _panels = await _repository.listPanels(projectId: _selectedProjectId);
    notifyListeners();
  }

  Future<void> selectProject(String? projectId) async {
    _selectedProjectId = projectId;
    _panels = await _repository.listPanels(projectId: _selectedProjectId);
    notifyListeners();
  }

  Future<NoklyrProject> createProject({
    required String name,
    String? description,
  }) async {
    final created = await _repository.createProject(
      name: name,
      description: description,
    );
    await reload();
    return created;
  }

  Future<void> renameProject(String id, String name) async {
    await _repository.renameProject(id, name);
    await reload();
  }

  Future<void> deleteProject(String id) async {
    await _repository.deleteProject(id);
    if (_selectedProjectId == id) _selectedProjectId = null;
    await reload();
  }

  Future<DashboardPanel> createPanel({
    String? projectId,
    required String title,
    String? subtitle,
    required DashboardPanelKind kind,
    required String payloadJson,
    String? dataSourceJson,
  }) async {
    final panel = await _repository.savePanel(
      projectId: projectId ?? _selectedProjectId,
      title: title,
      subtitle: subtitle,
      kind: kind,
      payloadJson: payloadJson,
      dataSourceJson: dataSourceJson,
    );
    await reload();
    if (dataSourceJson != null) await refreshPanel(panel.id);
    return panel;
  }

  /// Creates or updates a panel from the editor sheet. Editing keeps the panel's
  /// project binding; the payload is always written explicitly.
  Future<DashboardPanel> savePanelDraft({
    String? id,
    required String title,
    String? subtitle,
    required DashboardPanelKind kind,
    required String payloadJson,
    String? dataSourceJson,
  }) async {
    final existing = id == null
        ? null
        : _panels.where((p) => p.id == id).firstOrNull;
    final panel = await _repository.savePanel(
      id: id,
      projectId: existing?.projectId ?? _selectedProjectId,
      title: title,
      subtitle: subtitle,
      kind: kind,
      payloadJson: payloadJson,
      dataSourceJson: dataSourceJson,
    );
    await reload();
    if (dataSourceJson != null) await refreshPanel(panel.id);
    return panel;
  }

  Future<void> deletePanel(String id) async {
    await _repository.deletePanel(id);
    await reload();
  }
}
