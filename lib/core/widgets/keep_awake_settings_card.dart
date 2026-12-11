/// Shared "Keep computer awake" settings card for Classic and NextGen.
///
/// The card exists only where the runner actually keeps the device awake:
/// it asks `com.hermesagent.ares/power` `isSupported` on mount and renders
/// nothing (not even its section [header]) until the runner says yes. A
/// platform without a working mechanism therefore never offers a setting
/// that would do nothing.
library;

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../src/rust/api/keep_awake_settings_card.dart' as rust_kac;
import '../../src/rust/frb_generated.dart' show RustLib;
import '../l10n/l10n.dart';
import '../services/keep_awake.dart';

bool _rustKacInitStarted = false;

void _noteRustKacFailure() {
  if (!_rustKacInitStarted) {
    _rustKacInitStarted = true;
    RustLib.init().catchError((_) {});
  }
}

/// Rust decision code, or the identical Dart fallback when the native
/// library is unavailable or Rust declines with a negative code.
int _kacCode(int Function() call, int Function() fallback) {
  try {
    final code = call();
    return code < 0 ? fallback() : code;
  } catch (_) {
    _noteRustKacFailure();
    return fallback();
  }
}

int _kacModeCode(KeepAwakeMode mode) => switch (mode) {
  KeepAwakeMode.off => 0,
  KeepAwakeMode.whileWorking => 1,
  KeepAwakeMode.always => 2,
};

int _kacPlatformCode(TargetPlatform platform) => switch (platform) {
  TargetPlatform.android => 0,
  TargetPlatform.fuchsia => 1,
  TargetPlatform.iOS => 2,
  TargetPlatform.linux => 3,
  TargetPlatform.macOS => 4,
  TargetPlatform.windows => 5,
};

class KeepAwakeSettingsCard extends StatefulWidget {
  const KeepAwakeSettingsCard({
    required this.preferences,
    this.powerChannel = MethodChannelKeepAwakeAdapter.channel,
    this.header,
    super.key,
  });

  final SharedPreferences preferences;
  final MethodChannel powerChannel;

  /// Optional section header shown above the card, and hidden with it.
  final Widget? header;

  @override
  State<KeepAwakeSettingsCard> createState() => _KeepAwakeSettingsCardState();
}

class _KeepAwakeSettingsCardState extends State<KeepAwakeSettingsCard> {
  bool _runnerSupported = false;

  @override
  void initState() {
    super.initState();
    _probeRunner();
  }

  Future<void> _probeRunner() async {
    final supported = await isKeepAwakeChannelSupported(widget.powerChannel);
    if (_kacCode(
          () => rust_kac
              .kacProbeApplyCode(
                mounted: mounted,
                changed: supported != _runnerSupported,
              )
              .toInt(),
          () => mounted && supported != _runnerSupported ? 1 : 0,
        ) ==
        1) {
      setState(() => _runnerSupported = supported);
    }
  }

  /// Phones and tablets keep the screen on; desktops keep the system awake.
  static bool get _screenOnly =>
      _kacCode(
        () => rust_kac
            .kacScreenOnlyCode(
              platformCode: _kacPlatformCode(defaultTargetPlatform),
            )
            .toInt(),
        () =>
            defaultTargetPlatform == TargetPlatform.android ||
                defaultTargetPlatform == TargetPlatform.iOS
            ? 1
            : 0,
      ) ==
      1;

  static String _modeLabel(AppLocalizations l10n, KeepAwakeMode mode) =>
      switch (_kacCode(
        () => rust_kac.kacModeLabelCode(modeCode: _kacModeCode(mode)).toInt(),
        () => _kacModeCode(mode),
      )) {
        1 => l10n.keep_awake_mode_while_working,
        2 => l10n.keep_awake_mode_always,
        _ => l10n.keep_awake_mode_off,
      };

  static String _modeDescription(AppLocalizations l10n, KeepAwakeMode mode) =>
      switch (_kacCode(
        () => rust_kac
            .kacModeDescriptionCode(
              screenOnly: _screenOnly,
              modeCode: _kacModeCode(mode),
            )
            .toInt(),
        () => _screenOnly ? _kacModeCode(mode) : _kacModeCode(mode) + 3,
      )) {
        0 => l10n.keep_awake_off_help_mobile,
        1 => l10n.keep_awake_while_working_help_mobile,
        2 => l10n.keep_awake_always_help_mobile,
        3 => l10n.keep_awake_off_help,
        4 => l10n.keep_awake_while_working_help,
        _ => l10n.keep_awake_always_help,
      };
  @override
  Widget build(BuildContext context) {
    if (_kacCode(
          () => rust_kac
              .kacCardVisibleCode(runnerSupported: _runnerSupported)
              .toInt(),
          () => _runnerSupported ? 1 : 0,
        ) ==
        0) {
      return const SizedBox.shrink();
    }
    final l10n = context.sharedL10n;
    final theme = Theme.of(context);
    final store = KeepAwakePolicyStore(widget.preferences);
    final card = Card(
      key: const Key('keep-awake-settings-card'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: ValueListenableBuilder<int>(
          valueListenable: keepAwakePolicyChanges,
          builder: (context, _, _) {
            final selected = store.read();
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.bolt_outlined, color: theme.colorScheme.primary),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _kacCode(
                                  () => rust_kac
                                      .kacTitleCode(screenOnly: _screenOnly)
                                      .toInt(),
                                  () => _screenOnly ? 1 : 0,
                                ) ==
                                1
                            ? l10n.keep_awake_title_mobile
                            : l10n.keep_awake_title,
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  _modeDescription(l10n, selected),
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final mode in KeepAwakeMode.values)
                      ChoiceChip(
                        key: Key('keep-awake-mode-${mode.name}'),
                        label: Text(_modeLabel(l10n, mode)),
                        selected:
                            _kacCode(
                              () => rust_kac
                                  .kacChipSelectedCode(
                                    selectedCode: _kacModeCode(selected),
                                    modeCode: _kacModeCode(mode),
                                  )
                                  .toInt(),
                              () => selected == mode ? 1 : 0,
                            ) ==
                            1,
                        onSelected: (_) => store.write(mode),
                      ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
    final header = widget.header;
    if (_kacCode(
          () => rust_kac.kacHeaderCode(hasHeader: header != null).toInt(),
          () => header != null ? 1 : 0,
        ) ==
        0) {
      return card;
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [header!, card],
    );
  }
}
