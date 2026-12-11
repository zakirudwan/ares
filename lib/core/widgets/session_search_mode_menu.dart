import 'package:flutter/material.dart';

import '../../src/rust/api/session_search_mode_menu.dart' as rust_ssmm;
import '../../src/rust/frb_generated.dart' show RustLib;
import '../l10n/l10n.dart';
import '../services/session_search_preferences.dart';

bool _rustSsmmInitStarted = false;

void _noteRustSsmmFailure() {
  if (!_rustSsmmInitStarted) {
    _rustSsmmInitStarted = true;
    RustLib.init().catchError((_) {});
  }
}

/// Rust decision code, or the identical Dart fallback when the native
/// library is unavailable or Rust declines with a negative code.
int _ssmmCode(int Function() call, int Function() fallback) {
  try {
    final code = call();
    return code < 0 ? fallback() : code;
  } catch (_) {
    _noteRustSsmmFailure();
    return fallback();
  }
}

class SessionSearchModeMenu extends StatelessWidget {
  const SessionSearchModeMenu(this.access, {super.key});
  final SessionSearchAccess access;

  @override
  Widget build(BuildContext context) {
    final l = context.sharedL10n;
    final local = l.on_device;
    final gateway = l.release_core_search_gateway_mode(l.full_text);
    return PopupMenuButton<bool>(
      tooltip: l.release_core_search_mode_tooltip(
        l.search_mode,
        _ssmmCode(
                  () => rust_ssmm
                      .ssmmTooltipCode(serverEnabled: access.value)
                      .toInt(),
                  () => access.value ? 1 : 0,
                ) ==
                1
            ? gateway
            : local,
      ),
      icon: Icon(
        _ssmmCode(
                  () => rust_ssmm
                      .ssmmIconCode(serverEnabled: access.value)
                      .toInt(),
                  () => access.value ? 1 : 0,
                ) ==
                1
            ? Icons.manage_search
            : Icons.phone_android,
      ),
      itemBuilder: (_) {
        // Lazy: checked is read when the menu opens, not at build time.
        final checkedCode = _ssmmCode(
          () => rust_ssmm
              .ssmmCheckedItemCode(serverEnabled: access.value)
              .toInt(),
          () => access.value ? 1 : 0,
        );
        return [
          CheckedPopupMenuItem(
            value: false,
            checked: checkedCode == 0,
            child: Text(local),
          ),
          CheckedPopupMenuItem(
            value: true,
            checked: checkedCode == 1,
            child: Text(gateway),
          ),
        ];
      },
      onSelected: (enabled) async {
        try {
          await access.setServer(enabled);
        } catch (_) {
          if (_ssmmCode(
                    () => rust_ssmm
                        .ssmmErrorNoticeCode(contextMounted: context.mounted)
                        .toInt(),
                    () => context.mounted ? 1 : 0,
                  ) ==
                  1 &&
              context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  l.release_core_session_search_mode_menu_could_not_save_search_mode,
                ),
              ),
            );
          }
        }
      },
    );
  }
}
