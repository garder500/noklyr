import 'package:flutter/foundation.dart';
import 'package:noklyr/data/repositories/cockpit_repository.dart';
import 'package:noklyr/data/services/on_device_ai_service.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

/// Presentation state & commands for the Business Cockpit tab
/// (Projects, AI-generated declarative Panels/Charts, & AICore Quick Translate).
class CockpitViewModel extends ChangeNotifier {
  CockpitViewModel({
    required this._repository,
    required this.onDeviceAi,
  });

  final CockpitRepository _repository;
  final OnDeviceAiService onDeviceAi;

  List<NoklyrProject> _projects = const [];
  List<DashboardPanel> _panels = const [];
  String? _selectedProjectId; // null = All
  bool _aiCoreAvailable = false;
  bool _isLoading = false;

  List<NoklyrProject> get projects => _projects;
  List<DashboardPanel> get panels => _panels;
  String? get selectedProjectId => _selectedProjectId;
  bool get aiCoreAvailable => _aiCoreAvailable;
  bool get isLoading => _isLoading;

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
    return panel;
  }

  Future<void> deletePanel(String id) async {
    await _repository.deletePanel(id);
    await reload();
  }
}
