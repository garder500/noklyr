import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/ui/core/l10n/locale_controller.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/core/widgets/noklyr_primitives.dart';

/// Lifecycle of the single assistant turn shown by the assist overlay.
enum AssistantPhase { idle, listening, thinking, answered, noAssistant, error }

/// Compact monochrome pill describing what the assistant surface is doing.
class AssistantStatusBadge extends StatelessWidget {
  const AssistantStatusBadge({super.key, required this.phase});

  final AssistantPhase phase;

  @override
  Widget build(BuildContext context) {
    final (String label, NoklyrTone tone) = switch (phase) {
      AssistantPhase.idle => (context.tr('Prêt', 'Ready'), NoklyrTone.neutral),
      AssistantPhase.listening => (
        context.tr('Écoute', 'Listening'),
        NoklyrTone.accent,
      ),
      AssistantPhase.thinking => (
        context.tr('Réflexion', 'Thinking'),
        NoklyrTone.info,
      ),
      AssistantPhase.answered => (
        context.tr('Réponse', 'Answered'),
        NoklyrTone.success,
      ),
      AssistantPhase.noAssistant => (
        context.tr('Non configuré', 'Not configured'),
        NoklyrTone.warning,
      ),
      AssistantPhase.error => (context.tr('Erreur', 'Error'), NoklyrTone.danger),
    };
    return NoklyrStatusPill(
      label: label,
      tone: tone,
      showDot: phase == AssistantPhase.listening,
    );
  }
}

/// Large round microphone control; pulses while the recognizer listens.
class AssistantMicButton extends StatefulWidget {
  const AssistantMicButton({
    super.key,
    required this.onPressed,
    this.pulsing = false,
    this.diameter = 92,
  });

  final VoidCallback onPressed;
  final bool pulsing;
  final double diameter;

  @override
  State<AssistantMicButton> createState() => _AssistantMicButtonState();
}

class _AssistantMicButtonState extends State<AssistantMicButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );

  @override
  void initState() {
    super.initState();
    if (widget.pulsing) _pulse.repeat(reverse: true);
  }

  @override
  void didUpdateWidget(covariant AssistantMicButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.pulsing == oldWidget.pulsing) return;
    if (widget.pulsing) {
      _pulse.repeat(reverse: true);
    } else {
      _pulse
        ..stop()
        ..value = 0;
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final size = widget.diameter;
    return Semantics(
      button: true,
      label: widget.pulsing
          ? context.tr('Écoute en cours', 'Listening')
          : context.tr('Parler à l’assistant', 'Speak to assistant'),
      child: AnimatedBuilder(
        animation: _pulse,
        builder: (context, child) {
          final t = widget.pulsing ? _pulse.value : 0.0;
          return SizedBox(
            width: size * 1.4,
            height: size * 1.4,
            child: Stack(
              alignment: Alignment.center,
              children: [
                if (widget.pulsing)
                  Container(
                    width: size * (1.08 + 0.3 * t),
                    height: size * (1.08 + 0.3 * t),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: cs.onSurface.withValues(alpha: 0.35 * (1 - t)),
                        width: 1.4,
                      ),
                    ),
                  ),
                child!,
              ],
            ),
          );
        },
        child: Material(
          color: cs.surfaceContainerHighest,
          shape: CircleBorder(
            side: BorderSide(
              color: widget.pulsing ? cs.onSurface : cs.outline,
              width: widget.pulsing ? 1.6 : 1,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: widget.onPressed,
            child: SizedBox(
              width: size,
              height: size,
              child: Icon(
                widget.pulsing ? Icons.mic : Icons.mic_none,
                size: size * 0.4,
                color: cs.onSurface,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// User-facing localized message for a failed dictation attempt.
String assistantVoiceErrorMessage(Object error, {BuildContext? context}) {
  final en = context?.isEnglish ?? false;
  if (error is MissingPluginException) {
    return en
        ? 'Microphone unavailable on this device.'
        : 'Le micro est indisponible sur cet appareil.';
  }
  if (error is UnsupportedError) {
    return en
        ? 'Voice dictation is only available on Android.'
        : 'La dictée vocale n’est disponible que sur Android.';
  }
  return en ? 'Dictation unavailable: $error' : 'Dictée indisponible : $error';
}

/// Muted mono line echoing what the recognizer heard.
class AssistantHeardLine extends StatelessWidget {
  const AssistantHeardLine({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        '« $text »',
        maxLines: 3,
        overflow: TextOverflow.ellipsis,
        style: NoklyrTheme.monoStyle(
          context,
          fontSize: 11.5,
        ).copyWith(color: cs.onSurfaceVariant),
      ),
    );
  }
}
