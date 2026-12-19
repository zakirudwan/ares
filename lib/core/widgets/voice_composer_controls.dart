import 'package:flutter/material.dart';

import '../controllers/voice_composer_controller.dart';

import 'package:hermes_android/core/l10n/l10n.dart';

import '../../src/rust/api/voice_composer_controls.dart' as rust_vcc;

final class VoiceComposerControlsPlanError extends StateError {
  VoiceComposerControlsPlanError(super.message);
}

int _vccInt(int Function() c, int min, int max) {
  final int v;
  try {
    v = c();
  } catch (e) {
    throw VoiceComposerControlsPlanError(
      'voice composer controls plan native failure: $e',
    );
  }
  if (v < min || v > max) {
    throw VoiceComposerControlsPlanError(
      'voice composer controls plan out of range: $v (min $min, max $max)',
    );
  }
  return v;
}

class VoiceComposerIndicator extends StatelessWidget {
  static const indicatorKey = Key('voice-listening-indicator');
  static const stopKey = Key('voice-stop');
  static const cancelKey = Key('voice-cancel');

  final VoiceComposerController controller;
  final VoidCallback onStop;
  final VoidCallback onCancel;

  const VoiceComposerIndicator({
    required this.controller,
    required this.onStop,
    required this.onCancel,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.sharedL10n;
    final elapsed = _formatElapsed(controller.elapsed);
    final scheme = Theme.of(context).colorScheme;
    // Not a liveRegion: the label carries elapsed seconds, so a live
    // region would re-announce every second and drown other status.
    return Semantics(
      container: true,
      label: l10n.listening_elapsed(elapsed),
      child: Container(
        key: indicatorKey,
        width: double.infinity,
        margin: const EdgeInsets.fromLTRB(4, 2, 4, 6),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: scheme.errorContainer,
          borderRadius: BorderRadius.circular(12),
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final compactCode = _vccInt(
              () => rust_vcc.vccCompactCode(
                widthBelow420: constraints.maxWidth < 420,
                scaleAbove14: MediaQuery.textScalerOf(context).scale(1) > 1.4,
              ),
              0,
              1,
            );
            final compact =
                _vccInt(
                  () => rust_vcc.vccLayoutCode(compact: compactCode == 1),
                  0,
                  1,
                ) ==
                1;
            // The live label already names this; the visual row
            // would duplicate it as loose nodes (4.1.3).
            final status = ExcludeSemantics(
              child: Row(
                mainAxisSize: compact ? MainAxisSize.max : MainAxisSize.min,
                children: [
                  Icon(Icons.mic, color: scheme.onErrorContainer),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      l10n.listening(elapsed),
                      style: TextStyle(color: scheme.onErrorContainer),
                    ),
                  ),
                ],
              ),
            );
            final actions = Wrap(
              alignment: WrapAlignment.end,
              spacing: 4,
              children: [
                Semantics(
                  label: l10n.stop_voice_input,
                  button: true,
                  excludeSemantics: true,
                  onTap: onStop,
                  child: TextButton.icon(
                    key: stopKey,
                    style: TextButton.styleFrom(
                      foregroundColor: scheme.onErrorContainer,
                      minimumSize: const Size(48, 48),
                    ),
                    onPressed: onStop,
                    icon: const Icon(Icons.stop_rounded),
                    label: Text(l10n.stop),
                  ),
                ),
                Semantics(
                  label: l10n.cancel_voice_input,
                  button: true,
                  excludeSemantics: true,
                  onTap: onCancel,
                  child: TextButton.icon(
                    key: cancelKey,
                    style: TextButton.styleFrom(
                      foregroundColor: scheme.onErrorContainer,
                      minimumSize: const Size(48, 48),
                    ),
                    onPressed: onCancel,
                    icon: const Icon(Icons.close),
                    label: Text(l10n.cancel),
                  ),
                ),
              ],
            );
            if (compact) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  status,
                  Align(alignment: Alignment.centerRight, child: actions),
                ],
              );
            }
            return Row(
              children: [
                Expanded(child: status),
                actions,
              ],
            );
          },
        ),
      ),
    );
  }

  static String _formatElapsed(Duration elapsed) {
    final minutes = _vccInt(
      () => rust_vcc.vccElapsedMinutesCount(totalSeconds: elapsed.inSeconds),
      elapsed.inMinutes,
      elapsed.inMinutes,
    ).toString().padLeft(2, '0');
    final seconds = _vccInt(
      () => rust_vcc.vccElapsedSecondsCount(totalSeconds: elapsed.inSeconds),
      elapsed.inSeconds % 60,
      elapsed.inSeconds % 60,
    ).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }
}

class VoiceComposerPausedIndicator extends StatelessWidget {
  static const indicatorKey = Key('voice-paused-indicator');
  static const continueKey = Key('voice-continue');
  static const dismissKey = Key('voice-paused-dismiss');

  final bool enabled;
  final VoidCallback onContinue;
  final VoidCallback onDismiss;

  const VoiceComposerPausedIndicator({
    this.enabled = true,
    required this.onContinue,
    required this.onDismiss,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.sharedL10n;
    final scheme = Theme.of(context).colorScheme;
    final continueCode = _vccInt(
      () => rust_vcc.vccPausedContinueCode(enabled: enabled),
      0,
      1,
    );
    return Semantics(
      container: true,
      liveRegion: true,
      child: Container(
        key: indicatorKey,
        width: double.infinity,
        margin: const EdgeInsets.fromLTRB(4, 2, 4, 6),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: scheme.secondaryContainer,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            Expanded(
              child: Semantics(
                label: l10n.dictation_paused_tap_to_continue,
                button: true,
                enabled: continueCode == 1,
                excludeSemantics: true,
                onTap: continueCode == 1 ? onContinue : null,
                child: Material(
                  type: MaterialType.transparency,
                  child: InkWell(
                    key: continueKey,
                    borderRadius: BorderRadius.circular(8),
                    onTap: continueCode == 1 ? onContinue : null,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 48),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 8,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.mic_none,
                              color: scheme.onSecondaryContainer,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                l10n.dictation_paused_tap_to_continue,
                                style: TextStyle(
                                  color: scheme.onSecondaryContainer,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Semantics(
              label: l10n.dismiss,
              button: true,
              excludeSemantics: true,
              onTap: onDismiss,
              child: IconButton(
                key: dismissKey,
                icon: Icon(Icons.close, color: scheme.onSecondaryContainer),
                tooltip: l10n.dismiss,
                onPressed: onDismiss,
                constraints: const BoxConstraints.tightFor(
                  width: 48,
                  height: 48,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class VoiceComposerStartButton extends StatelessWidget {
  final bool enabled;
  final VoidCallback onPressed;

  const VoiceComposerStartButton({
    required this.enabled,
    required this.onPressed,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final startCode = _vccInt(
      () => rust_vcc.vccStartCode(enabled: enabled),
      0,
      1,
    );
    return Semantics(
      label: context.l10n.start_voice_input,
      button: true,
      enabled: startCode == 1,
      excludeSemantics: true,
      onTap: startCode == 1 ? onPressed : null,
      child: IconButton.filledTonal(
        icon: const Icon(Icons.mic),
        onPressed: startCode == 1 ? onPressed : null,
        tooltip: context.l10n.speak_to_hermes,
        constraints: const BoxConstraints.tightFor(width: 48, height: 48),
      ),
    );
  }
}
