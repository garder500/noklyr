import 'dart:io';

import 'package:path/path.dart' as p;

/// First-launch onboarding marker stored in the app support directory.
///
/// A plain marker file keeps this dependency-free (no `shared_preferences`)
/// and testable: the support directory is injected, so a test can point it at
/// a temporary folder and exercise the real read/write path.
class OnboardingService {
  OnboardingService({
    required this.supportDir,
    this.markerFileName = 'onboarding_v1.done',
  });

  /// Directory owned by the app (`getApplicationSupportDirectory()`).
  final Directory supportDir;

  /// Versioned marker name: bump it to replay onboarding after a redesign.
  final String markerFileName;

  File get markerFile => File(p.join(supportDir.path, markerFileName));

  /// `true` once the onboarding has been seen and dismissed.
  Future<bool> isCompleted() async {
    try {
      return await markerFile.exists();
    } on FileSystemException {
      return false;
    }
  }

  /// Persists the marker (created on demand, content is the completion date).
  Future<void> markCompleted() async {
    await supportDir.create(recursive: true);
    await markerFile.writeAsString(
      '${DateTime.now().toUtc().toIso8601String()}\n',
      flush: true,
    );
  }

  /// Removes the marker so the next launch replays the onboarding.
  Future<void> reset() async {
    final file = markerFile;
    if (await file.exists()) {
      await file.delete();
    }
  }
}
