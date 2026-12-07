import 'package:material_ui/material_ui.dart';
import 'package:noklyr/ui/core/l10n/locale_controller.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';

/// Onboarding guidé du premier lancement : 3 pages, retour/suivant/terminer.
///
/// La persistance du marqueur est déléguée à l'appelant
/// (`OnboardingService`), pour que la vue reste testable sans filesystem.
class OnboardingView extends StatefulWidget {
  const OnboardingView({super.key, required this.onFinish, this.onSkip});

  /// Appelé sur « Terminer » (et sur « Passer » s'il est fourni).
  final Future<void> Function() onFinish;

  /// Appelé sur « Passer » ; par défaut, termine aussi l'onboarding.
  final Future<void> Function()? onSkip;

  @override
  State<OnboardingView> createState() => _OnboardingViewState();
}

class OnboardingPage {
  const OnboardingPage({
    required this.icon,
    required this.title,
    required this.lead,
    required this.bullets,
  });

  final IconData icon;
  final String title;
  final String lead;
  final List<String> bullets;
}

List<OnboardingPage> _localizedPages(BuildContext context) {
  final l10n = context.l10n;
  return [
    OnboardingPage(
      icon: Icons.radar_outlined,
      title: l10n.onboardingStep1Title,
      lead: l10n.onboardingStep1Body,
      bullets: [
        context.tr(
          'Un coffre chiffré pour les clés et les conversations',
          'Encrypted vault for keys and conversations',
        ),
        context.tr(
          'Un workspace VFS pour les fichiers de travail',
          'A VFS workspace for your files and projects',
        ),
        context.tr(
          'Un agent qui agit sur SSH, S3 et tes outils locaux',
          'An agent acting over SSH, S3, and your local tools',
        ),
      ],
    ),
    OnboardingPage(
      icon: Icons.smart_toy_outlined,
      title: l10n.onboardingStep2Title,
      lead: l10n.onboardingStep2Body,
      bullets: [
        context.tr(
          'Réglages › Assistants : créer ou modifier un assistant',
          'Settings › Assistants: create or edit an assistant',
        ),
        context.tr(
          'Réglages › Serveurs MCP & OAuth : brancher des outils distants',
          'Settings › MCP & OAuth Servers: connect remote tools',
        ),
        context.tr(
          'L’onglet Agent reste l’accueil : dicte, partage ou écris',
          'The Agent tab stays your home: dictate, share, or write',
        ),
      ],
    ),
    OnboardingPage(
      icon: Icons.workspaces_outline,
      title: l10n.onboardingStep3Title,
      lead: l10n.onboardingStep3Body,
      bullets: [
        context.tr(
          'Workspace › Fichiers : parcourir et prévisualiser le VFS',
          'Workspace › Files: browse and preview the VFS',
        ),
        context.tr(
          'Workspace › SOUL : identité globale et par projet',
          'Workspace › SOUL: global and project-level identity',
        ),
        context.tr(
          'Infra : terminal SSH, stockage S3, projets du compagnon',
          'Infra: SSH terminal, S3 storage, companion PCs',
        ),
      ],
    ),
  ];
}

class _OnboardingViewState extends State<OnboardingView> {
  final PageController _controller = PageController();
  int _index = 0;
  bool _busy = false;
  static const int _pageCount = 3;

  bool get _isLast => _index == _pageCount - 1;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _complete() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.onFinish();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _skip() async {
    if (_busy) return;
    final skip = widget.onSkip;
    if (skip == null) {
      await _complete();
      return;
    }
    setState(() => _busy = true);
    try {
      await skip();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _next() {
    if (_isLast) {
      _complete();
      return;
    }
    _controller.nextPage(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOut,
    );
  }

  void _back() {
    if (_index == 0) return;
    _controller.previousPage(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOut,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final pages = _localizedPages(context);
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Align(
              alignment: Alignment.centerRight,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
                child: TextButton(
                  onPressed: _busy ? null : _skip,
                  child: Text(l10n.actionSkip),
                ),
              ),
            ),
            Expanded(
              child: PageView.builder(
                controller: _controller,
                itemCount: pages.length,
                onPageChanged: (index) => setState(() => _index = index),
                itemBuilder: (context, index) => _OnboardingPageView(
                  page: pages[index],
                  step: index + 1,
                  total: pages.length,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 0; i < pages.length; i++)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: Container(
                        width: i == _index ? 18 : 6,
                        height: 6,
                        decoration: BoxDecoration(
                          color: i == _index ? cs.primary : cs.outline,
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Row(
                children: [
                  if (_index > 0)
                    OutlinedButton(
                      onPressed: _busy ? null : _back,
                      child: Text(l10n.actionBack),
                    )
                  else
                    const SizedBox.shrink(),
                  const Spacer(),
                  FilledButton(
                    onPressed: _busy ? null : _next,
                    child: Text(_isLast ? l10n.actionFinish : l10n.actionNext),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OnboardingPageView extends StatelessWidget {
  const _OnboardingPageView({
    required this.page,
    required this.step,
    required this.total,
  });

  final OnboardingPage page;
  final int step;
  final int total;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;
    final sem = NoklyrTheme.semantic(context);

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.onboardingStep(step, total),
            style: NoklyrTheme.monoStyle(context, fontSize: 11).copyWith(
              color: cs.onSurfaceVariant,
              letterSpacing: 0.6,
            ),
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: sem.accentMuted,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(page.icon, size: 26, color: sem.accent),
          ),
          const SizedBox(height: 18),
          Text(
            page.title,
            style: Theme.of(
              context,
            ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 12),
          Text(
            page.lead,
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: 20),
          for (final bullet in page.bullets)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 5),
                    child: Icon(Icons.circle, size: 6, color: sem.accent),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      bullet,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
