import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:noklyr/data/repositories/storage_repository.dart';
import 'package:noklyr/data/services/s3_service.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

/// Presentation state & commands for the Storage (S3 SigV4) tab.
class StorageViewModel extends ChangeNotifier {
  StorageViewModel({
    required this._repository,
    S3Service? s3Service,
  }) : _s3Service = s3Service ?? S3Service();

  final StorageRepository _repository;
  final S3Service _s3Service;

  List<S3Profile> _profiles = const [];
  String? _selectedProfileId;
  String _currentPrefix = '';
  String _searchQuery = '';
  List<S3ObjectEntry> _entries = const [];
  bool _isLoadingProfiles = false;
  bool _isLoadingObjects = false;
  String? _error;

  List<S3Profile> get profiles => _profiles;
  String get currentPrefix => _currentPrefix;
  String get searchQuery => _searchQuery;
  bool get isLoadingProfiles => _isLoadingProfiles;
  bool get isLoadingObjects => _isLoadingObjects;
  String? get error => _error;

  S3Profile? get selectedProfile {
    if (_profiles.isEmpty) return null;
    for (final p in _profiles) {
      if (p.id == _selectedProfileId) return p;
    }
    return _profiles.first;
  }

  List<S3ObjectEntry> get filteredEntries {
    final q = _searchQuery.trim().toLowerCase();
    if (q.isEmpty) return _entries;
    return _entries.where((e) => e.name.toLowerCase().contains(q)).toList();
  }

  List<String> get breadcrumbSegments {
    if (_currentPrefix.isEmpty) return const [];
    return _currentPrefix
        .split('/')
        .where((segment) => segment.isNotEmpty)
        .toList();
  }

  Future<void> initialize() async {
    _isLoadingProfiles = true;
    notifyListeners();
    try {
      _profiles = await _repository.listProfiles();
      if (_profiles.isNotEmpty) {
        _selectedProfileId ??= _profiles.first.id;
      }
    } finally {
      _isLoadingProfiles = false;
      notifyListeners();
    }
  }

  Future<void> selectProfile(String profileId, {bool fetch = true}) async {
    _selectedProfileId = profileId;
    _currentPrefix = '';
    _entries = const [];
    _error = null;
    notifyListeners();
    if (fetch) {
      await refreshObjects();
    }
  }

  void setSearchQuery(String query) {
    _searchQuery = query;
    notifyListeners();
  }

  Future<void> navigateToPrefix(String prefix) async {
    _currentPrefix = prefix;
    await refreshObjects();
  }

  Future<void> navigateUp() async {
    if (_currentPrefix.isEmpty) return;
    final segments = breadcrumbSegments;
    if (segments.length <= 1) {
      await navigateToPrefix('');
    } else {
      final parent = '${segments.sublist(0, segments.length - 1).join('/')}/';
      await navigateToPrefix(parent);
    }
  }

  Future<void> refreshObjects() async {
    final profile = selectedProfile;
    if (profile == null) return;

    _isLoadingObjects = true;
    _error = null;
    notifyListeners();

    try {
      _entries = await _s3Service.listObjects(profile, prefix: _currentPrefix);
    } catch (e) {
      _error = e.toString();
    } finally {
      _isLoadingObjects = false;
      notifyListeners();
    }
  }

  Future<S3Profile> addProfile({
    required String label,
    required S3ProviderPreset provider,
    required String endpoint,
    required String region,
    required String bucket,
    required String accessKeyId,
    required String secretAccessKey,
    bool pathStyle = true,
  }) async {
    final created = await _repository.createProfile(
      label: label,
      provider: provider,
      endpoint: endpoint,
      region: region,
      bucket: bucket,
      accessKeyId: accessKeyId,
      secretAccessKey: secretAccessKey,
      pathStyle: pathStyle,
    );
    _profiles = await _repository.listProfiles();
    _selectedProfileId = created.id;
    _currentPrefix = '';
    _entries = const [];
    _error = null;
    notifyListeners();
    return created;
  }

  Future<void> updateProfile(S3Profile profile) async {
    await _repository.updateProfile(profile);
    _profiles = await _repository.listProfiles();
    notifyListeners();
  }

  Future<void> deleteProfile(String id) async {
    await _repository.deleteProfile(id);
    _profiles = await _repository.listProfiles();
    if (_selectedProfileId == id) {
      _selectedProfileId = _profiles.isEmpty ? null : _profiles.first.id;
      _currentPrefix = '';
      _entries = const [];
      _error = null;
    }
    notifyListeners();
  }

  Future<Uint8List> getObjectBytes(String key) async {
    final profile = selectedProfile!;
    return _s3Service.getObjectBytes(profile, key);
  }

  Future<void> putTextFile(String key, String content) async {
    final profile = selectedProfile!;
    final bytes = Uint8List.fromList(utf8.encode(content));
    await _s3Service.putObjectBytes(
      profile,
      key,
      bytes,
      contentType: _guessContentType(key),
    );
    await refreshObjects();
  }

  Future<void> uploadBytes(String fileName, Uint8List bytes) async {
    final profile = selectedProfile!;
    final key = '$_currentPrefix$fileName';
    await _s3Service.putObjectBytes(
      profile,
      key,
      bytes,
      contentType: _guessContentType(fileName),
    );
    await refreshObjects();
  }

  Future<void> deleteObject(String key) async {
    final profile = selectedProfile!;
    await _s3Service.deleteObject(profile, key);
    await refreshObjects();
  }

  Uri generatePresignedUrl(
    String key, {
    Duration expires = const Duration(minutes: 15),
  }) {
    final profile = selectedProfile!;
    return _s3Service.generatePresignedGetUrl(profile, key, expires: expires);
  }

  static String _guessContentType(String key) {
    final lower = key.toLowerCase();
    if (lower.endsWith('.json')) return 'application/json; charset=utf-8';
    if (lower.endsWith('.yaml') || lower.endsWith('.yml')) {
      return 'application/x-yaml; charset=utf-8';
    }
    if (lower.endsWith('.txt') ||
        lower.endsWith('.log') ||
        lower.endsWith('.md') ||
        lower.endsWith('.env')) {
      return 'text/plain; charset=utf-8';
    }
    if (lower.endsWith('.png')) return 'image/png';
    if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) return 'image/jpeg';
    if (lower.endsWith('.webp')) return 'image/webp';
    return 'application/octet-stream';
  }
}
