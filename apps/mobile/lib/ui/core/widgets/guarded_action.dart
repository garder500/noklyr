import 'package:material_ui/material_ui.dart';

/// Runs [action] and reports any failure to the user instead of swallowing it.
///
/// Use this for fire-and-forget UI callbacks (toggles, one-shot device actions)
/// whose `catch (_) {}` used to hide real errors: the user taps, nothing
/// happens, and no one knows why. The error is shown in a [SnackBar] prefixed
/// with [errorPrefix]; nothing is rethrown, so callers can stay `void`.
///
/// ```dart
/// onPressed: () => runGuarded(
///   context,
///   () => service.openDefaultAssistantSettings(),
///   errorPrefix: 'Ouverture des réglages impossible',
/// );
/// ```
Future<void> runGuarded(
  BuildContext context,
  Future<void> Function() action, {
  String? errorPrefix,
}) async {
  try {
    await action();
  } catch (error) {
    if (!context.mounted) return;
    final prefix = (errorPrefix == null || errorPrefix.trim().isEmpty)
        ? ''
        : '${errorPrefix.trim()} : ';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('$prefix$error'),
        backgroundColor: Theme.of(context).colorScheme.errorContainer,
      ),
    );
  }
}
