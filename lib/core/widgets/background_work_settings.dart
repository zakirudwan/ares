import 'package:flutter/material.dart';

import '../../src/rust/api/background_work_settings.dart' as rust_bws;
import '../../src/rust/frb_generated.dart' show RustLib;
import '../l10n/l10n.dart';
import '../services/background_work_prefs.dart';

bool _rustBwsInitStarted = false;

void _noteRustBwsFailure() {
  if (!_rustBwsInitStarted) {
    _rustBwsInitStarted = true;
    RustLib.init().catchError((_) {});
  }
}

/// Rust decision code, or the identical Dart fallback when the native
/// library is unavailable or Rust declines with a negative code.
int _bwsCode(int Function() call, int Function() fallback) {
  try {
    final code = call();
    return code < 0 ? fallback() : code;
  } catch (_) {
    _noteRustBwsFailure();
    return fallback();
  }
}

/// Device-local controls, intentionally independent of dashboard/model reads.
class BackgroundWorkSettings extends StatefulWidget {
  final Future<bool> Function()? openBatterySettings;

  const BackgroundWorkSettings({super.key, this.openBatterySettings});

  @override
  State<BackgroundWorkSettings> createState() => _BackgroundWorkSettingsState();
}

class _BackgroundWorkSettingsState extends State<BackgroundWorkSettings> {
  bool _saving = false;
  bool _opening = false;

  Future<void> _setEnabled(bool enabled) async {
    setState(() => _saving = true);
    var failed = false;
    try {
      await BackgroundWorkPrefsStore.setEnabled(enabled);
    } catch (_) {
      failed = true;
    }
    // Only mounted/failed flags cross to Rust; l10n stays Dart and is
    // evaluated only in the error branch. Unknown codes decline to the
    // original catch/finally decision verbatim.
    switch (_bwsCode(
      () =>
          rust_bws.bwsSaveSettleCode(mounted: mounted, failed: failed).toInt(),
      () => !mounted ? 0 : (failed ? 2 : 1),
    )) {
      case 0:
        break;
      case 1:
        setState(() => _saving = false);
      case 2:
        try {
          if (mounted) {
            _showError(context.l10n.background_work_save_failed);
          }
        } finally {
          if (mounted) setState(() => _saving = false);
        }
      default:
        try {
          if (failed && mounted) {
            _showError(context.l10n.background_work_save_failed);
          }
        } finally {
          if (mounted) setState(() => _saving = false);
        }
    }
  }

  Future<void> _openBatterySettings() async {
    setState(() => _opening = true);
    var opened = false;
    try {
      opened =
          await (widget.openBatterySettings ??
              BackgroundWorkPlatform.openBatterySettings)();
    } catch (_) {
      // Optional platform integration must not turn a tap into a crash.
    }
    // mounted/opened flags only; the platform effect and l10n stay Dart.
    // Unknown codes decline to the original Dart decision verbatim.
    switch (_bwsCode(
      () => rust_bws
          .bwsBatterySettleCode(mounted: mounted, opened: opened)
          .toInt(),
      () => !mounted ? 0 : (opened ? 1 : 2),
    )) {
      case 0:
        return;
      case 1:
        setState(() => _opening = false);
      case 2:
        setState(() => _opening = false);
        if (mounted) _showError(context.l10n.battery_settings_unavailable);
      default:
        if (!mounted) return;
        setState(() => _opening = false);
        if (!opened) _showError(context.l10n.battery_settings_unavailable);
    }
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    // Busy bitmask resolved once per build; saving/opening stay
    // independent. Unknown codes decline to the fields verbatim.
    final controls = _bwsCode(
      () =>
          rust_bws.bwsControlsCode(saving: _saving, opening: _opening).toInt(),
      () => (_saving ? 1 : 0) | (_opening ? 2 : 0),
    );
    final switchDisabled = switch (controls) {
      0 || 2 => false,
      1 || 3 => true,
      _ => _saving,
    };
    final tileDisabled = switch (controls) {
      0 || 1 => false,
      2 || 3 => true,
      _ => _opening,
    };
    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ValueListenableBuilder<bool>(
            valueListenable: backgroundWorkEnabled,
            builder: (context, enabled, _) => SwitchListTile(
              secondary: const Icon(Icons.sync_outlined),
              title: Text(context.l10n.keep_chats_active_in_background),
              subtitle: Text(context.l10n.background_work_description),
              value: enabled,
              onChanged: switchDisabled ? null : _setEnabled,
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(context.l10n.background_work_limits),
                const SizedBox(height: 8),
                Text(context.l10n.background_work_disclosure),
              ],
            ),
          ),
          const Divider(height: 1),
          ListTile(
            leading: const Icon(Icons.battery_saver_outlined),
            title: Text(context.l10n.battery_optimisation_settings),
            subtitle: Text(context.l10n.battery_optimisation_description),
            trailing: const Icon(Icons.open_in_new),
            onTap: tileDisabled ? null : _openBatterySettings,
          ),
        ],
      ),
    );
  }
}
