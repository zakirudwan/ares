import 'package:flutter/material.dart';

import '../../src/rust/api/slash_command_notice_card.dart' as rust_scnc;
import '../../src/rust/frb_generated.dart' show RustLib;
import '../theme/hermes_theme.dart';

import 'package:hermes_android/core/l10n/l10n.dart';

bool _rustScncInitStarted = false;

void _noteRustScncFailure() {
  if (!_rustScncInitStarted) {
    _rustScncInitStarted = true;
    RustLib.init().catchError((_) {});
  }
}

/// Rust decision code, or the identical Dart fallback when the native
/// library is unavailable or Rust declines with a negative code.
int _scncCode(int Function() call, int Function() fallback) {
  try {
    final code = call();
    return code < 0 ? fallback() : code;
  } catch (_) {
    _noteRustScncFailure();
    return fallback();
  }
}

/// Command output is local transcript context, not an assistant turn. It
/// reuses the notice card's shell so it reads as system output, never as a
/// reply the model produced.
class SlashCommandNoticeCard extends StatelessWidget {
  const SlashCommandNoticeCard({
    required this.command,
    required this.output,
    super.key,
  });

  final String command;
  final String output;

  @override
  Widget build(BuildContext context) {
    final tokens = HermesTokens.of(context);
    return Card(
      key: const Key('slash-command-notice'),
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: ExpansionTile(
        initiallyExpanded: true,
        leading: Icon(Icons.terminal, size: 21, color: tokens.muted),
        title: Text(context.l10n.slash_command_output),
        subtitle: Text(
          command,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(
            context,
          ).textTheme.bodySmall?.copyWith(color: tokens.muted),
        ),
        children: [
          Padding(
            padding: const EdgeInsets.all(14),
            child: Align(
              alignment: Alignment.centerLeft,
              child: SelectionArea(
                child: Text(
                  // Exact isEmpty, no trim: whitespace-only output is
                  // shown raw. Both branches stay lazy, as the
                  // original ternary; an unknown positive code falls
                  // back to the original Dart decision.
                  switch (_scncCode(
                    () => rust_scnc
                        .scncOutputCode(outputEmpty: output.isEmpty)
                        .toInt(),
                    () => output.isEmpty ? 1 : 0,
                  )) {
                    1 => context.l10n.slash_command_no_output,
                    0 => output,
                    _ => output.isEmpty
                        ? context.l10n.slash_command_no_output
                        : output,
                  },
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
