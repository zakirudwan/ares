import 'dart:async';

import 'package:flutter/material.dart';

import '../../nextgen/ui/session_dock.dart' show ngAboveComposerMaxHeight;
import '../l10n/l10n.dart';
import '../services/voice_live_engine.dart';
import '../services/voice_live_mode.dart';

import '../../src/rust/api/voice_live_controls.dart' as rust_vlc;

final class _VlcPlanError extends StateError {
  _VlcPlanError(super.message);
}

int _vlcRaw(Object Function() call) {
  try {
    final v = call();
    return v is int ? v : (v as dynamic).toInt() as int;
  } catch (e) {
    throw _VlcPlanError('voice_live_controls.dart plan failed: $e');
  }
}

int _vlcCode(Object Function() call, int max) {
  final code = _vlcRaw(call);
  if (code < 0 || code > max) {
    throw _VlcPlanError(
      'voice_live_controls.dart plan decline/out-of-range: $code (max $max)',
    );
  }
  return code;
}

/// Menu value for the narrow-pane (`< 480 px`) "More chat tools" voice-engine row.
const String voiceEngineToolValue = 'voice-live-engine';

///Localized state label for [VoiceLiveEngine].
String voiceLiveStateLabel(BuildContext context, VoiceLiveEngine engine) {
  final l10n = context.sharedL10n;
  final code = _vlcCode(
    () => rust_vlc.vlcStateLabelCode(
      muted: engine.muted,
      isListening: engine.state == VoiceLiveState.listening,
      isSpeaking: engine.state == VoiceLiveState.speaking,
      isThinking: engine.state == VoiceLiveState.thinking,
    ),
    3,
  );
  return switch (code) {
    0 => l10n.voice_live_muted,
    1 => l10n.voice_live_speaking,
    2 => l10n.voice_live_thinking,
    _ => l10n.voice_live_listening,
  };
}

/// What to tell the person when a live session ends without them asking
/// (Desktop's `liveEndedMessage`). `connection_lost` and `closed` are our own
/// machine reasons and get copy; any other reason is server-sent and passes
/// through verbatim. Null when there is nothing to announce: a stop the app
/// made itself, or a failed start (reported by its own error).
String? voiceLiveEndedNotice(BuildContext context, String reason) {
  final l10n = context.sharedL10n;
  final text = reason.trim();
  final silent =
      text == 'close_requested' ||
      text == 'start_failed' ||
      text == 'cancelled' ||
      text == 'disposed';
  final code = _vlcCode(
    () => rust_vlc.vlcEndedNoticeCode(
      silent: silent,
      connectionLost: text == 'connection_lost',
      closedOrEmpty: text == 'closed' || text == '',
    ),
    3,
  );
  return switch (code) {
    0 => null,
    1 => l10n.voice_live_ended_connection_lost,
    2 => l10n.voice_live_ended_closed,
    _ => text,
  };
}

/// Entry for a narrow pane's (`< 480 px`) "More chat tools" menu.
PopupMenuItem<String> voiceEngineToolItem(
  BuildContext context,
  VoiceLiveModeController controller,
) {
  final l10n = context.sharedL10n;
  final isLive =
      _vlcCode(
        () => rust_vlc.vlcLiveCode(
          isLive: controller.effectiveMode == 'gpt-live',
        ),
        1,
      ) ==
      1;
  final shortName = isLive
      ? l10n.voice_engine_live_short
      : l10n.voice_engine_chained_short;
  final reason = controller.unavailableReason;
  return PopupMenuItem<String>(
    key: const ValueKey('chat-tools-voice-engine'),
    value: voiceEngineToolValue,
    child: ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(
        isLive ? Icons.graphic_eq : Icons.record_voice_over_outlined,
        color: isLive ? Theme.of(context).colorScheme.primary : null,
      ),
      title: Text('${l10n.voice_engine_title} · $shortName'),
      subtitle:
          _vlcCode(
                () => rust_vlc.vlcOptionalTextCode(hasText: reason != null),
                1,
              ) ==
              1
          ? Text(reason!, maxLines: 2, overflow: TextOverflow.ellipsis)
          : null,
    ),
  );
}

/// Opens a compact bottom sheet with the voice-engine selector (mirrors
/// Hermes Desktop's `VoiceEngineRows`), constrained with
/// [ngAboveComposerMaxHeight] so an open keyboard never hides controls.
Future<void> showVoiceEngineSheet(
  BuildContext context, {
  required VoiceLiveModeController controller,
  bool disabled = false,
}) {
  unawaited(controller.refresh());
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (sheetContext) {
      final cap = ngAboveComposerMaxHeight(
        sheetContext,
        available: MediaQuery.sizeOf(sheetContext).height,
        fraction: 0.45,
        withKeyboard: 0.35,
      );
      return ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight:
              _vlcCode(
                    () => rust_vlc.vlcSheetHeightCode(capBelow200: cap < 200),
                    1,
                  ) ==
                  0
              ? 200
              : cap,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
          child: SingleChildScrollView(
            child: VoiceEngineSettingsPanel(
              controller: controller,
              disabled: disabled,
            ),
          ),
        ),
      );
    },
  );
}

/// Shared voice-engine selector (`chained` vs `gpt-live`) usable in Settings
/// and composer menus. Mirrors Desktop's `voice-engine-rows.tsx`:
/// - Hidden while the backend has not answered (`status == null`), so older
///   gateways never show a broken toggle.
/// - Shows the host's unavailability reason under GPT-Live and falls back to
///   Chained when `available` is false.
class VoiceEngineSettingsPanel extends StatelessWidget {
  const VoiceEngineSettingsPanel({
    super.key,
    required this.controller,
    this.disabled = false,
    this.titleOverride,
    this.subtitleOverride,
  });

  final VoiceLiveModeController controller;
  final bool disabled;
  final String? titleOverride;
  final String? subtitleOverride;

  @override
  Widget build(BuildContext context) {
    final l10n = context.sharedL10n;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final status = controller.status;
        if (_vlcCode(
              () => rust_vlc.vlcPanelVisibleCode(hasStatus: status != null),
              1,
            ) ==
            0) {
          return const SizedBox.shrink();
        }
        final scheme = Theme.of(context).colorScheme;
        final effective = controller.effectiveMode;
        final liveAvailable = controller.liveAvailable;
        final reason =
            _vlcCode(
                  () => rust_vlc.vlcOptionalTextCode(
                    hasText: controller.unavailableReason != null,
                  ),
                  1,
                ) ==
                1
            ? controller.unavailableReason!
            : l10n.voice_engine_live_needs_key;
        final busy =
            _vlcCode(
              () => rust_vlc.vlcBusyCode(
                disabled: disabled,
                saving: controller.saving,
              ),
              1,
            ) ==
            1;

        return Column(
          key: const ValueKey('voice-engine-panel'),
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _vlcCode(
                        () => rust_vlc.vlcOptionalTextCode(
                          hasText: titleOverride != null,
                        ),
                        1,
                      ) ==
                      1
                  ? titleOverride!
                  : l10n.voice_engine_title,
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 2),
            Text(
              _vlcCode(
                        () => rust_vlc.vlcOptionalTextCode(
                          hasText: subtitleOverride != null,
                        ),
                        1,
                      ) ==
                      1
                  ? subtitleOverride!
                  : l10n.voice_engine_subtitle,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            if (_vlcCode(
                  () => rust_vlc.vlcFallbackNoticeCode(
                    fellBack: controller.fellBackToChained,
                  ),
                  1,
                ) ==
                1) ...[
              const SizedBox(height: 6),
              Text(
                l10n.voice_engine_fallback_chained(reason),
                key: const ValueKey('voice-engine-fallback-notice'),
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ],
            const SizedBox(height: 6),
            _EngineRadioRow(
              rowKey: const ValueKey('voice-engine-chained'),
              label: l10n.voice_engine_chained,
              selected:
                  _vlcCode(
                    () => rust_vlc.vlcEngineSelectedCode(
                      rowIsLive: false,
                      isChained: effective == 'chained',
                      isLive: effective == 'gpt-live',
                    ),
                    1,
                  ) ==
                  1,
              enabled:
                  _vlcCode(
                    () => rust_vlc.vlcRowEnabledCode(
                      busy: busy,
                      rowIsLive: false,
                      liveAvailable: liveAvailable,
                    ),
                    1,
                  ) ==
                  1,
              onTap: () => unawaited(controller.setMode('chained')),
            ),
            _EngineRadioRow(
              rowKey: const ValueKey('voice-engine-gpt-live'),
              label: l10n.voice_engine_live,
              subtitle:
                  _vlcCode(
                        () => rust_vlc.vlcLiveSubtitleCode(
                          liveAvailable: liveAvailable,
                        ),
                        1,
                      ) ==
                      1
                  ? reason
                  : null,
              selected:
                  _vlcCode(
                    () => rust_vlc.vlcEngineSelectedCode(
                      rowIsLive: true,
                      isChained: effective == 'chained',
                      isLive: effective == 'gpt-live',
                    ),
                    1,
                  ) ==
                  1,
              enabled:
                  _vlcCode(
                    () => rust_vlc.vlcRowEnabledCode(
                      busy: busy,
                      rowIsLive: true,
                      liveAvailable: liveAvailable,
                    ),
                    1,
                  ) ==
                  1,
              onTap: () => unawaited(controller.setMode('gpt-live')),
            ),
          ],
        );
      },
    );
  }
}

class _EngineRadioRow extends StatelessWidget {
  const _EngineRadioRow({
    required this.rowKey,
    required this.label,
    this.subtitle,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  final Key rowKey;
  final String label;
  final String? subtitle;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final styleCode = _vlcCode(
      () => rust_vlc.vlcRadioStyleCode(selected: selected, enabled: enabled),
      3,
    );
    return Semantics(
      key: rowKey,
      inMutuallyExclusiveGroup: true,
      selected: selected,
      enabled: enabled,
      button: true,
      child: ListTile(
        dense: true,
        contentPadding: EdgeInsets.zero,
        enabled: enabled,
        leading: Icon(
          styleCode < 2
              ? Icons.radio_button_checked
              : Icons.radio_button_unchecked,
          color: switch (styleCode) {
            0 || 1 => scheme.primary,
            2 => scheme.onSurfaceVariant,
            _ => scheme.outline,
          },
        ),
        title: Text(label),
        subtitle:
            _vlcCode(
                  () => rust_vlc.vlcOptionalTextCode(hasText: subtitle != null),
                  1,
                ) ==
                1
            ? Text(subtitle!)
            : null,
        onTap: styleCode == 0 || styleCode == 2 ? onTap : null,
      ),
    );
  }
}

/// Inline controls rendered inside the composer bar while a GPT-Live session
/// is active (no extra above-composer stack). Surfaces `listening`, `thinking`,
/// and `speaking` states, plus Mute, Interrupt/Respond-now, and Stop.
class VoiceLiveInlineControls extends StatelessWidget {
  const VoiceLiveInlineControls({
    super.key,
    required this.engine,
    required this.onToggleMute,
    required this.onInterrupt,
    required this.onStop,
    this.compact = false,
  });

  final VoiceLiveEngine engine;
  final VoidCallback onToggleMute;
  final VoidCallback onInterrupt;
  final VoidCallback onStop;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: engine,
      builder: (context, _) {
        final l10n = context.sharedL10n;
        final scheme = Theme.of(context).colorScheme;
        final label = voiceLiveStateLabel(context, engine);
        final muted = engine.muted;
        final muteCode = _vlcCode(() => rust_vlc.vlcMuteCode(muted: muted), 1);
        return Row(
          key: const ValueKey('voice-live-inline-controls'),
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Semantics(
                container: true,
                liveRegion: true,
                label: label,
                child: ExcludeSemantics(
                  child: Container(
                    key: const ValueKey('voice-live-state'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: scheme.secondaryContainer,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          switch (_vlcCode(
                            () => rust_vlc.vlcStateIconCode(
                              muted: muted,
                              isListening:
                                  engine.state == VoiceLiveState.listening,
                              isThinking:
                                  engine.state == VoiceLiveState.thinking,
                              isSpeaking:
                                  engine.state == VoiceLiveState.speaking,
                            ),
                            3,
                          )) {
                            0 => Icons.volume_up,
                            1 => Icons.hourglass_top,
                            2 => Icons.mic_off,
                            _ => Icons.graphic_eq,
                          },
                          size: 15,
                          color: scheme.onSecondaryContainer,
                        ),
                        if (_vlcCode(
                              () => rust_vlc.vlcCompactLabelCode(
                                compact: compact,
                              ),
                              1,
                            ) ==
                            1) ...[
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.labelSmall
                                  ?.copyWith(
                                    color: scheme.onSecondaryContainer,
                                  ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Semantics(
              container: true,
              button: true,
              toggled: muteCode == 1,
              enabled: true,
              label: muteCode == 1
                  ? l10n.voice_live_unmute
                  : l10n.voice_live_mute,
              onTap: onToggleMute,
              child: ExcludeSemantics(
                child: IconButton(
                  key: const ValueKey('voice-live-mute'),
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 48,
                  ),
                  tooltip: muteCode == 1
                      ? l10n.voice_live_unmute
                      : l10n.voice_live_mute,
                  icon: Icon(
                    muteCode == 1 ? Icons.mic_off : Icons.mic,
                    color: muteCode == 1 ? scheme.error : scheme.primary,
                  ),
                  onPressed: onToggleMute,
                ),
              ),
            ),
            Semantics(
              container: true,
              button: true,
              enabled: true,
              label: l10n.voice_live_interrupt,
              onTap: onInterrupt,
              child: ExcludeSemantics(
                child: IconButton(
                  key: const ValueKey('voice-live-interrupt'),
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 48,
                  ),
                  tooltip: l10n.voice_live_interrupt,
                  icon: const Icon(Icons.stop_circle_outlined),
                  onPressed: onInterrupt,
                ),
              ),
            ),
            Semantics(
              container: true,
              button: true,
              enabled: true,
              label: l10n.voice_live_stop,
              onTap: onStop,
              child: ExcludeSemantics(
                child: IconButton.filled(
                  key: const ValueKey('voice-live-stop'),
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 48,
                  ),
                  tooltip: l10n.voice_live_stop,
                  style: IconButton.styleFrom(
                    backgroundColor: scheme.primary,
                    foregroundColor: scheme.onPrimary,
                  ),
                  icon: const Icon(Icons.call_end, size: 18),
                  onPressed: onStop,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
