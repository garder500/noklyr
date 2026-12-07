import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/services/mcp_oauth_service.dart';
import 'package:noklyr/ui/core/l10n/locale_controller.dart';
import 'package:noklyr/ui/core/widgets/noklyr_error_banner.dart';
import 'package:webview_flutter/webview_flutter.dart';

/// Full-screen OAuth authorization page.
///
/// Nothing listens on the loopback port in the app, so the redirect is caught
/// as a navigation request and returned to the caller: the page itself is never
/// loaded. Every other navigation (including a 303 from `/oauth/authorize` to
/// `/oauth/login`) is followed normally by the web view.
class McpOAuthLoginView extends StatefulWidget {
  const McpOAuthLoginView({super.key, required this.authorizeUrl});

  /// The PKCE authorization URL built by [McpOAuthSession.begin].
  final Uri authorizeUrl;

  /// Pushes the page and resolves with the loopback redirect, or null when the
  /// user cancels or backs out.
  static Future<Uri?> show(BuildContext context, Uri authorizeUrl) {
    return Navigator.of(context).push<Uri>(
      MaterialPageRoute<Uri>(
        fullscreenDialog: true,
        builder: (_) => McpOAuthLoginView(authorizeUrl: authorizeUrl),
      ),
    );
  }

  @override
  State<McpOAuthLoginView> createState() => _McpOAuthLoginViewState();
}

class _McpOAuthLoginViewState extends State<McpOAuthLoginView> {
  late final WebViewController _controller;
  double _progress = 0;
  String? _error;
  bool _finished = false;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (progress) {
            if (!mounted) return;
            setState(() => _progress = progress / 100);
          },
          onWebResourceError: (error) {
            // A missing image or favicon must not hide a working login page.
            if (error.isForMainFrame == false || !mounted) return;
            setState(() {
              _error = context.tr(
                'Chargement impossible : ${error.description}',
                'Unable to load page: ${error.description}',
              );
            });
          },
          onNavigationRequest: (request) {
            final redirect = Uri.tryParse(request.url);
            if (redirect != null && _isLoopbackRedirect(redirect)) {
              _finish(redirect);
              return NavigationDecision.prevent;
            }
            return NavigationDecision.navigate;
          },
        ),
      )
      ..loadRequest(widget.authorizeUrl);
  }

  /// Exactly the registered redirect URI, query string included, so the code
  /// and state reach [McpOAuthSession.complete] untouched.
  static bool _isLoopbackRedirect(Uri uri) =>
      uri.toString().startsWith(McpOAuthService.loopbackRedirectUri);

  void _finish(Uri redirect) {
    if (_finished) return;
    _finished = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).pop(redirect);
    });
  }

  void _cancel() {
    if (_finished) return;
    _finished = true;
    Navigator.of(context).pop();
  }

  Future<void> _goBack() async {
    if (await _controller.canGoBack()) {
      await _controller.goBack();
      return;
    }
    _cancel();
  }

  void _retry() {
    setState(() => _error = null);
    _controller.reload();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: context.l10n.actionBack,
          icon: const Icon(Icons.arrow_back),
          onPressed: _goBack,
        ),
        title: Text(
          context.tr('Connexion au serveur MCP', 'MCP Server Sign-in'),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: TextButton(
              onPressed: _cancel,
              child: Text(context.l10n.actionCancel),
            ),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            SizedBox(
              height: 2,
              child: _progress < 1
                  ? LinearProgressIndicator(
                      value: _progress == 0 ? null : _progress,
                    )
                  : null,
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    NoklyrErrorBanner(
                      message: _error!,
                      onDismiss: () => setState(() => _error = null),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: _retry,
                      icon: const Icon(Icons.refresh, size: 16),
                      label: Text(context.l10n.actionRetry),
                    ),
                  ],
                ),
              ),
            Expanded(
              child: Container(
                margin: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                decoration: BoxDecoration(
                  color: cs.surface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: cs.outline),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: WebViewWidget(controller: _controller),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
