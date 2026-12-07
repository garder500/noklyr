import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/l10n/locale_controller.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';

/// OAuth state of one external MCP server, as the UI presents it.
enum McpOAuthState { disconnected, connected, refreshable, expired }

/// True when [authHeader] is a stored `WWW-Authenticate` challenge naming the
/// protected-resource metadata: the server speaks OAuth but is not connected.
bool isOAuthChallenge(String? authHeader) {
  final raw = authHeader?.trim().toLowerCase() ?? '';
  return raw.contains('resource_metadata=');
}

/// Null when [server] is not an OAuth server (neither connected nor carrying
/// an OAuth challenge), so callers can fall back to the header summary.
/// When [transientRefreshFailed] is true and a `refresh_token` exists, the UI
/// transitions cleanly to [McpOAuthState.refreshable] without invalidating the session.
McpOAuthState? mcpOAuthStateOf(
  ExternalMcpServer? server, {
  bool transientRefreshFailed = false,
}) {
  if (server == null) return McpOAuthState.disconnected;
  final oauth = server.oauth;
  if (oauth != null) {
    if (transientRefreshFailed && oauth.canAutoRefresh) {
      return McpOAuthState.refreshable;
    }
    if (!oauth.isExpired) return McpOAuthState.connected;
    return oauth.canAutoRefresh
        ? McpOAuthState.refreshable
        : McpOAuthState.expired;
  }
  return isOAuthChallenge(server.authHeader)
      ? McpOAuthState.disconnected
      : null;
}

String mcpOAuthStateLabel(McpOAuthState state, {BuildContext? context}) {
  final en = context?.isEnglish ?? false;
  return switch (state) {
    McpOAuthState.connected => en ? 'OAuth · connected' : 'OAuth · connecté',
    McpOAuthState.refreshable => 'OAuth · auto-refresh',
    McpOAuthState.expired => en ? 'OAuth · expired' : 'OAuth · expiré',
    McpOAuthState.disconnected =>
      en ? 'OAuth · disconnected' : 'OAuth · non connecté',
  };
}

/// Reusable OAuth status card: no network, only injected callbacks. It renders
/// the states of a server connection and the actions allowed in each.
class McpOAuthStatusCard extends StatelessWidget {
  const McpOAuthStatusCard({
    super.key,
    required this.server,
    this.onConnect,
    this.onRefresh,
    this.onReconnect,
    this.onDisconnect,
    this.busy = false,
    this.transientRefreshFailed = false,
  });

  /// The persisted row the card describes; null before the first save.
  final ExternalMcpServer? server;
  final VoidCallback? onConnect;
  final VoidCallback? onRefresh;
  final VoidCallback? onReconnect;
  final VoidCallback? onDisconnect;
  final bool busy;
  final bool transientRefreshFailed;

  McpOAuthState get _state =>
      mcpOAuthStateOf(
        server,
        transientRefreshFailed: transientRefreshFailed,
      ) ??
      McpOAuthState.disconnected;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final sem = NoklyrTheme.semantic(context);
    final state = _state;
    final accent = switch (state) {
      McpOAuthState.connected => sem.success,
      McpOAuthState.refreshable => sem.warning,
      McpOAuthState.expired => sem.danger,
      McpOAuthState.disconnected => cs.onSurfaceVariant,
    };
    final background = switch (state) {
      McpOAuthState.connected => sem.successBg,
      McpOAuthState.refreshable => sem.warningBg,
      McpOAuthState.expired => sem.dangerBg,
      McpOAuthState.disconnected => cs.surfaceContainerHighest,
    };

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: accent.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(_iconFor(state), size: 16, color: accent),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _titleFor(context, state),
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: cs.onSurface,
                  ),
                ),
              ),
              if (busy)
                SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: accent,
                  ),
                )
              else if (state == McpOAuthState.connected)
                _StateBadge(
                  label: context.l10n.statusConnected,
                  color: sem.success,
                  background: sem.successBg,
                )
              else if (state == McpOAuthState.refreshable)
                _StateBadge(
                  label: 'Auto-refresh',
                  color: sem.warning,
                  background: sem.warningBg,
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            _detailFor(context, state),
            style: NoklyrTheme.monoStyle(
              context,
              fontSize: 11,
            ).copyWith(color: cs.onSurfaceVariant, height: 1.35),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: _actions(context, state),
          ),
        ],
      ),
    );
  }

  List<Widget> _actions(BuildContext context, McpOAuthState state) {
    final l10n = context.l10n;
    return switch (state) {
      McpOAuthState.connected => [
        OutlinedButton(
          onPressed: busy ? null : onReconnect,
          child: Text(l10n.mcpOAuthReconnect),
        ),
        TextButton(
          onPressed: busy ? null : onDisconnect,
          child: Text(l10n.mcpOAuthDisconnect),
        ),
      ],
      McpOAuthState.refreshable => [
        FilledButton.icon(
          onPressed: busy ? null : onRefresh,
          icon: const Icon(Icons.refresh, size: 16),
          label: Text(l10n.actionRefresh),
        ),
        OutlinedButton(
          onPressed: busy ? null : onReconnect,
          child: Text(l10n.mcpOAuthReconnect),
        ),
        TextButton(
          onPressed: busy ? null : onDisconnect,
          child: Text(l10n.mcpOAuthDisconnect),
        ),
      ],
      McpOAuthState.expired => [
        FilledButton(
          onPressed: busy ? null : onReconnect,
          child: Text(l10n.mcpOAuthReconnect),
        ),
        TextButton(
          onPressed: busy ? null : onDisconnect,
          child: Text(l10n.mcpOAuthDisconnect),
        ),
      ],
      McpOAuthState.disconnected => [
        FilledButton.icon(
          onPressed: busy ? null : onConnect,
          icon: const Icon(Icons.login, size: 16),
          label: Text(context.tr('Se connecter', 'Sign in')),
        ),
      ],
    };
  }

  String _titleFor(BuildContext context, McpOAuthState state) => switch (state) {
    McpOAuthState.connected => context.tr(
      'Autorisation OAuth active',
      'Active OAuth authorization',
    ),
    McpOAuthState.refreshable => context.tr(
      'Jeton renouvelable automatiquement',
      'Token auto-refreshable',
    ),
    McpOAuthState.expired => context.tr(
      'Connexion expirée — reconnecte-toi',
      'Connection expired — sign in again',
    ),
    McpOAuthState.disconnected => context.tr(
      'Autorisation OAuth 2.1',
      'OAuth 2.1 authorization',
    ),
  };

  String _detailFor(BuildContext context, McpOAuthState state) {
    final oauth = server?.oauth;
    final loc = context.langCode;
    switch (state) {
      case McpOAuthState.connected:
        final expiresAt = oauth?.expiresAt;
        if (expiresAt == null) {
          return context.tr(
            'Jeton d’accès actif, sans date d’expiration annoncée.',
            'Active access token, no expiration announced.',
          );
        }
        return context.tr(
          'Jeton valable jusqu’au ${formatOAuthDate(expiresAt, locale: loc)}.',
          'Token valid until ${formatOAuthDate(expiresAt, locale: loc)}.',
        );
      case McpOAuthState.refreshable:
        final expiresAt = oauth?.expiresAt;
        if (expiresAt == null) {
          return context.tr(
            'Le jeton d’accès sera renouvelé automatiquement au prochain appel.',
            'Access token will be refreshed automatically on the next call.',
          );
        }
        return context.tr(
          'Jeton expiré le ${formatOAuthDate(expiresAt, locale: loc)} · un jeton de renouvellement est prêt.',
          'Token expired on ${formatOAuthDate(expiresAt, locale: loc)} · a refresh token is ready.',
        );
      case McpOAuthState.expired:
        final expiresAt = oauth?.expiresAt;
        if (expiresAt == null) {
          return context.tr(
            'Le jeton d’accès n’est plus valide.',
            'Access token is no longer valid.',
          );
        }
        return context.tr(
          'Jeton expiré le ${formatOAuthDate(expiresAt, locale: loc)} (aucun refresh token).',
          'Token expired on ${formatOAuthDate(expiresAt, locale: loc)} (no refresh token).',
        );
      case McpOAuthState.disconnected:
        return context.tr(
          'Ce serveur exige une autorisation OAuth 2.1 : connecte-toi pour que Noklyr obtienne un jeton d’accès.',
          'This server requires OAuth 2.1 authorization: sign in so Noklyr can obtain an access token.',
        );
    }
  }

  IconData _iconFor(McpOAuthState state) => switch (state) {
    McpOAuthState.connected => Icons.verified_user_outlined,
    McpOAuthState.refreshable => Icons.autorenew,
    McpOAuthState.expired => Icons.error_outline,
    McpOAuthState.disconnected => Icons.key_outlined,
  };
}

/// Small pill used by the server list for its OAuth state.
class McpOAuthStateChip extends StatelessWidget {
  const McpOAuthStateChip({super.key, required this.state});

  final McpOAuthState state;

  @override
  Widget build(BuildContext context) {
    final sem = NoklyrTheme.semantic(context);
    final color = switch (state) {
      McpOAuthState.connected => sem.success,
      McpOAuthState.refreshable => sem.warning,
      McpOAuthState.expired => sem.danger,
      McpOAuthState.disconnected => Theme.of(
        context,
      ).colorScheme.onSurfaceVariant,
    };
    return _StateBadge(
      label: mcpOAuthStateLabel(state, context: context),
      color: color,
      background: color.withValues(alpha: 0.12),
    );
  }
}

class _StateBadge extends StatelessWidget {
  const _StateBadge({
    required this.label,
    required this.color,
    required this.background,
  });

  final String label;
  final Color color;
  final Color background;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Text(
        label,
        style: NoklyrTheme.monoStyle(
          context,
          fontSize: 10,
        ).copyWith(color: color, fontWeight: FontWeight.w600),
      ),
    );
  }
}

/// Formatted token expiry date/time in the device time zone and active locale.
String formatOAuthDate(DateTime date, {String locale = 'fr'}) {
  final local = date.toLocal();
  try {
    if (locale.startsWith('en')) {
      return DateFormat.yMMMd(locale).add_Hm().format(local);
    }
    return DateFormat("dd/MM/yyyy 'à' HH:mm", locale).format(local);
  } catch (_) {
    String two(int value) => value.toString().padLeft(2, '0');
    if (locale.startsWith('en')) {
      return '${local.year}-${two(local.month)}-${two(local.day)} '
          '${two(local.hour)}:${two(local.minute)}';
    }
    return '${two(local.day)}/${two(local.month)}/${local.year} '
        'à ${two(local.hour)}:${two(local.minute)}';
  }
}
