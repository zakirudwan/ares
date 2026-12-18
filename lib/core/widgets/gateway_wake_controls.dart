import 'dart:async';

import 'package:flutter/material.dart';

import '../../nextgen/ui/session_dock.dart' show ngAboveComposerMaxHeight;
import '../l10n/l10n.dart';
import '../services/gateway_wake_word.dart';
import 'keyboard_room.dart';
import '../../src/rust/api/gateway_wake_controls.dart' as rust_gwc;

final class _GwcPlanError extends StateError {
  _GwcPlanError(super.message);
}

/// Rust-only decision; native failure is fail-loud, never a Dart fallback.
bool _gwcBool(bool Function() call) {
  try {
    return call();
  } catch (e) {
    throw _GwcPlanError('gateway_wake_controls plan failed: $e');
  }
}

/// Rust plan code validated to 0..max; decline/out-of-range throws.
int _gwcInt(Object Function() call, int max) {
  final Object v;
  try {
    v = call();
  } catch (e) {
    throw _GwcPlanError('gateway_wake_controls plan failed: $e');
  }
  final code = v is int ? v : (v as dynamic).toInt() as int;
  if (code < 0 || code > max) {
    throw _GwcPlanError(
      'gateway_wake_controls plan decline/out-of-range: $code (max $max)',
    );
  }
  return code;
}

/// Rust signed code validated to min..max (sentinel values are valid).
int _gwcSigned(Object Function() call, int min, int max) {
  final Object v;
  try {
    v = call();
  } catch (e) {
    throw _GwcPlanError('gateway_wake_controls plan failed: $e');
  }
  final code = v is int ? v : (v as dynamic).toInt() as int;
  if (code < min || code > max) {
    throw _GwcPlanError(
      'gateway_wake_controls plan decline/out-of-range: $code ($min..$max)',
    );
  }
  return code;
}

/// Menu value for the narrow-pane (`< 480 px`) "More chat tools" wake-word row.
const String wakeWordToolValue = 'gateway-wake-word';

String _wakeLabel(BuildContext context, GatewayWakeState state) {
  final l10n = context.sharedL10n;
  final phrase =
      _gwcBool(
        () => rust_gwc.gwcPhraseDefault(
          phraseTrimEmpty: state.phrase.trim().isEmpty,
        ),
      )
      ? 'hey hermes'
      : state.phrase.trim();
  final code = _gwcInt(
    () => rust_gwc.gwcLabelCode(
      pending: state.pending,
      paused: state.paused,
      listening: state.listening,
    ),
    3,
  );
  if (code == 0) return l10n.wake_word_arming;
  if (code == 1) return l10n.wake_word_paused(phrase);
  if (code == 2) return l10n.wake_word_listening(phrase);
  return l10n.wake_word_off(phrase);
}

String _wakeTooltip(BuildContext context, GatewayWakeState state) {
  final base = _wakeLabel(context, state);
  final notice = state.notice.trim();
  if (_gwcBool(
    () => rust_gwc.gwcTooltipNoticeVisible(
      paused: state.paused,
      noticeTrimEmpty: notice.isEmpty,
    ),
  )) {
    return '$base — $notice';
  }
  return base;
}

/// Entry for a narrow pane's (`< 480 px`) "More chat tools" menu.
PopupMenuItem<String> wakeWordToolItem(
  BuildContext context,
  GatewayWakeState state,
) {
  final active = _gwcBool(
    () => rust_gwc.gwcActive(listening: state.listening, paused: state.paused),
  );
  return PopupMenuItem<String>(
    key: const ValueKey('chat-tools-wake-word'),
    value: wakeWordToolValue,
    child: ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(
        active ? Icons.hearing : Icons.hearing_disabled_outlined,
        color: active ? Theme.of(context).colorScheme.primary : null,
      ),
      title: Text(_wakeLabel(context, state)),
      subtitle:
          !_gwcBool(
            () => rust_gwc.gwcNoticeSubtitleVisible(
              noticeTrimEmpty: state.notice.trim().isEmpty,
            ),
          )
          ? null
          : Text(
              state.notice.trim(),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
    ),
  );
}

/// Wide-pane (`>= 480 px`) toolbar wake-word toggle button.
class GatewayWakeToolbarButton extends StatelessWidget {
  const GatewayWakeToolbarButton({
    super.key,
    required this.controller,
    this.sessionId,
    this.onNotice,
  });

  final GatewayWakeWordController controller;
  final String? sessionId;
  final ValueChanged<String>? onNotice;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final state = controller.state;
        // As Desktop: hidden until the gateway says the wake word can run
        // here; a 0.23+ authority gateway (wake.* answers -32601) never does.
        if (!_gwcBool(
          () => rust_gwc.gwcOfferedVisible(offered: state.offered),
        )) {
          return const SizedBox.shrink();
        }
        final active = _gwcBool(
          () => rust_gwc.gwcActive(
            listening: state.listening,
            paused: state.paused,
          ),
        );
        final scheme = Theme.of(context).colorScheme;
        return GestureDetector(
          onLongPress: () => unawaited(
            showGatewayWakeSheet(
              context,
              controller: controller,
              sessionId: sessionId,
            ),
          ),
          child: Semantics(
            label: _wakeLabel(context, state),
            toggled: active,
            button: true,
            excludeSemantics: true,
            onLongPress: () => unawaited(
              showGatewayWakeSheet(
                context,
                controller: controller,
                sessionId: sessionId,
              ),
            ),
            child: IconButton(
              key: const ValueKey('gateway-wake-toggle'),
              tooltip: _wakeTooltip(context, state),
              icon:
                  _gwcInt(
                        () => rust_gwc.gwcToolbarIconCode(
                          pending: state.pending,
                          active: active,
                        ),
                        2,
                      ) ==
                      0
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Icon(
                      active ? Icons.hearing : Icons.hearing_disabled_outlined,
                      color: active ? scheme.primary : null,
                    ),
              onPressed:
                  !_gwcBool(
                    () => rust_gwc.gwcToggleEnabled(
                      pending: state.pending,
                      paused: state.paused,
                    ),
                  )
                  ? null
                  : () async {
                      final wasListening = _gwcBool(
                        () => rust_gwc.gwcSwitchValue(
                          listening: state.listening,
                          enabled: state.enabled,
                          paused: state.paused,
                        ),
                      );
                      final ok = await controller.toggle(sessionId: sessionId);
                      // Plain fence: toggle already happened; a plan
                      // failure must not swallow the notice or surface as
                      // an unhandled async error.
                      final notice = controller.state.notice.trim();
                      if (!ok && !wasListening && notice.isNotEmpty) {
                        onNotice?.call(notice);
                      }
                    },
            ),
          ),
        );
      },
    );
  }
}

/// Visible indicator shown above the composer whenever wake-word detection is
/// listening, arming, or paused for active voice/lifecycle.
///
/// Constrained with [ngAboveComposerMaxHeight] so an open soft keyboard never
/// pushes the composer off screen. While the keyboard is up it folds to a
/// one-line chip (label and Stop); on a pane too narrow for a worded Stop at
/// the current text size, Stop is an icon and the labels ellipsize. Stop
/// stays in reach either way.
class GatewayWakeListeningBanner extends StatelessWidget {
  const GatewayWakeListeningBanner({
    super.key,
    required this.controller,
    this.available = double.infinity,
    this.sessionId,
  });

  final GatewayWakeWordController controller;
  final double available;
  final String? sessionId;

  /// The narrowest the labels may get beside a worded Stop before Stop
  /// becomes an icon.
  static const _minLabelWidth = 112.0;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final state = controller.state;
        if (!_gwcBool(
          () => rust_gwc.gwcBannerVisible(
            listening: state.listening,
            paused: state.paused,
            pending: state.pending,
          ),
        )) {
          return const SizedBox.shrink();
        }
        final cap = ngAboveComposerMaxHeight(
          context,
          available: available,
          fraction: 0.22,
          withKeyboard: 0.16,
        );
        final keyboardUp = keyboardHeightOf(context) > 0;
        return ConstrainedBox(
          constraints: BoxConstraints(maxHeight: cap),
          child: SingleChildScrollView(
            child:
                _gwcInt(
                      () =>
                          rust_gwc.gwcBannerLayoutCode(keyboardUp: keyboardUp),
                      1,
                    ) ==
                    1
                ? _chip(context, state)
                : _banner(context, state),
          ),
        );
      },
    );
  }

  Widget _icon(BuildContext context, GatewayWakeState state, double size) {
    final scheme = Theme.of(context).colorScheme;
    final iconCode = _gwcInt(
      () => rust_gwc.gwcBannerIconCode(
        pending: state.pending,
        paused: state.paused,
      ),
      2,
    );
    if (iconCode == 0) {
      return SizedBox.square(
        dimension: size - 2,
        child: const CircularProgressIndicator(strokeWidth: 2),
      );
    }
    return Icon(
      iconCode == 1 ? Icons.pause_circle_outline : Icons.hearing,
      size: size,
      color: state.listening ? scheme.primary : scheme.onSecondaryContainer,
    );
  }

  BoxDecoration _decoration(BuildContext context, GatewayWakeState state) {
    final scheme = Theme.of(context).colorScheme;
    return BoxDecoration(
      color:
          _gwcInt(
                () => rust_gwc.gwcDecorationColorCode(
                  audioSilent: state.audioSilent,
                ),
                1,
              ) ==
              1
          ? scheme.errorContainer.withValues(alpha: 0.7)
          : scheme.secondaryContainer.withValues(alpha: 0.65),
      borderRadius: BorderRadius.circular(14),
      border: Border.all(
        color:
            _gwcInt(
                  () => rust_gwc.gwcDecorationBorderCode(
                    listening: state.listening,
                  ),
                  1,
                ) ==
                1
            ? scheme.primary.withValues(alpha: 0.45)
            : scheme.outlineVariant,
      ),
    );
  }

  void _stop() => unawaited(controller.stopExplicit());

  /// The keyboard is up: one line, the label ellipsized, Stop as an icon.
  Widget _chip(BuildContext context, GatewayWakeState state) {
    final l10n = context.sharedL10n;
    return Semantics(
      liveRegion: true,
      child: Container(
        key: const ValueKey('gateway-wake-chip'),
        width: double.infinity,
        margin: const EdgeInsets.fromLTRB(12, 2, 12, 2),
        padding: const EdgeInsets.only(left: 10),
        decoration: _decoration(context, state),
        child: Row(
          children: [
            _icon(context, state, 16),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                _wakeLabel(context, state),
                key: const ValueKey('gateway-wake-banner-label'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelMedium,
              ),
            ),
            if (_gwcInt(
                  () => rust_gwc.gwcChipStopCode(pending: state.pending),
                  1,
                ) ==
                0)
              const SizedBox(height: 40)
            else
              IconButton(
                key: const ValueKey('gateway-wake-stop'),
                visualDensity: VisualDensity.compact,
                tooltip: l10n.wake_word_stop,
                icon: const Icon(Icons.stop_circle_outlined, size: 20),
                onPressed: _stop,
              ),
          ],
        ),
      ),
    );
  }

  Widget _banner(BuildContext context, GatewayWakeState state) {
    final l10n = context.sharedL10n;
    final theme = Theme.of(context);
    final captureLabel =
        _gwcInt(
              () => rust_gwc.gwcCaptureLabelCode(
                usesClientMic: state.usesClientMic,
              ),
              1,
            ) ==
            1
        ? l10n.wake_word_capture_client
        : l10n.wake_word_capture_local;
    Widget labels({required int detailLines}) => Semantics(
      liveRegion: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _wakeLabel(context, state),
            key: const ValueKey('gateway-wake-banner-label'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelMedium,
          ),
          if (_gwcInt(
                () => rust_gwc.gwcDetailCode(
                  listening: state.listening,
                  audioSilent: state.audioSilent,
                  noticeEmptyRaw: state.notice.isEmpty,
                ),
                2,
              ) !=
              0)
            Text(
              _gwcInt(
                        () => rust_gwc.gwcDetailCode(
                          listening: state.listening,
                          audioSilent: state.audioSilent,
                          noticeEmptyRaw: state.notice.isEmpty,
                        ),
                        2,
                      ) ==
                      1
                  ? state.notice
                  : captureLabel,
              maxLines: detailLines,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall,
            ),
        ],
      ),
    );
    final settings = IconButton(
      key: const ValueKey('gateway-wake-settings'),
      visualDensity: VisualDensity.compact,
      tooltip: l10n.wake_word_title,
      icon: const Icon(Icons.tune, size: 18),
      onPressed: () => unawaited(
        showGatewayWakeSheet(
          context,
          controller: controller,
          sessionId: sessionId,
        ),
      ),
    );
    return Container(
      key: const ValueKey('gateway-wake-banner'),
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 4),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: _decoration(context, state),
      child: LayoutBuilder(
        builder: (context, box) {
          // The worded Stop only when the labels keep a useful width beside
          // it at this text size; otherwise Stop is an icon (with the same
          // tooltip) and the labels ellipsize, so the row never overflows.
          final stopWidth =
              _textWidth(
                context,
                l10n.wake_word_stop,
                theme.textTheme.labelLarge,
              ) +
              32;
          final worded =
              18 + 8 + _minLabelWidth + 40 + stopWidth <= box.maxWidth;
          return Row(
            children: [
              _icon(context, state, 18),
              const SizedBox(width: 8),
              Expanded(
                child: labels(
                  detailLines: _gwcSigned(
                    () => rust_gwc.gwcDetailLines(worded: worded),
                    1,
                    2,
                  ),
                ),
              ),
              settings,
              if (_gwcInt(
                    () => rust_gwc.gwcStopCode(
                      pending: state.pending,
                      worded: worded,
                    ),
                    2,
                  ) !=
                  0)
                _gwcInt(
                          () => rust_gwc.gwcStopCode(
                            pending: state.pending,
                            worded: worded,
                          ),
                          2,
                        ) ==
                        1
                    ? TextButton(
                        key: const ValueKey('gateway-wake-stop'),
                        onPressed: _stop,
                        child: Text(
                          l10n.wake_word_stop,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      )
                    : IconButton(
                        key: const ValueKey('gateway-wake-stop'),
                        visualDensity: VisualDensity.compact,
                        tooltip: l10n.wake_word_stop,
                        icon: const Icon(Icons.stop_circle_outlined, size: 20),
                        onPressed: _stop,
                      ),
            ],
          );
        },
      ),
    );
  }
}

double _textWidth(BuildContext context, String text, TextStyle? style) {
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
    maxLines: 1,
  )..layout();
  final width = painter.width;
  painter.dispose();
  return width;
}

/// Opens a sheet with full wake-word controls (opt-in toggle, status/refusal,
/// capture mode, input microphone, and re-arm).
Future<void> showGatewayWakeSheet(
  BuildContext context, {
  required GatewayWakeWordController controller,
  String? sessionId,
}) {
  unawaited(controller.refreshStatus());
  unawaited(controller.refreshClientInputDevices());
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (sheetContext) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      child: SingleChildScrollView(
        child: GatewayWakeSettingsPanel(
          controller: controller,
          sessionId: sessionId,
        ),
      ),
    ),
  );
}

/// Shared wake-word control panel usable in sheets and Settings screens.
class GatewayWakeSettingsPanel extends StatelessWidget {
  const GatewayWakeSettingsPanel({
    super.key,
    required this.controller,
    this.sessionId,
  });

  final GatewayWakeWordController controller;
  final String? sessionId;

  @override
  Widget build(BuildContext context) {
    final l10n = context.sharedL10n;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final state = controller.state;
        // Nothing to switch on where the gateway does not offer it.
        if (!_gwcBool(
          () => rust_gwc.gwcOfferedVisible(offered: state.offered),
        )) {
          return const SizedBox.shrink();
        }
        final captureRaw = state.capture.trim().toLowerCase();
        final captureChoiceCode = _gwcInt(
          () => rust_gwc.gwcCaptureChoiceCode(
            isClientAlias:
                captureRaw == 'client' ||
                captureRaw == 'remote' ||
                captureRaw == 'external',
            isLocal: captureRaw == 'local',
          ),
          2,
        );
        // A session authority does not take `wake_word.capture`: the chips
        // show the host's mode but cannot change it.
        final captureConfigurable = controller.captureConfigurable;
        final captureLocked = _gwcBool(
          () => rust_gwc.gwcCaptureLocked(
            pending: state.pending,
            configurable: captureConfigurable,
          ),
        );
        final devices = controller.clientDevices;
        final selected = controller.selectedClientDevice;
        final serverDevice = state.serverInputDevice;

        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SwitchListTile(
              key: const ValueKey('gateway-wake-switch'),
              contentPadding: EdgeInsets.zero,
              secondary: Icon(
                _gwcInt(
                          () => rust_gwc.gwcSwitchIconCode(
                            listening: state.listening,
                          ),
                          1,
                        ) ==
                        1
                    ? Icons.hearing
                    : Icons.hearing_disabled_outlined,
              ),
              title: Text(l10n.wake_word_title),
              subtitle: Text(
                _gwcInt(
                          () => rust_gwc.gwcSubtitleCode(
                            noticeTrimEmpty: state.notice.trim().isEmpty,
                          ),
                          1,
                        ) ==
                        1
                    ? '${_wakeLabel(context, state)} — ${state.notice.trim()}'
                    : l10n.wake_word_subtitle,
              ),
              value: _gwcBool(
                () => rust_gwc.gwcSwitchValue(
                  listening: state.listening,
                  enabled: state.enabled,
                  paused: state.paused,
                ),
              ),
              onChanged:
                  !_gwcBool(
                    () => rust_gwc.gwcPendingEnabled(pending: state.pending),
                  )
                  ? null
                  : (_) => unawaited(controller.toggle(sessionId: sessionId)),
            ),
            const SizedBox(height: 8),
            Text(
              l10n.wake_word_capture_mode,
              style: Theme.of(context).textTheme.labelLarge,
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ChoiceChip(
                  key: const ValueKey('gateway-wake-capture-auto'),
                  label: Text(l10n.wake_word_capture_auto),
                  selected: _gwcBool(
                    () => rust_gwc.gwcCaptureSelected(
                      choice: captureChoiceCode,
                      chip: 0,
                    ),
                  ),
                  onSelected: captureLocked
                      ? null
                      : (_) =>
                            unawaited(controller.setCapturePreference('auto')),
                ),
                ChoiceChip(
                  key: const ValueKey('gateway-wake-capture-client'),
                  label: Text(l10n.wake_word_capture_client),
                  selected: _gwcBool(
                    () => rust_gwc.gwcCaptureSelected(
                      choice: captureChoiceCode,
                      chip: 1,
                    ),
                  ),
                  onSelected: captureLocked
                      ? null
                      : (_) => unawaited(
                          controller.setCapturePreference('client'),
                        ),
                ),
                ChoiceChip(
                  key: const ValueKey('gateway-wake-capture-local'),
                  label: Text(l10n.wake_word_capture_local),
                  selected: _gwcBool(
                    () => rust_gwc.gwcCaptureSelected(
                      choice: captureChoiceCode,
                      chip: 2,
                    ),
                  ),
                  onSelected: captureLocked
                      ? null
                      : (_) =>
                            unawaited(controller.setCapturePreference('local')),
                ),
              ],
            ),
            if (_gwcBool(
              () => rust_gwc.gwcCaptureUnavailableVisible(
                configurable: captureConfigurable,
              ),
            )) ...[
              const SizedBox(height: 6),
              Text(
                l10n.wake_word_capture_unavailable,
                key: const ValueKey('gateway-wake-capture-unavailable'),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
            if (_gwcBool(
              () => rust_gwc.gwcDevicesVisible(count: devices.length),
            )) ...[
              const SizedBox(height: 12),
              DropdownButtonFormField<WakeClientInputDevice?>(
                key: ValueKey('gateway-wake-device-${selected?.id ?? "auto"}'),
                initialValue:
                    _gwcInt(
                          () => rust_gwc.gwcDeviceInitialCode(
                            hasSelected: selected != null,
                            selectedInDevices: devices.contains(selected),
                          ),
                          1,
                        ) ==
                        1
                    ? selected
                    : null,
                decoration: InputDecoration(
                  labelText: l10n.wake_word_input_device,
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
                items: [
                  DropdownMenuItem<WakeClientInputDevice?>(
                    value: null,
                    child: Text(l10n.wake_word_default_device),
                  ),
                  for (final d in devices)
                    DropdownMenuItem<WakeClientInputDevice?>(
                      value: d,
                      child: Text(d.label, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (d) =>
                    unawaited(controller.selectClientInputDevice(d)),
              ),
            ],
            if (_gwcBool(
              () => rust_gwc.gwcServerDeviceVisible(
                hasServer: serverDevice != null,
                nameNonempty: serverDevice?.name?.isNotEmpty ?? false,
                errorNonempty: serverDevice?.error?.isNotEmpty ?? false,
              ),
            )) ...[
              const SizedBox(height: 8),
              Text(
                _gwcInt(
                          () => rust_gwc.gwcServerDeviceCode(
                            errorNonempty:
                                serverDevice?.error?.isNotEmpty ?? false,
                          ),
                          1,
                        ) ==
                        1
                    ? '${l10n.wake_word_input_device}: ${serverDevice?.error}'
                    : '${l10n.wake_word_input_device}: ${serverDevice?.name}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
            if (_gwcBool(
              () => rust_gwc.gwcRearmVisible(
                enabled: state.enabled,
                listening: state.listening,
                noticeEmptyRaw: state.notice.isEmpty,
              ),
            )) ...[
              const SizedBox(height: 8),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: OutlinedButton.icon(
                  key: const ValueKey('gateway-wake-rearm'),
                  onPressed:
                      !_gwcBool(
                        () =>
                            rust_gwc.gwcPendingEnabled(pending: state.pending),
                      )
                      ? null
                      : () => unawaited(controller.rearm()),
                  icon: const Icon(Icons.refresh, size: 18),
                  label: Text(l10n.wake_word_rearm),
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}
