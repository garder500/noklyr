import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show GlobalMaterialLocalizations;
import 'package:noklyr/data/services/agent_preferences.dart';
import 'package:noklyr/l10n/app_localizations.dart';

/// Persisted UI locale controller (`null` = follow device/system locale, `'fr'`, or `'en'`).
class LocaleController extends ChangeNotifier {
  LocaleController({
    Locale? initialLocale,
    this._preferences,
  }) : _locale = _normalize(initialLocale);

  Locale? _locale;
  final AgentPreferences? _preferences;

  Locale? get locale => _locale;

  static const List<Locale> supportedLocales = <Locale>[
    Locale('fr'),
    Locale('en'),
  ];

  /// Combines generated [AppLocalizations.delegate] with `material_ui`'s
  /// [GlobalMaterialLocalizations.delegates] (Flutter 3.50 split material_ui).
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ];

  static Locale? _normalize(Locale? locale) {
    if (locale == null) return null;
    if (locale.languageCode == 'fr' || locale.languageCode == 'en') {
      return Locale(locale.languageCode);
    }
    return null;
  }

  /// Loads persisted locale code (`'fr'`, `'en'`, or `null` = system).
  static Future<LocaleController> load(AgentPreferences preferences) async {
    final code = await preferences.localeCode();
    return LocaleController(
      initialLocale: code == null ? null : Locale(code),
      preferences: preferences,
    );
  }

  Future<void> setLocale(Locale? next) async {
    final normalized = _normalize(next);
    if (_locale?.languageCode == normalized?.languageCode) return;
    _locale = normalized;
    notifyListeners();
    await _preferences?.setLocaleCode(normalized?.languageCode);
  }

  static Locale localeResolutionCallback(
    Locale? deviceLocale,
    Iterable<Locale> supported,
  ) {
    if (deviceLocale == null) return const Locale('fr');
    for (final s in supported) {
      if (s.languageCode == deviceLocale.languageCode) return s;
    }
    return const Locale('en');
  }
}

/// Safe `context.l10n` / `context.tr` helpers with French fallback when
/// widget tests mount isolated screens without localization delegates.
extension NoklyrL10nX on BuildContext {
  AppLocalizations get l10n =>
      AppLocalizations.of(this) ?? lookupAppLocalizations(const Locale('fr'));

  /// Effective language code (`'fr'` or `'en'`).
  /// Defaults to `'fr'` when [AppLocalizations] delegates are not mounted
  /// (for example in isolated widget tests wrapped in a bare `MaterialApp`),
  /// staying consistent with [l10n].
  String get langCode =>
      AppLocalizations.of(this)?.localeName.split('_').first ?? 'fr';

  bool get isEnglish => langCode == 'en';

  String get speechLocale => isEnglish ? 'en-US' : 'fr-FR';

  /// Inline localized helper for secondary / long-tail strings alongside ARB keys.
  String tr(String fr, String en) => isEnglish ? en : fr;
}
