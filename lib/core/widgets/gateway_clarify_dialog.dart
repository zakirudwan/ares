import 'package:flutter/material.dart';

import '../models/gateway_clarify.dart';

import 'package:hermes_android/core/l10n/l10n.dart';

import '../../src/rust/api/gateway_clarify_dialog.dart' as rust_gcd;

final class _GcdPlanError extends StateError {
  _GcdPlanError(super.message);
}

int _gcdRaw(Object Function() call) {
  final Object v;
  try {
    v = call();
  } catch (e) {
    throw _GcdPlanError('gateway_clarify_dialog.dart plan failed: $e');
  }
  return v is int ? v : (v as dynamic).toInt() as int;
}

int _gcdCode(Object Function() call, int max) {
  final code = _gcdRaw(call);
  if (code < 0 || code > max) {
    throw _GcdPlanError(
      'gateway_clarify_dialog.dart plan decline/out-of-range: $code (max $max)',
    );
  }
  return code;
}

int _gcdExact(Object Function() call, int expected) {
  final code = _gcdRaw(call);
  if (code != expected) {
    throw _GcdPlanError(
      'gateway_clarify_dialog.dart plan decline/out-of-range: $code (exact $expected)',
    );
  }
  return code;
}

int _gcdCount(Object Function() call) {
  final code = _gcdRaw(call);
  if (code < 0) {
    throw _GcdPlanError(
      'gateway_clarify_dialog.dart plan decline/out-of-range: $code (count)',
    );
  }
  return code;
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
    final route = _gcdCode(
      () => rust_gcd.gcdAnswerRoute(
        multi: widget.request.multiSelect,
        customNonempty: custom.isNotEmpty,
        hasSelected: _selectedIndex != null,
      ),
      3,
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
    if (_gcdCode(
          () => rust_gcd.gcdSelectRoute(
            submitting: _submitting,
            multi: widget.request.multiSelect,
            addSucceeded: true,
          ),
          3,
        ) ==
        0) {
      return;
    }
    final toggleOff =
        widget.request.multiSelect &&
        _gcdCode(
              () => rust_gcd.gcdSelectRoute(
                submitting: false,
                multi: true,
                addSucceeded: !_selectedIndices.contains(index),
              ),
              3,
            ) ==
            1;
    setState(() {
      _error = null;
      if (widget.request.multiSelect) {
        if (toggleOff) {
          _selectedIndices.remove(index);
        } else {
          _selectedIndices.add(index);
        }
      } else {
        _selectedIndex = index;
        _otherController.clear();
      }
    });
  }

  Future<void> _respond(String answer) async {
    if (_gcdCode(() => rust_gcd.gcdRespondRoute(submitting: _submitting), 1) ==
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
          _gcdCode(
                () => rust_gcd.gcdCloseRoute(
                  mounted: mounted,
                  canClose: canClose,
                ),
                1,
              ) ==
              1) {
        final route = ModalRoute.of<bool>(context)!;
        final navigator = Navigator.of(context);
        if (_gcdCode(
              () => rust_gcd.gcdPopRoute(isCurrent: route.isCurrent),
              2,
            ) ==
            1) {
          navigator.pop(true);
        } else {
          // An approval can open above clarify while clarify.lock is pending.
          // A normal pop would close that approval, not this answered card.
          navigator.removeRoute(route, true);
        }
      }
    } on _GcdPlanError {
      // Plain fence: never leave the card stuck submitting.
      if (mounted) setState(() => _submitting = false);
      rethrow;
    } catch (_) {
      if (!mounted) {
        // Plain fence in catch: plan throw must not stick submitting.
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
          maxWidth: _gcdExact(
            () => rust_gcd.gcdContentMaxWidthCount(),
            560,
          ).toDouble(),
          maxHeight: _gcdExact(
            () => rust_gcd.gcdContentMaxHeightCount(),
            620,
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
                  _gcdCode(
                            () => rust_gcd.gcdHintCode(
                              multi: request.multiSelect,
                            ),
                            1,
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
                        _gcdCode(
                          () => rust_gcd.gcdSelectedCode(
                            multi: request.multiSelect,
                            inSet: _selectedIndices.contains(index),
                            isSelectedIndex: _selectedIndex == index,
                          ),
                          1,
                        ) ==
                        1,
                    button: true,
                    child: ListTile(
                      key: Key('clarify-choice-$index'),
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(switch (_gcdCode(
                        () => rust_gcd.gcdIconCode(
                          multi: request.multiSelect,
                          selected: request.multiSelect
                              ? _selectedIndices.contains(index)
                              : _selectedIndex == index,
                        ),
                        3,
                      )) {
                        0 => Icons.check_box_rounded,
                        1 => Icons.check_box_outline_blank_rounded,
                        2 => Icons.radio_button_checked_rounded,
                        _ => Icons.radio_button_off_rounded,
                      }),
                      title: Text(request.choices[index]),
                      enabled:
                          _gcdCode(
                            () => rust_gcd.gcdEnabledCode(
                              submitting: _submitting,
                            ),
                            1,
                          ) ==
                          1,
                      onTap: () => _selectChoice(index),
                    ),
                  ),
              ],
              SizedBox(
                height: _gcdCount(
                  () => rust_gcd.gcdGapCount(hasChoices: request.hasChoices),
                ).toDouble(),
              ),
              TextField(
                key: const Key('clarify-other-field'),
                controller: _otherController,
                autofocus:
                    _gcdCode(
                      () => rust_gcd.gcdAutofocusCode(
                        hasChoices: request.hasChoices,
                      ),
                      1,
                    ) ==
                    1,
                enabled:
                    _gcdCode(
                      () => rust_gcd.gcdEnabledCode(submitting: _submitting),
                      1,
                    ) ==
                    1,
                minLines: 1,
                maxLines: 4,
                textCapitalization: TextCapitalization.sentences,
                textInputAction: TextInputAction.done,
                decoration: InputDecoration(
                  border: const OutlineInputBorder(),
                  labelText:
                      _gcdCode(
                            () => rust_gcd.gcdLabelCode(
                              hasChoices: request.hasChoices,
                            ),
                            1,
                          ) ==
                          1
                      ? context.l10n.other_answer
                      : context.l10n.your_answer,
                ),
                onChanged: (value) {
                  setState(() {
                    _error = null;
                    if (_gcdCode(
                          () => rust_gcd.gcdOtherChangedRoute(
                            multi: request.multiSelect,
                            valueNonempty: value.trim().isNotEmpty,
                          ),
                          1,
                        ) ==
                        1) {
                      _selectedIndex = null;
                    }
                  });
                },
                onSubmitted: (_) {
                  final currentAnswer = _answer;
                  if (_gcdCode(
                        () => rust_gcd.gcdSubmitRoute(
                          answerNonempty: currentAnswer.isNotEmpty,
                        ),
                        1,
                      ) ==
                      1) {
                    _respond(currentAnswer);
                  }
                },
              ),
              if (_gcdCode(
                    () =>
                        rust_gcd.gcdErrorVisibleCode(hasError: _error != null),
                    1,
                  ) ==
                  1) ...[
                const SizedBox(height: 12),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    _error!,
                    key: const Key('clarify-error'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.error,
                    ),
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
              _gcdCode(
                    () => rust_gcd.gcdEnabledCode(submitting: _submitting),
                    1,
                  ) ==
                  1
              ? () => _respond('')
              : null,
          child: Text(context.l10n.skip),
        ),
        FilledButton(
          key: const Key('clarify-continue'),
          onPressed:
              _gcdCode(
                    () => rust_gcd.gcdContinueEnabledCode(
                      submitting: _submitting,
                      answerEmpty: answer.isEmpty,
                    ),
                    1,
                  ) ==
                  1
              ? () => _respond(answer)
              : null,
          child:
              _gcdCode(
                    () =>
                        rust_gcd.gcdContinueChildCode(submitting: _submitting),
                    1,
                  ) ==
                  1
              ? SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    semanticsLabel: context.l10n.loading,
                  ),
                )
              : Text(context.l10n.continue_label),
        ),
      ],
    );
  }
}
