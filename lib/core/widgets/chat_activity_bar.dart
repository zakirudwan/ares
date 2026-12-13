import 'package:flutter/material.dart';

import '../../src/rust/api/chat_activity_bar.dart' as rust_cab;
import '../theme/hermes_theme.dart';

/// Rust decision code, or the identical Dart fallback when the native
/// library is unavailable or Rust declines with a negative code.
final class _CabPlanError extends StateError {
  _CabPlanError(super.message);
}

int _cabCode(int Function() call) {
  final int code;
  try {
    code = call();
  } catch (e) {
    throw _CabPlanError('_cabCode plan failed: $e');
  }
  if (code < 0) throw _CabPlanError('_cabCode plan decline: $code');
  return code;
}

/// Ephemeral turn activity, never a message or an item in saved chat history.
/// Terminal notices remain readable without implying that Hermes is typing.
class ChatActivityBar extends StatelessWidget {
  const ChatActivityBar({
    required this.text,
    this.isTerminalNotice = false,
    super.key,
  });

  final String text;
  final bool isTerminalNotice;

  @override
  Widget build(BuildContext context) {
    final tokens = HermesTokens.of(context);
    // Only the terminal-notice flag crosses to Rust; the text, key
    // strings and widget tree stay Dart. Resolved once per build: all
    // four mode sites below read this same value. An unknown code
    // declines to the field itself, verbatim.
    final terminal = switch (_cabCode(
      () => rust_cab.cabModeCode(isTerminalNotice: isTerminalNotice).toInt(),
    )) {
      1 => true,
      0 => false,
      _ => isTerminalNotice,
    };
    return Semantics(
      liveRegion: true,
      label: text,
      excludeSemantics: true,
      child: Container(
        key: ValueKey(terminal ? 'chat-turn-notice' : 'chat-current-activity'),
        width: double.infinity,
        margin: const EdgeInsets.fromLTRB(4, 2, 4, 2),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: tokens.accentContainer,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            if (terminal)
              Icon(
                Icons.info_outline,
                size: 14,
                color: tokens.onAccentContainer,
              )
            else
              SizedBox.square(
                dimension: 14,
                child: CircularProgressIndicator(
                  strokeWidth: 1.8,
                  color: tokens.onAccentContainer,
                ),
              ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                text,
                maxLines: terminal ? null : 2,
                overflow: terminal ? null : TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: tokens.onAccentContainer,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
