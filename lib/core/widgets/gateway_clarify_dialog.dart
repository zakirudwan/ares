import 'package:flutter/material.dart';

import '../models/gateway_clarify.dart';

import 'package:hermes_android/core/l10n/l10n.dart';

import '../../src/rust/api/gateway_clarify_dialog.dart' as rust_gcd;
import '../../src/rust/frb_generated.dart' show RustLib;

int _gcdInt(int Function() c, int Function() f) {
  try {
    return c();
  } catch (_) {
    _noteGcd();
    return f();
  }
}

bool _gcdInit = false;
void _noteGcd() {
  if (!_gcdInit) {
    _gcdInit = true;
    RustLib.init().catchError((_) {});
  }
}

typedef ClarifyResponder = Future<void> Function(String answer);

/// Whether the card may still close the route it was opened in.
///
/// A gateway `request.cancel` closes the card itself while an answer is in
/// flight, and the screen that opened the card may have opened the next
/// question's card by the time [ClarifyResponder] completes. Popping then
/// closes whatever route is on top instead — the chat screen, or the next
/// question — so the card asks before it pops.
typedef ClarifyRouteOwner = bool Function();

class GatewayClarifyDialog extends StatefulWidget {
  final GatewayClarifyRequest request;
  final ClarifyResponder onRespond;

  /// Defaults to owning the route: a card mounted as a route of its own
  /// (tests, a single-question prompt) closes itself.
  final ClarifyRouteOwner? canCloseRoute;

  const GatewayClarifyDialog({
    required this.request,
    required this.onRespond,
    this.canCloseRoute,
    super.key,
  });

  @override
  State<GatewayClarifyDialog> createState() => _GatewayClarifyDialogState();
}

class _GatewayClarifyDialogState extends State<GatewayClarifyDialog> {
  final TextEditingController _otherController = TextEditingController();
  final Set<int> _selectedIndices = {};
  int? _selectedIndex;
  bool _submitting = false;
  String? _error;

  @override
  void dispose() {
    _otherController.dispose();
    super.dispose();
  }

  String get _answer {
    final custom = _otherController.text.trim();
    final route = _gcdInt(
      () => rust_gcd.gcdAnswerRoute(
        multi: widget.request.multiSelect,
        customNonempty: custom.isNotEmpty,
        hasSelected: _selectedIndex != null,
      ),
      () => widget.request.multiSelect
          ? 3
          : custom.isNotEmpty
          ? 0
          : _selectedIndex != null
          ? 1
          : 2,
    );
    if (route == 0) return custom;
    if (route == 1) return widget.request.choices[_selectedIndex!];
    if (route == 2) return '';

    final ordered = _selectedIndices.toList()..sort();
    final parts = [
      for (final index in ordered) widget.request.choices[index],
      if (custom.isNotEmpty) custom,
    ];
    return parts.join(', ');
  }

  void _selectChoice(int index) {
    if (_gcdInt(
          () => rust_gcd.gcdSelectRoute(
            submitting: _submitting,
            multi: widget.request.multiSelect,
            addSucceeded: true,
          ),
          () => _submitting
              ? 0
              : widget.request.multiSelect
              ? 2
              : 3,
        ) ==
        0) {
      return;
    }
    setState(() {
      _error = null;
      if (widget.request.multiSelect) {
        final added = _selectedIndices.add(index);
        if (_gcdInt(
              () => rust_gcd.gcdSelectRoute(
                submitting: false,
                multi: true,
                addSucceeded: added,
              ),
              () => added ? 2 : 1,
            ) ==
            1) {
          _selectedIndices.remove(index);
        }
      } else {
        _selectedIndex = index;
        _otherController.clear();
      }
    });
  }

  Future<void> _respond(String answer) async {
    if (_gcdInt(
          () => rust_gcd.gcdRespondRoute(submitting: _submitting),
          () => _submitting ? 0 : 1,
        ) ==
        0) {
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      await widget.onRespond(answer);
      // The answer may have been sent while the gateway cancelled the request:
      // the cancellation closes this card's route, and the screen may already
      // have opened the next question's card. Popping then would close a route
      // this card no longer owns.
      final canClose = mounted ? (widget.canCloseRoute?.call() ?? true) : false;
      if (mounted &&
          _gcdInt(
                () => rust_gcd.gcdCloseRoute(
                  mounted: mounted,
                  canClose: canClose,
                ),
                () => mounted && canClose ? 1 : 0,
              ) ==
              1) {
        final route = ModalRoute.of<bool>(context)!;
        final navigator = Navigator.of(context);
        if (_gcdInt(
              () => rust_gcd.gcdPopRoute(isCurrent: route.isCurrent),
              () => route.isCurrent ? 1 : 2,
            ) ==
            1) {
          navigator.pop(true);
        } else {
          // An approval can open above clarify while clarify.lock is pending.
          // A normal pop would close that approval, not this answered card.
          navigator.removeRoute(route, true);
        }
      }
    } catch (_) {
      if (_gcdInt(
            () => rust_gcd.gcdErrorRoute(mounted: mounted),
            () => mounted ? 1 : 0,
          ) ==
          0) {
        return;
      }
      setState(() {
        _submitting = false;
        _error =
            context.l10n.hermes_could_not_accept_the_answer_please_try_again;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final request = widget.request;
    final answer = _answer;

    return AlertDialog(
      icon: const Icon(Icons.help_outline_rounded),
      title: Text(context.l10n.hermes_needs_your_input),
      content: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: _gcdInt(
            () => rust_gcd.gcdContentMaxWidthCount(),
            () => 560,
          ).toDouble(),
          maxHeight: _gcdInt(
            () => rust_gcd.gcdContentMaxHeightCount(),
            () => 620,
          ).toDouble(),
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SelectableText(
                request.question,
                key: const Key('clarify-question'),
                style: theme.textTheme.titleMedium,
              ),
              if (request.hasChoices) ...[
                const SizedBox(height: 12),
                Text(
                  _gcdInt(
                            () => rust_gcd.gcdHintCode(
                              multi: request.multiSelect,
                            ),
                            () => request.multiSelect ? 1 : 0,
                          ) ==
                          1
                      ? context.l10n.select_one_or_more_options_then_continue
                      : context.l10n.select_one_option_or_enter_another_answer,
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 6),
                for (var index = 0; index < request.choices.length; index++)
                  Semantics(
                    selected:
                        _gcdInt(
                          () => rust_gcd.gcdSelectedCode(
                            multi: request.multiSelect,
                            inSet: _selectedIndices.contains(index),
                            isSelectedIndex: _selectedIndex == index,
                          ),
                          () =>
                              (request.multiSelect
                                  ? _selectedIndices.contains(index)
                                  : _selectedIndex == index)
                              ? 1
                              : 0,
                        ) ==
                        1,
                    button: true,
                    child: ListTile(
                      key: Key('clarify-choice-$index'),
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(switch (_gcdInt(
                        () => rust_gcd.gcdIconCode(
                          multi: request.multiSelect,
                          selected: request.multiSelect
                              ? _selectedIndices.contains(index)
                              : _selectedIndex == index,
                        ),
                        () => request.multiSelect
                            ? (_selectedIndices.contains(index) ? 0 : 1)
                            : (_selectedIndex == index ? 2 : 3),
                      )) {
                        0 => Icons.check_box_rounded,
                        1 => Icons.check_box_outline_blank_rounded,
                        2 => Icons.radio_button_checked_rounded,
                        _ => Icons.radio_button_off_rounded,
                      }),
                      title: Text(request.choices[index]),
                      enabled:
                          _gcdInt(
                            () => rust_gcd.gcdEnabledCode(
                              submitting: _submitting,
                            ),
                            () => _submitting ? 0 : 1,
                          ) ==
                          1,
                      onTap: () => _selectChoice(index),
                    ),
                  ),
              ],
              SizedBox(
                height: _gcdInt(
                  () => rust_gcd.gcdGapCount(hasChoices: request.hasChoices),
                  () => request.hasChoices ? 8 : 16,
                ).toDouble(),
              ),
              TextField(
                key: const Key('clarify-other-field'),
                controller: _otherController,
                autofocus:
                    _gcdInt(
                      () => rust_gcd.gcdAutofocusCode(
                        hasChoices: request.hasChoices,
                      ),
                      () => request.hasChoices ? 0 : 1,
                    ) ==
                    1,
                enabled:
                    _gcdInt(
                      () => rust_gcd.gcdEnabledCode(submitting: _submitting),
                      () => _submitting ? 0 : 1,
                    ) ==
                    1,
                minLines: 1,
                maxLines: 4,
                textCapitalization: TextCapitalization.sentences,
                textInputAction: TextInputAction.done,
                decoration: InputDecoration(
                  border: const OutlineInputBorder(),
                  labelText:
                      _gcdInt(
                            () => rust_gcd.gcdLabelCode(
                              hasChoices: request.hasChoices,
                            ),
                            () => request.hasChoices ? 1 : 0,
                          ) ==
                          1
                      ? context.l10n.other_answer
                      : context.l10n.your_answer,
                ),
                onChanged: (value) {
                  setState(() {
                    _error = null;
                    if (_gcdInt(
                          () => rust_gcd.gcdOtherChangedRoute(
                            multi: request.multiSelect,
                            valueNonempty: value.trim().isNotEmpty,
                          ),
                          () => !request.multiSelect && value.trim().isNotEmpty
                              ? 1
                              : 0,
                        ) ==
                        1) {
                      _selectedIndex = null;
                    }
                  });
                },
                onSubmitted: (_) {
                  final currentAnswer = _answer;
                  if (_gcdInt(
                        () => rust_gcd.gcdSubmitRoute(
                          answerNonempty: currentAnswer.isNotEmpty,
                        ),
                        () => currentAnswer.isNotEmpty ? 1 : 0,
                      ) ==
                      1) {
                    _respond(currentAnswer);
                  }
                },
              ),
              if (_gcdInt(
                    () =>
                        rust_gcd.gcdErrorVisibleCode(hasError: _error != null),
                    () => _error != null ? 1 : 0,
                  ) ==
                  1) ...[
                const SizedBox(height: 12),
                Text(
                  _error!,
                  key: const Key('clarify-error'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.error,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          key: const Key('clarify-skip'),
          onPressed:
              _gcdInt(
                    () => rust_gcd.gcdEnabledCode(submitting: _submitting),
                    () => _submitting ? 0 : 1,
                  ) ==
                  1
              ? () => _respond('')
              : null,
          child: Text(context.l10n.skip),
        ),
        FilledButton(
          key: const Key('clarify-continue'),
          onPressed:
              _gcdInt(
                    () => rust_gcd.gcdContinueEnabledCode(
                      submitting: _submitting,
                      answerEmpty: answer.isEmpty,
                    ),
                    () => _submitting || answer.isEmpty ? 0 : 1,
                  ) ==
                  1
              ? () => _respond(answer)
              : null,
          child:
              _gcdInt(
                    () =>
                        rust_gcd.gcdContinueChildCode(submitting: _submitting),
                    () => _submitting ? 1 : 0,
                  ) ==
                  1
              ? const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(context.l10n.continue_label),
        ),
      ],
    );
  }
}
