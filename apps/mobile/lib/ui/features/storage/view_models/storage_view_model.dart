import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:noklyr/data/repositories/storage_repository.dart';
import 'package:noklyr/data/services/s3_service.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

/// Presentation state & commands for the Storage (S3 SigV4) tab.
///
/// Supports both account-level discovery profiles (`bucket == ''`, navigating
/// Account -> Buckets -> Prefixes/Objects) and single-bucket pinned profiles.
class StorageViewModel extends ChangeNotifier {
  StorageViewModel({
    required this._repository,
    S3Service? s3Service,
  }) : _s3Service = s3Service ?? S3Service();

  final StorageRepository _repository;
  final S3Service _s3Service;

  StorageRepository get repository => _repository;

  List<S3Profile> _profiles = const [];
  String? _selectedProfileId;
  String? _activeBucket;
  String _currentPrefix = '';
  String _searchQuery = '';
  List<S3BucketInfo> _discoveredBuckets = const [];
  List<S3ObjectEntry> _entries = const [];
  String? _nextContinuationToken;
  bool _isLoadingProfiles = false;
  bool _isLoadingBuckets = false;
  bool _isLoadingObjects = false;
  bool _isLoadingMore = false;
  String? _error;

  List<S3Profile> get profiles => _profiles;
  String get currentPrefix => _currentPrefix;
  String get searchQuery => _searchQuery;
  List<S3BucketInfo> get discoveredBuckets => _discoveredBuckets;
  bool get isLoadingProfiles => _isLoadingProfiles;
  bool get isLoadingBuckets => _isLoadingBuckets;
  bool get isLoadingObjects => _isLoadingObjects;
  bool get isLoadingMore => _isLoadingMore;
  bool get hasMoreObjects =>
      _nextContinuationToken != null && _nextContinuationToken!.isNotEmpty;
  String? get error => _error;

  S3Profile? get selectedProfile {
    if (_profiles.isEmpty) return null;
    for (final p in _profiles) {
      if (p.id == _selectedProfileId) return p;
    }
    return _profiles.first;
  }

  /// Effective bucket currently open, or `null` when browsing the bucket list
  /// of a discovery-mode profile.
  String? get activeBucket {
    final profile = selectedProfile;
    if (profile == null) return null;
    if (profile.hasPinnedBucket) return profile.bucket.trim();
    return _activeBucket;
  }

  /// True when the selected profile uses discovery mode and no bucket is open yet.
  bool get isBrowsingBuckets {
    final profile = selectedProfile;
    return profile != null && profile.isDiscoveryMode && _activeBucket == null;
  }

  /// True when tapping Up/Back moves to a parent prefix or back to the bucket list.
  bool get canNavigateUp {
    final profile = selectedProfile;
    if (profile == null) return false;
    if (_currentPrefix.isNotEmpty) return true;
    return profile.isDiscoveryMode && _activeBucket != null;
  }

  List<S3BucketInfo> get filteredBuckets {
    final q = _searchQuery.trim().toLowerCase();
    if (q.isEmpty) return _discoveredBuckets;
    return _discoveredBuckets
        .where((b) => b.name.toLowerCase().contains(q))
        .toList();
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
    _activeBucket = null;
    _currentPrefix = '';
    _searchQuery = '';
    _discoveredBuckets = const [];
    _entries = const [];
    _nextContinuationToken = null;
    _error = null;
    notifyListeners();
    if (fetch) {
      await refresh();
    }
  }

  void setSearchQuery(String query) {
    _searchQuery = query;
    notifyListeners();
  }

  Future<void> openBucket(String bucketName, {bool fetch = true}) async {
    final clean = bucketName.trim();
    if (clean.isEmpty) return;
    _activeBucket = clean;
    _currentPrefix = '';
    _searchQuery = '';
    _entries = const [];
    _nextContinuationToken = null;
    _error = null;
    notifyListeners();
    if (fetch) {
      await refreshObjects();
    }
  }

  Future<void> closeBucket() async {
    final profile = selectedProfile;
    if (profile == null || profile.hasPinnedBucket) return;
    _activeBucket = null;
    _currentPrefix = '';
    _searchQuery = '';
    _entries = const [];
    _nextContinuationToken = null;
    _error = null;
    notifyListeners();
    if (_discoveredBuckets.isEmpty) {
      await refreshBuckets();
    }
  }

  Future<void> navigateToPrefix(String prefix) async {
    _currentPrefix = prefix;
    _nextContinuationToken = null;
    await refreshObjects();
  }

  Future<void> navigateUp() async {
    if (_currentPrefix.isEmpty) {
      await closeBucket();
      return;
    }
    final segments = breadcrumbSegments;
    if (segments.length <= 1) {
      await navigateToPrefix('');
    } else {
      final parent = '${segments.sublist(0, segments.length - 1).join('/')}/';
      await navigateToPrefix(parent);
    }
  }

  Future<void> refresh() async {
    if (selectedProfile == null) return;
    if (isBrowsingBuckets) {
      await refreshBuckets();
    } else {
      await refreshObjects();
    }
  }

  Future<void> refreshBuckets() async {
    final profile = selectedProfile;
    if (profile == null) return;

    _isLoadingBuckets = true;
    _error = null;
    notifyListeners();

    try {
      _discoveredBuckets = await _s3Service.listBuckets(profile);
    } catch (e) {
      _error = e.toString();
    } finally {
      _isLoadingBuckets = false;
      notifyListeners();
    }
  }

  Future<void> refreshObjects() async {
    final profile = selectedProfile;
    final bucket = activeBucket;
    if (profile == null) return;
    if (bucket == null || bucket.isEmpty) {
      await refreshBuckets();
      return;
    }

    _isLoadingObjects = true;
    _error = null;
    notifyListeners();

    try {
      final page = await _s3Service.listObjectsPage(
        profile,
        bucket: bucket,
        prefix: _currentPrefix,
      );
      _entries = page.entries;
      _nextContinuationToken = page.nextContinuationToken;
    } catch (e) {
      _error = e.toString();
    } finally {
      _isLoadingObjects = false;
      notifyListeners();
    }
  }

  Future<void> loadMoreObjects() async {
    final profile = selectedProfile;
    final bucket = activeBucket;
    final token = _nextContinuationToken;
    if (profile == null ||
        bucket == null ||
        bucket.isEmpty ||
        token == null ||
        token.isEmpty ||
        _isLoadingMore ||
        _isLoadingObjects) {
      return;
    }

    _isLoadingMore = true;
    _error = null;
    notifyListeners();

    try {
      final page = await _s3Service.listObjectsPage(
        profile,
        bucket: bucket,
        prefix: _currentPrefix,
        continuationToken: token,
      );
      final seenKeys = {for (final e in _entries) e.key};
      _entries = [
        ..._entries,
        for (final entry in page.entries)
          if (seenKeys.add(entry.key)) entry,
      ];
      _nextContinuationToken = page.nextContinuationToken;
    } catch (e) {
      _error = e.toString();
    } finally {
      _isLoadingMore = false;
      notifyListeners();
    }
  }

  /// Validates unsaved credentials in [AddS3ProfileView] by running `ListBuckets`.
  Future<List<S3BucketInfo>> testAndDiscoverBuckets({
    required S3ProviderPreset provider,
    required String endpoint,
    required String region,
    required String accessKeyId,
    required String secretAccessKey,
    bool pathStyle = true,
  }) {
    final draft = S3Profile(
      id: 'draft',
      label: 'draft',
      provider: provider,
      endpoint: endpoint.trim(),
      region: region.trim().isEmpty ? provider.defaultRegion : region.trim(),
      bucket: '',
      accessKeyId: accessKeyId.trim(),
      secretAccessKey: secretAccessKey.trim(),
      pathStyle: pathStyle,
      createdAt: DateTime.now(),
    );
    return _s3Service.listBuckets(draft);
  }

  Future<S3Profile> addProfile({
    required String label,
    required S3ProviderPreset provider,
    required String endpoint,
    required String region,
    String bucket = '',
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
    _activeBucket = null;
    _currentPrefix = '';
    _discoveredBuckets = const [];
    _entries = const [];
    _nextContinuationToken = null;
    _error = null;
    notifyListeners();
    return created;
  }

  Future<void> updateProfile(S3Profile profile) async {
    final prev = _profiles.where((p) => p.id == profile.id).firstOrNull;
    await _repository.updateProfile(profile);
    _profiles = await _repository.listProfiles();
    if (profile.id == _selectedProfileId &&
        prev != null &&
        (prev.bucket != profile.bucket ||
            prev.endpoint != profile.endpoint ||
            prev.region != profile.region ||
            prev.pathStyle != profile.pathStyle)) {
      _activeBucket = null;
      _currentPrefix = '';
      _discoveredBuckets = const [];
      _entries = const [];
      _nextContinuationToken = null;
      _error = null;
    }
    notifyListeners();
  }

  Future<void> deleteProfile(String id) async {
    await _repository.deleteProfile(id);
    _profiles = await _repository.listProfiles();
    if (_selectedProfileId == id) {
      _selectedProfileId = _profiles.isEmpty ? null : _profiles.first.id;
      _activeBucket = null;
      _currentPrefix = '';
      _discoveredBuckets = const [];
      _entries = const [];
      _nextContinuationToken = null;
      _error = null;
    }
    notifyListeners();
  }

  Future<void> createBucket(String bucketName) async {
    final profile = selectedProfile!;
    await _s3Service.createBucket(profile, bucketName);
    await refreshBuckets();
  }

  Future<void> createFolder(String folderName) async {
    final profile = selectedProfile!;
    final bucket = activeBucket;
    final clean = folderName.trim().replaceAll(RegExp(r'^/+|/+$'), '');
    if (clean.isEmpty) return;
    await _s3Service.createFolder(
      profile,
      '$_currentPrefix$clean/',
      bucket: bucket,
    );
    await refreshObjects();
  }

  Future<Uint8List> getObjectBytes(String key) async {
    final profile = selectedProfile!;
    return _s3Service.getObjectBytes(profile, key, bucket: activeBucket);
  }

  Future<void> putTextFile(String key, String content) async {
    final profile = selectedProfile!;
    final bytes = Uint8List.fromList(utf8.encode(content));
    await _s3Service.putObjectBytes(
      profile,
      key,
      bytes,
      bucket: activeBucket,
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
      bucket: activeBucket,
      contentType: _guessContentType(fileName),
    );
    await refreshObjects();
  }

  Future<void> deleteObject(String key) async {
    final profile = selectedProfile!;
    await _s3Service.deleteObject(profile, key, bucket: activeBucket);
    await refreshObjects();
  }

  Uri generatePresignedUrl(
    String key, {
    Duration expires = const Duration(minutes: 15),
  }) {
    final profile = selectedProfile!;
    return _s3Service.generatePresignedGetUrl(
      profile,
      key,
      bucket: activeBucket,
      expires: expires,
    );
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
