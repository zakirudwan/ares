/// Shared "Desktop integration" settings card for Classic and NextGen.
///
/// Shown on Windows, macOS and Linux only. Every switch is device-local and
/// off by default; the card edits [DesktopOsPrefs] and the running
/// [DesktopIntegration] applies the change natively.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' hide ShortcutRegistry;
import 'package:shared_preferences/shared_preferences.dart';

import '../../src/rust/api/desktop_integration_card.dart' as rust_dic;
import '../../src/rust/frb_generated.dart' show RustLib;
import '../l10n/l10n.dart';
import '../services/shortcuts_store.dart';
import '../widgets/keyboard_shortcuts_settings_card.dart'
    show shortcutActionLabel, showShortcutChordEditor;
import 'desktop_integration.dart';
import 'desktop_os.dart';
import 'global_hotkey.dart';
import 'tray_controller.dart';

bool _rustDicInitStarted = false;

void _noteRustDicFailure() {
  if (!_rustDicInitStarted) {
    _rustDicInitStarted = true;
    RustLib.init().catchError((_) {});
  }
}

/// Rust decision code, or the identical Dart fallback when the native
/// library is unavailable or Rust declines with a negative code.
int _dicCode(int Function() call, int Function() fallback) {
  try {
    final code = call();
    return code < 0 ? fallback() : code;
  } catch (_) {
    _noteRustDicFailure();
    return fallback();
  }
}

/// The settings text for a rejected hotkey chord.
String hotkeyProblemText(AppLocalizations l, HotkeyCheck check) {
  final code = _dicCode(
    () => rust_dic
        .dicProblemTextCode(
          problemCode: switch (check.problem) {
            null => 0,
            HotkeyProblem.noModifier => 1,
            HotkeyProblem.superKey => 2,
            HotkeyProblem.reserved => 3,
            HotkeyProblem.inAppShortcut => 4,
          },
        )
        .toInt(),
    () => switch (check.problem) {
      HotkeyProblem.noModifier || null => 0,
      HotkeyProblem.superKey => 1,
      HotkeyProblem.reserved => 2,
      HotkeyProblem.inAppShortcut => 3,
    },
  );
  return switch (code) {
    1 => l.desktop_hotkey_super_key,
    2 => l.desktop_hotkey_reserved,
    3 => l.desktop_hotkey_in_app(
      shortcutActionLabel(l, check.action ?? ShortcutAction.commandPalette),
    ),
    _ => l.desktop_hotkey_no_modifier,
  };
}

class DesktopIntegrationCard extends StatelessWidget {
  const DesktopIntegrationCard({
    required this.preferences,
    this.integration,
    super.key,
  });

  final SharedPreferences preferences;

  /// Defaults to [DesktopIntegration.current].
  final DesktopIntegration? integration;

  Future<void> _changeHotkey(
    BuildContext context,
    DesktopOsPrefs prefs,
    GlobalHotkeyController? hotkey,
    KeyChord current,
    TargetPlatform platform,
  ) async {
    final l = context.sharedL10n;
    final next = await showShortcutChordEditor(
      context,
      title: l.desktop_hotkey_setting,
      initial: current,
    );
    if (_dicCode(
          () => rust_dic
              .dicChangeProceedCode(
                hasNext: next != null,
                contextMounted: context.mounted,
              )
              .toInt(),
          () => next != null && context.mounted ? 1 : 0,
        ) !=
        1) {
      return;
    }
    final chosen = next!;
    if (!context.mounted) return;
    final check =
        hotkey?.check(chosen) ??
        checkGlobalHotkey(
          chosen,
          platform: platform,
          inApp: ShortcutsStore(preferences).allBindings(),
        );
    if (_dicCode(
          () => rust_dic.dicChangeApplyCode(checkOk: check.isOk).toInt(),
          () => check.isOk ? 1 : 0,
        ) !=
        1) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          key: const Key('desktop-hotkey-rejected'),
          content: Text(hotkeyProblemText(l, check)),
        ),
      );
      return;
    }
    await prefs.setHotkeyChord(chosen.serialize());
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l = context.sharedL10n;
    final prefs = DesktopOsPrefs(preferences);
    final running = integration ?? DesktopIntegration.current;
    final hotkey = running?.hotkey;
    final platform = hotkey?.platform ?? defaultTargetPlatform;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Card(
      key: const Key('desktop-integration-card'),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: ValueListenableBuilder<int>(
          valueListenable: desktopOsPrefsChanges,
          builder: (context, _, _) {
            final parsedChord = KeyChord.parse(prefs.hotkeyChord);
            final chord =
                _dicCode(
                      () => rust_dic
                          .dicChordSourceCode(hasParsed: parsedChord != null)
                          .toInt(),
                      () => parsedChord != null ? 1 : 0,
                    ) ==
                    1
                ? parsedChord!
                : defaultQuickEntryChord(platform);
            final chordLabel = formatKeyChord(
              chord,
              appleSymbols:
                  _dicCode(
                    () => rust_dic
                        .dicAppleSymbolsCode(
                          platformCode: switch (platform) {
                            TargetPlatform.android => 0,
                            TargetPlatform.fuchsia => 1,
                            TargetPlatform.iOS => 2,
                            TargetPlatform.linux => 3,
                            TargetPlatform.macOS => 4,
                            TargetPlatform.windows => 5,
                          },
                        )
                        .toInt(),
                    () => platform == TargetPlatform.macOS ? 1 : 0,
                  ) ==
                  1,
            );
            String hotkeyText(HotkeyStatus status) {
              final code = _dicCode(
                () => rust_dic
                    .dicHotkeyTextCode(
                      statusCode: switch (status) {
                        HotkeyStatus.off => 0,
                        HotkeyStatus.registered => 1,
                        HotkeyStatus.conflict => 2,
                        HotkeyStatus.unsupported => 3,
                        HotkeyStatus.invalid => 4,
                      },
                    )
                    .toInt(),
                () => switch (status) {
                  HotkeyStatus.off => 0,
                  HotkeyStatus.registered => 1,
                  HotkeyStatus.conflict => 2,
                  HotkeyStatus.unsupported => 3,
                  HotkeyStatus.invalid => 4,
                },
              );
              return switch (code) {
                1 => l.desktop_hotkey_help(chordLabel),
                2 => l.desktop_hotkey_conflict(chordLabel),
                3 => l.desktop_hotkey_unsupported,
                4 => hotkeyProblemText(l, hotkey?.lastCheck ?? HotkeyCheck.ok),
                _ => chordLabel,
              };
            }

            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: Row(
                    children: [
                      Icon(
                        Icons.desktop_windows_outlined,
                        color: theme.colorScheme.primary,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          l.desktop_integration_title,
                          style: theme.textTheme.titleMedium,
                        ),
                      ),
                    ],
                  ),
                ),
                _supportGate(
                  running?.tray.supported,
                  supported: () => Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SwitchListTile(
                        key: const Key('desktop-tray-switch'),
                        title: Text(l.desktop_tray_setting),
                        subtitle: Text(l.desktop_tray_setting_help),
                        value: prefs.trayEnabled,
                        onChanged: (value) => prefs.setTrayEnabled(value),
                      ),
                      SwitchListTile(
                        key: const Key('desktop-close-to-tray-switch'),
                        title: Text(l.desktop_close_to_tray_setting),
                        value: prefs.closeToTray,
                        onChanged:
                            _dicCode(
                                  () => rust_dic
                                      .dicCloseToTrayEnabledCode(
                                        trayEnabled: prefs.trayEnabled,
                                      )
                                      .toInt(),
                                  () => prefs.trayEnabled ? 1 : 0,
                                ) ==
                                1
                            ? (value) => prefs.setCloseToTray(value)
                            : null,
                      ),
                      if (running != null)
                        ValueListenableBuilder<TrayStatus>(
                          valueListenable: running.tray.status,
                          builder: (context, status, _) =>
                              _dicCode(
                                    () => rust_dic
                                        .dicTrayStatusNoteCode(
                                          statusCode: switch (status) {
                                            TrayStatus.off => 0,
                                            TrayStatus.shown => 1,
                                            TrayStatus.unsupported => 2,
                                          },
                                        )
                                        .toInt(),
                                    () => status == TrayStatus.unsupported
                                        ? 1
                                        : 0,
                                  ) ==
                                  1
                              ? Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    16,
                                    0,
                                    16,
                                    8,
                                  ),
                                  child: Text(
                                    l.desktop_tray_unsupported,
                                    key: const Key('desktop-tray-unsupported'),
                                    style: muted,
                                  ),
                                )
                              : const SizedBox.shrink(),
                        ),
                    ],
                  ),
                  // One honest, disabled row instead of switches that could
                  // only fail after being turned on.
                  unsupported: () => ListTile(
                    key: const Key('desktop-tray-unavailable'),
                    enabled: false,
                    leading: const Icon(Icons.block_outlined),
                    title: Text(l.desktop_tray_setting),
                    subtitle: Text(
                      l.desktop_tray_unsupported,
                      key: const Key('desktop-tray-unsupported'),
                    ),
                  ),
                ),
                const Divider(height: 16),
                _supportGate(
                  hotkey?.supported,
                  supported: () => Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SwitchListTile(
                        key: const Key('desktop-hotkey-switch'),
                        title: Text(l.desktop_hotkey_setting),
                        subtitle: ValueListenableBuilder<HotkeyStatus>(
                          valueListenable: hotkey!.status,
                          builder: (context, status, _) => Text(
                            hotkeyText(status),
                            key: Key('desktop-hotkey-status-${status.name}'),
                          ),
                        ),
                        value: prefs.hotkeyEnabled,
                        onChanged: (value) => prefs.setHotkeyEnabled(value),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Wrap(
                          spacing: 8,
                          children: [
                            TextButton(
                              key: const Key('desktop-hotkey-change'),
                              onPressed: () => _changeHotkey(
                                context,
                                prefs,
                                hotkey,
                                chord,
                                platform,
                              ),
                              child: Text(l.desktop_hotkey_change),
                            ),
                            if (_dicCode(
                                  () => rust_dic
                                      .dicResetVisibleCode(
                                        hasHotkeyChord:
                                            prefs.hotkeyChord != null,
                                      )
                                      .toInt(),
                                  () => prefs.hotkeyChord != null ? 1 : 0,
                                ) ==
                                1)
                              TextButton(
                                key: const Key('desktop-hotkey-reset'),
                                onPressed: () => prefs.setHotkeyChord(null),
                                child: Text(l.desktop_hotkey_reset),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  unsupported: () => ListTile(
                    key: const Key('desktop-hotkey-unavailable'),
                    enabled: false,
                    leading: const Icon(Icons.block_outlined),
                    title: Text(l.desktop_hotkey_setting),
                    subtitle: Text(
                      l.desktop_hotkey_unsupported,
                      key: const Key('desktop-hotkey-status-unsupported'),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  /// Shows [supported] only once the runner has said it can do it, and one
  /// disabled row with the reason when it cannot. Nothing while it has not
  /// answered (or no integration runs in this window).
  static Widget _supportGate(
    ValueListenable<bool?>? support, {
    required Widget Function() supported,
    required Widget Function() unsupported,
  }) {
    if (_dicCode(
          () => rust_dic
              .dicSupportPresentCode(hasSupport: support != null)
              .toInt(),
          () => support != null ? 1 : 0,
        ) !=
        1) {
      return const SizedBox.shrink();
    }
    return ValueListenableBuilder<bool?>(
      valueListenable: support!,
      builder: (context, value, _) {
        final code = _dicCode(
          () => rust_dic
              .dicSupportValueCode(
                valueCode: switch (value) {
                  null => -1,
                  true => 1,
                  false => 0,
                },
              )
              .toInt(),
          () => switch (value) {
            null => 0,
            true => 1,
            false => 2,
          },
        );
        return switch (code) {
          1 => supported(),
          2 => unsupported(),
          _ => const SizedBox.shrink(),
        };
      },
    );
  }
}
