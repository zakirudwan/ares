import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/l10n.dart';
import '../composer/failure_recovery.dart';
import '../history/transcript_redaction.dart';
import '../../src/rust/api/failure_recovery_card.dart' as rust_frc;

final class _FrcPlanError extends StateError {
  _FrcPlanError(super.message);
}

int _frcCode(int Function() c, int max) {
  final int v;
  try {
    v = c();
  } on _FrcPlanError {
    rethrow;
  } catch (e) {
    throw _FrcPlanError('frc plan native failure: $e');
  }
  if (v < 0 || v > max) {
    throw _FrcPlanError('frc plan code out of range: $v (max $max)');
  }
  return v;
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
      _frcCode(
        () => rust_frc.frcSwitchOnlyCode(
          switchRetries: widget.switchRetries,
          hasSwitchTo: widget.onSwitchTo != null,
          hasSuggestion: widget.recovery.suggestion != null,
          primaryIdx: widget.recovery.primary?.index ?? -1,
          secondaryIdx: widget.recovery.secondary?.index ?? -1,
        ),
        1,
      ) ==
      0;

  @override
  Widget build(BuildContext context) {
    final l10n = context.sharedL10n;
    final scheme = Theme.of(context).colorScheme;
    final omittedCode = _frcCode(
      () => rust_frc.frcOmittedCode(
        omittedExternal: widget.recovery.omittedExternal,
        hasPrimary: widget.recovery.primary != null,
      ),
      2,
    );
    final diagCode = _frcCode(
      () => rust_frc.frcDiagnosticsCode(
        showDiagnostics: widget.showDiagnostics,
        details: _details,
      ),
      2,
    );
    final omittedText = omittedCode == 0
        ? null
        : omittedCode == 1
        ? l10n.composer_failure_account_only
        : l10n.composer_failure_account;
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
                Expanded(
                  child: Semantics(
                    container: true,
                    header: true,
                    liveRegion: true,
                    label: omittedText == null
                        ? _safeMessage
                        : '$_safeMessage · $omittedText',
                    child: ExcludeSemantics(child: Text(_safeMessage)),
                  ),
                ),
                if (_frcCode(
                      () => rust_frc.frcDismissCode(
                        hasDismiss: widget.onDismiss != null,
                      ),
                      1,
                    ) ==
                    0)
                  Semantics(
                    container: true,
                    button: true,
                    enabled: true,
                    label: '${l10n.dismiss} · $_safeMessage',
                    onTap: widget.onDismiss,
                    child: ExcludeSemantics(
                      child: IconButton(
                        tooltip: l10n.dismiss,
                        onPressed: widget.onDismiss,
                        icon: const Icon(Icons.close, size: 18),
                        constraints: const BoxConstraints.tightFor(
                          width: 48,
                          height: 48,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            if (omittedText != null) ExcludeSemantics(child: Text(omittedText)),
            Wrap(
              spacing: 8,
              children: [
                if (_frcCode(
                      () =>
                          rust_frc.frcActionsCode(hasFiresAt: _firesAt != null),
                      1,
                    ) ==
                    0)
                  _scheduledCancel(l10n)
                else ...[
                  ?_button(widget.recovery.primary, primary: true),
                  ?_button(widget.recovery.secondary, primary: false),
                ],
              ],
            ),
            if (_switchOnly)
              Padding(
                padding: const EdgeInsets.only(right: 8, bottom: 4),
                child: Semantics(
                  container: true,
                  liveRegion: true,
                  label: l10n.composer_failure_switch_no_retry,
                  child: ExcludeSemantics(
                    child: Text(
                      l10n.composer_failure_switch_no_retry,
                      key: const ValueKey('failure-card-switch-no-retry'),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                ),
              ),
            if (diagCode != 0)
              Align(
                alignment: Alignment.centerLeft,
                child: Semantics(
                  container: true,
                  button: true,
                  enabled: true,
                  expanded: _details,
                  label: diagCode == 2
                      ? l10n.composer_failure_hide_details
                      : l10n.composer_failure_details,
                  onTap: _toggleDetails,
                  child: ExcludeSemantics(
                    child: TextButton(
                      style: TextButton.styleFrom(
                        minimumSize: const Size(48, 48),
                      ),
                      onPressed: _toggleDetails,
                      child: Text(
                        diagCode == 2
                            ? l10n.composer_failure_hide_details
                            : l10n.composer_failure_details,
                      ),
                    ),
                  ),
                ),
              ),
            if (diagCode == 2) ...[
              // Label konteks + value diagnostics satu node; SelectableText
              // TIDAK di-Exclude supaya aksi seleksi/copy semantics tetap.
              Semantics(
                container: true,
                label: '${l10n.composer_failure_details} · $_safeMessage',
                child: SelectableText(_safeDiagnostics),
              ),
              Semantics(
                container: true,
                button: true,
                enabled: true,
                label: '${l10n.composer_failure_copy} · $_safeMessage',
                onTap: _copyDiagnostics,
                child: ExcludeSemantics(
                  child: TextButton(
                    style: TextButton.styleFrom(
                      minimumSize: const Size(48, 48),
                    ),
                    onPressed: _copyDiagnostics,
                    child: Text(l10n.composer_failure_copy),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  void _toggleDetails() => setState(
    () => _details =
        _frcCode(() => rust_frc.frcDetailsToggleCode(details: _details), 1) ==
        1,
  );

  /// Diagnostics may arrive raw from a future caller; the card is the
  /// last gate before display, selection, semantics, and clipboard.
  String get _safeMessage => redactSecrets(widget.message);
  String get _safeDiagnostics => redactSecrets(widget.diagnosticsText);

  Future<void> _copyDiagnostics() async {
    try {
      await Clipboard.setData(ClipboardData(text: _safeDiagnostics));
    } on PlatformException {
      // Clipboard unavailable: details stay visible/selectable above.
    }
  }

  Widget _scheduledCancel(AppLocalizations l10n) {
    final retryAt = l10n.composer_failure_retry_at(
      formatResetClock(_firesAt! ~/ 1000),
    );
    void cancel() {
      _retry?.cancel();
      setState(() => _firesAt = null);
    }

    // A5 (integrate28): retryAt lives on its own live node;
    // the button label is just Cancel, so the time is not
    // announced twice in one node.
    return Semantics(
      container: true,
      liveRegion: true,
      label: retryAt,
      child: Semantics(
        container: true,
        button: true,
        enabled: true,
        label: l10n.cancel,
        onTap: cancel,
        child: ExcludeSemantics(
          child: TextButton(
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: cancel,
            child: Text(l10n.cancel),
          ),
        ),
      ),
    );
  }

  Widget? _button(RecoveryAction? action, {required bool primary}) {
    if (action == null) return null;
    final l10n = context.sharedL10n;
    final label = _label(l10n, action);
    final handlerCode = _frcCode(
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
      7,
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
    final buttonCode = _frcCode(
      () => rust_frc.frcButtonCode(
        handlerCode: handlerCode,
        labelPresent: label != null,
        primary: primary,
      ),
      2,
    );
    if (buttonCode == 0) return null;
    return buttonCode == 1
        ? FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: onPressed,
            child: Text(label!),
          )
        : TextButton(
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: onPressed,
            child: Text(label!),
          );
  }

  String? _label(AppLocalizations l10n, RecoveryAction action) {
    final labelCode = _frcCode(
      () => rust_frc.frcLabelCode(
        actionIdx: action.index,
        hasResetsAt: widget.resetsAt != null,
        hasSuggestion: widget.recovery.suggestion != null,
      ),
      7,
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
    final int? delay;
    try {
      delay = scheduledRetryDelayMs(widget.resetsAt, _now);
    } on FailureRecoveryPlanError {
      _retry?.cancel();
      if (mounted) setState(() => _firesAt = null);
      return;
    }
    if (_frcCode(() => rust_frc.frcScheduleCode(hasDelay: delay != null), 1) ==
        0) {
      widget.onRetry?.call();
      return;
    }
    _retry?.cancel();
    setState(() => _firesAt = _now + delay!);
    _retry = Timer(Duration(milliseconds: delay!), () {
      if (!mounted) return;
      final int fireCode;
      try {
        fireCode = _frcCode(
          () => rust_frc.frcTimerFireCode(mounted: mounted),
          1,
        );
      } on _FrcPlanError {
        setState(() => _firesAt = null);
        rethrow;
      }
      if (fireCode == 1) {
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
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: () => Navigator.pop(context, false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: () => Navigator.pop(context, true),
            child: Text(l10n.composer_failure_compress),
          ),
        ],
      ),
    );
    if (_frcCode(
          () => rust_frc.frcConfirmCode(
            resultCode: confirmed == null
                ? -1
                : confirmed
                ? 1
                : 0,
          ),
          1,
        ) ==
        0) {
      await widget.onCompress?.call();
    }
  }

  Future<void> _switchTo() async {
    final suggestion = widget.recovery.suggestion;
    final compress = widget.onSwitchTo;
    if (_frcCode(
          () => rust_frc.frcSwitchGuardCode(
            hasSuggestion: suggestion != null,
            hasSwitchTo: compress != null,
          ),
          1,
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
            if (_frcCode(
                  () => rust_frc.frcSwitchNoteCode(
                    switchRetries: widget.switchRetries,
                  ),
                  1,
                ) ==
                0)
              l10n.composer_failure_switch_no_retry,
          ].join('\n\n'),
        ),
        actions: [
          TextButton(
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: () => Navigator.pop(context, false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: () => Navigator.pop(context, true),
            child: Text(l10n.composer_failure_switch_model),
          ),
        ],
      ),
    );
    if (_frcCode(
          () => rust_frc.frcConfirmCode(
            resultCode: confirmed == null
                ? -1
                : confirmed
                ? 1
                : 0,
          ),
          1,
        ) ==
        0) {
      await compress!(suggestion!);
    }
  }
}
