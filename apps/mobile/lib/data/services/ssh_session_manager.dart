import 'package:flutter/foundation.dart';
import 'package:noklyr/data/services/ssh_service.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

/// Manages multiple concurrent interactive SSH terminal sessions in background.
class SshSessionManager extends ChangeNotifier {
  SshSessionManager({SshService? sshService})
      : _sshService = sshService ?? const SshService();

  final SshService _sshService;
  final Map<String, SshTerminalSession> _sessions = {};

  List<SshTerminalSession> get activeSessions => _sessions.values.toList();

  SshTerminalSession? sessionFor(String nodeId) => _sessions[nodeId];

  bool hasSession(String nodeId) => _sessions.containsKey(nodeId);

  /// Opens a new SSH PTY session for [node] or returns the existing live one.
  Future<
      ({
        SshTerminalSession session,
        String? verifiedFingerprint,
        String? verifiedJumpFingerprint,
      })> openOrReuse(
    SshNode node, {
    SshKeyRecord? key,
    String? trustFingerprint,
    SshNode? jumpNode,
    SshKeyRecord? jumpKey,
    String? jumpTrustFingerprint,
  }) async {
    final existing = _sessions[node.id];
    if (existing != null && !existing.isClosed) {
      return (
        session: existing,
        verifiedFingerprint: null,
        verifiedJumpFingerprint: null,
      );
    }

    final result = await _sshService.openShellSession(
      node,
      key: key,
      trustFingerprint: trustFingerprint,
      jumpNode: jumpNode,
      jumpKey: jumpKey,
      jumpTrustFingerprint: jumpTrustFingerprint,
      onClosed: () {
        notifyListeners();
      },
    );

    _sessions[node.id] = result.session;
    notifyListeners();
    return (
      session: result.session,
      verifiedFingerprint: result.fingerprint,
      verifiedJumpFingerprint: result.jumpFingerprint,
    );
  }

  Future<void> closeSession(String nodeId) async {
    final session = _sessions.remove(nodeId);
    if (session != null) {
      await session.close();
      notifyListeners();
    }
  }

  Future<void> closeAll() async {
    final values = _sessions.values.toList();
    _sessions.clear();
    for (final s in values) {
      await s.close();
    }
    notifyListeners();
  }

  @override
  void dispose() {
    for (final s in _sessions.values) {
      s.close();
    }
    _sessions.clear();
    super.dispose();
  }
}
