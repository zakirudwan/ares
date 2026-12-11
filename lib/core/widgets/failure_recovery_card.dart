import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/l10n.dart';
import '../composer/failure_recovery.dart';
import '../../src/rust/api/failure_recovery_card.dart' as rust_frc;
import '../../src/rust/frb_generated.dart' show RustLib;

int _frcInt(int Function() c, int Function() f) {
  try {
    return c();
  } catch (_) {
    _noteFrc();
    return f();
  }
}

bool _frcInit = false;
void _noteFrc() {
  if (!_frcInit) {
    _frcInit = true;
    RustLib.init().catchError((_) {});
  }
}

class FailureRecoveryCard extends StatefulWidget {
  const FailureRecoveryCard({
    super.key,
    required this.message,
    required this.recovery,
    required this.diagnosticsText,
    this.showDiagnostics = true,
    this.resetsAt,
    this.nowMs,
    this.onRetry,
    this.onCompress,
    this.onChooseModel,
    this.onSwitchTo,
    this.switchRetries = true,
    this.onNewSession,
    this.onEdit,
    this.onDismiss,
  });

  final String message;
  final PresentedRecovery recovery;
  final String diagnosticsText;
  final bool showDiagnostics;
  final int? resetsAt;

  /// Fixed clock for tests. A null clock uses the device clock and a timer.
  final int? nowMs;
  final VoidCallback? onRetry;
  final Future<void> Function()? onCompress;
  final VoidCallback? onChooseModel;
  final Future<void> Function(ModelSuggestion suggestion)? onSwitchTo;

  /// Whether [onSwitchTo] runs the failed turn again after switching. Where
  /// it cannot (a transport with no regenerate), the card and its confirm
  /// say so before the switch.
  final bool switchRetries;
  final VoidCallback? onNewSession;
  final VoidCallback? onEdit;
  final VoidCallback? onDismiss;

  @override
  State<FailureRecoveryCard> createState() => _FailureRecoveryCardState();
}

class _FailureRecoveryCardState extends State<FailureRecoveryCard> {
  bool _details = false;
  Timer? _retry;
  int? _firesAt;

  @override
  void dispose() {
    _retry?.cancel();
    super.dispose();
  }

  int get _now => widget.nowMs ?? DateTime.now().millisecondsSinceEpoch;

  /// A Switch to button that will not re-run the failed turn.
  // RecoveryAction index order is a contract with the Rust frc_* codes.
  bool get _switchOnly =>
      _frcInt(
        () => rust_frc.frcSwitchOnlyCode(
          switchRetries: widget.switchRetries,
          hasSwitchTo: widget.onSwitchTo != null,
          hasSuggestion: widget.recovery.suggestion != null,
          primaryIdx: widget.recovery.primary?.index ?? -1,
          secondaryIdx: widget.recovery.secondary?.index ?? -1,
        ),
        () =>
            !widget.switchRetries &&
                widget.onSwitchTo != null &&
                widget.recovery.suggestion != null &&
                (widget.recovery.primary == RecoveryAction.switchToModel ||
                    widget.recovery.secondary == RecoveryAction.switchToModel)
            ? 0
            : 1,
      ) ==
      0;

  @override
  Widget build(BuildContext context) {
    final l10n = context.sharedL10n;
    final scheme = Theme.of(context).colorScheme;
    final omittedCode = _frcInt(
      () => rust_frc.frcOmittedCode(
        omittedExternal: widget.recovery.omittedExternal,
        hasPrimary: widget.recovery.primary != null,
      ),
      () => !widget.recovery.omittedExternal
          ? 0
          : widget.recovery.primary == null
          ? 1
          : 2,
    );
    final diagCode = _frcInt(
      () => rust_frc.frcDiagnosticsCode(
        showDiagnostics: widget.showDiagnostics,
        details: _details,
      ),
      () => !widget.showDiagnostics
          ? 0
          : _details
          ? 2
          : 1,
    );
    return Material(
      color: scheme.errorContainer,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 4, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text(widget.message)),
                if (_frcInt(
                      () => rust_frc.frcDismissCode(
                        hasDismiss: widget.onDismiss != null,
                      ),
                      () => widget.onDismiss != null ? 0 : 1,
                    ) ==
                    0)
                  IconButton(
                    tooltip: l10n.dismiss,
                    onPressed: widget.onDismiss,
                    icon: const Icon(Icons.close, size: 18),
                  ),
              ],
            ),
            if (omittedCode != 0)
              Text(
                omittedCode == 1
                    ? l10n.composer_failure_account_only
                    : l10n.composer_failure_account,
              ),
            Wrap(
              spacing: 8,
              children: [
                if (_frcInt(
                      () =>
                          rust_frc.frcActionsCode(hasFiresAt: _firesAt != null),
                      () => _firesAt != null ? 0 : 1,
                    ) ==
                    0)
                  TextButton(
                    onPressed: () {
                      _retry?.cancel();
                      setState(() => _firesAt = null);
                    },
                    child: Text(l10n.cancel),
                  )
                else ...[
                  ?_button(widget.recovery.primary, primary: true),
                  ?_button(widget.recovery.secondary, primary: false),
                ],
              ],
            ),
            if (_switchOnly)
              Padding(
                padding: const EdgeInsets.only(right: 8, bottom: 4),
                child: Text(
                  l10n.composer_failure_switch_no_retry,
                  key: const ValueKey('failure-card-switch-no-retry'),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            if (diagCode != 0)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: () => setState(
                    () => _details =
                        _frcInt(
                          () =>
                              rust_frc.frcDetailsToggleCode(details: _details),
                          () => _details ? 0 : 1,
                        ) ==
                        1,
                  ),
                  child: Text(
                    diagCode == 2
                        ? l10n.composer_failure_hide_details
                        : l10n.composer_failure_details,
                  ),
                ),
              ),
            if (diagCode == 2) ...[
              SelectableText(widget.diagnosticsText),
              TextButton(
                onPressed: () => Clipboard.setData(
                  ClipboardData(text: widget.diagnosticsText),
                ),
                child: Text(l10n.composer_failure_copy),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget? _button(RecoveryAction? action, {required bool primary}) {
    if (action == null) return null;
    final l10n = context.sharedL10n;
    final label = _label(l10n, action);
    final handlerCode = _frcInt(
      () => rust_frc.frcHandlerCode(
        actionIdx: action.index,
        hasRetry: widget.onRetry != null,
        hasCompress: widget.onCompress != null,
        hasChoose: widget.onChooseModel != null,
        hasSwitchTo: widget.onSwitchTo != null,
        hasSuggestion: widget.recovery.suggestion != null,
        hasNewSession: widget.onNewSession != null,
        hasEdit: widget.onEdit != null,
      ),
      () => switch (action) {
        RecoveryAction.retry => widget.onRetry == null ? 0 : 1,
        RecoveryAction.retryAtReset => widget.onRetry == null ? 0 : 2,
        RecoveryAction.compress => widget.onCompress == null ? 0 : 3,
        RecoveryAction.chooseModel ||
        RecoveryAction.switchProvider ||
        RecoveryAction.openModelSettings =>
          widget.onChooseModel == null ? 0 : 4,
        RecoveryAction.switchToModel =>
          widget.onSwitchTo == null || widget.recovery.suggestion == null
              ? widget.onChooseModel == null
                    ? 0
                    : 4
              : 5,
        RecoveryAction.startNewSession => widget.onNewSession == null ? 0 : 6,
        RecoveryAction.editMessage ||
        RecoveryAction.continueReply => widget.onEdit == null ? 0 : 7,
        _ => 0,
      },
    );
    final VoidCallback? onPressed = switch (handlerCode) {
      1 => widget.onRetry,
      2 => _schedule,
      3 => _compress,
      4 => widget.onChooseModel,
      5 => _switchTo,
      6 => widget.onNewSession,
      7 => widget.onEdit,
      _ => null,
    };
    final buttonCode = _frcInt(
      () => rust_frc.frcButtonCode(
        handlerCode: handlerCode,
        labelPresent: label != null,
        primary: primary,
      ),
      () => handlerCode == 0 || label == null
          ? 0
          : primary
          ? 1
          : 2,
    );
    if (buttonCode == 0) return null;
    return buttonCode == 1
        ? FilledButton(onPressed: onPressed, child: Text(label!))
        : TextButton(onPressed: onPressed, child: Text(label!));
  }

  String? _label(AppLocalizations l10n, RecoveryAction action) {
    final labelCode = _frcInt(
      () => rust_frc.frcLabelCode(
        actionIdx: action.index,
        hasResetsAt: widget.resetsAt != null,
        hasSuggestion: widget.recovery.suggestion != null,
      ),
      () => switch (action) {
        RecoveryAction.retry => 1,
        RecoveryAction.retryAtReset => widget.resetsAt == null ? 1 : 2,
        RecoveryAction.compress => 3,
        RecoveryAction.chooseModel ||
        RecoveryAction.switchProvider ||
        RecoveryAction.openModelSettings => 4,
        RecoveryAction.switchToModel =>
          widget.recovery.suggestion == null ? 4 : 5,
        RecoveryAction.startNewSession => 6,
        RecoveryAction.editMessage || RecoveryAction.continueReply => 7,
        _ => 0,
      },
    );
    return switch (labelCode) {
      1 => l10n.composer_failure_retry,
      2 => l10n.composer_failure_retry_at(formatResetClock(widget.resetsAt!)),
      3 => l10n.composer_failure_compress,
      4 => l10n.composer_failure_switch_model,
      5 => l10n.composer_failure_switch_to(widget.recovery.suggestion!.label),
      6 => l10n.composer_failure_new_chat,
      7 => l10n.composer_failure_edit,
      _ => null,
    };
  }

  void _schedule() {
    final delay = scheduledRetryDelayMs(widget.resetsAt, _now);
    if (_frcInt(
          () => rust_frc.frcScheduleCode(hasDelay: delay != null),
          () => delay == null ? 0 : 1,
        ) ==
        0) {
      widget.onRetry?.call();
      return;
    }
    _retry?.cancel();
    setState(() => _firesAt = _now + delay!);
    _retry = Timer(Duration(milliseconds: delay!), () {
      if (_frcInt(
            () => rust_frc.frcTimerFireCode(mounted: mounted),
            () => mounted ? 0 : 1,
          ) ==
          1) {
        return;
      }
      setState(() => _firesAt = null);
      widget.onRetry?.call();
    });
  }

  Future<void> _compress() async {
    final l10n = context.sharedL10n;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        content: Text(l10n.composer_failure_confirm_compress),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(l10n.composer_failure_compress),
          ),
        ],
      ),
    );
    if (_frcInt(
          () => rust_frc.frcConfirmCode(
            resultCode: confirmed == null
                ? -1
                : confirmed
                ? 1
                : 0,
          ),
          () => confirmed == true ? 0 : 1,
        ) ==
        0) {
      await widget.onCompress?.call();
    }
  }

  Future<void> _switchTo() async {
    final suggestion = widget.recovery.suggestion;
    final compress = widget.onSwitchTo;
    if (_frcInt(
          () => rust_frc.frcSwitchGuardCode(
            hasSuggestion: suggestion != null,
            hasSwitchTo: compress != null,
          ),
          () => suggestion == null || compress == null ? 0 : 1,
        ) ==
        0) {
      widget.onChooseModel?.call();
      return;
    }
    final l10n = context.sharedL10n;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        content: Text(
          [
            l10n.composer_failure_confirm_model(suggestion!.label),
            if (_frcInt(
                  () => rust_frc.frcSwitchNoteCode(
                    switchRetries: widget.switchRetries,
                  ),
                  () => widget.switchRetries ? 1 : 0,
                ) ==
                0)
              l10n.composer_failure_switch_no_retry,
          ].join('\n\n'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(l10n.composer_failure_switch_model),
          ),
        ],
      ),
    );
    if (_frcInt(
          () => rust_frc.frcConfirmCode(
            resultCode: confirmed == null
                ? -1
                : confirmed
                ? 1
                : 0,
          ),
          () => confirmed == true ? 0 : 1,
        ) ==
        0) {
      await compress!(suggestion!);
    }
  }
}
