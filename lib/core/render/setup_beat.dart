/// `setup_beat`: the onboarding chat's card for one beat, sent by the gateway
/// as a server request (`tui_gateway/contracts/server_requests.py`, built by
/// `tools/setup_beat_tool.py::_card`). The user's pick answers that request
/// on the socket it arrived on; Classic and NextGen hold one card per chat.
///
/// Answers follow the Desktop (`apps/desktop/src/store/setup-beat.ts`):
/// a pick sends `{answer}`, and closing the card sends `{}`, which the
/// backend reads as a card closed without its own answer and records what
/// this machine already has. Beats whose card applies something on the
/// computer running Hermes (the theme accent, connecting apps, installing
/// plugins) are only closed from Ares, never answered with a pick that Ares
/// could not apply.
library;

import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../../src/rust/api/setup_beat.dart' as rust_sb;
import '../../src/rust/frb_generated.dart' show RustLib;

bool _sbBool(bool Function() c, bool Function() f) {
  try {
    return c();
  } catch (_) {
    _noteSb();
    return f();
  }
}

int _sbInt(int Function() c, int Function() f) {
  try {
    return c();
  } catch (_) {
    _noteSb();
    return f();
  }
}

bool _sbInit = false;
void _noteSb() {
  if (!_sbInit) {
    _sbInit = true;
    RustLib.init().catchError((_) {});
  }
}

enum SetupBeatKind { name, theme, layout, connectors, plugins, tour, build }

class SetupBeatOption {
  const SetupBeatOption(this.id, this.label);

  final String id;
  final String label;
}

class SetupBeatRequest {
  const SetupBeatRequest({
    required this.requestId,
    required this.beat,
    required this.question,
    this.toolCallId,
    this.suggestedName,
    this.options = const [],
    this.names = const [],
  });

  /// The local handle the answer is routed by (never shown).
  final String requestId;
  final SetupBeatKind beat;
  final String question;

  /// The setup_beat call the card belongs to.
  final String? toolCallId;

  /// The name card's suggestion (the account name; never sent unless picked).
  final String? suggestedName;

  /// layout, tour and build: the backend's options; an answer must be one.
  final List<SetupBeatOption> options;

  /// connectors: suggested slugs; plugins: catalog plugin names.
  final List<String> names;

  /// A card the gateway built, or null for an unknown beat or shape.
  static SetupBeatRequest? parse(
    String requestId,
    Map<String, dynamic> params,
  ) {
    final beat = requestId.isEmpty
        ? null
        : SetupBeatKind.values
              .where((kind) => kind.name == params['beat'])
              .firstOrNull;
    final gate = _sbInt(
      () => rust_sb.sbParseGateCode(
        requestIdEmpty: requestId.isEmpty,
        beatPresent: beat != null,
      ),
      () => requestId.isEmpty ? 0 : (beat == null ? 1 : 2),
    );
    if (gate != 2) return null;
    final card = params['card'];
    final data =
        _sbInt(
              () => rust_sb.sbCardMapCode(cardIsMap: card is Map),
              () => card is Map ? 1 : 0,
            ) ==
            1
        ? card as Map
        : const {};
    List<String> strings(Object? value) {
      if (_sbInt(
            () => rust_sb.sbStringsListCode(valueIsList: value is List),
            () => value is List ? 1 : 0,
          ) !=
          1) {
        return const [];
      }
      return [
        for (final item in value as List)
          if (_sbBool(
            () => rust_sb.sbStringKeep(
              isString: item is String,
              trimNonempty: item is String
                  ? item.trim().isNotEmpty
                  : false,
            ),
            () => item is String && item.trim().isNotEmpty,
          ))
            (item as String).trim(),
      ];
    }
    final options = <SetupBeatOption>[];
    final rawOptions = data['options'];
    if (_sbInt(
          () => rust_sb.sbOptionsListCode(rawIsList: rawOptions is List),
          () => rawOptions is List ? 1 : 0,
        ) ==
        1) {
      for (final raw in rawOptions as List) {
        if (_sbBool(
          () => rust_sb.sbOptionSkip(isMap: raw is Map),
          () => raw is! Map,
        )) {
          continue;
        }
        final id = (raw as Map)['id'];
        final label = raw['label'];
        if (_sbBool(
          () => rust_sb.sbOptionKeep(
            idIsString: id is String,
            idNonempty: id is String ? id.isNotEmpty : false,
          ),
          () => id is String && id.isNotEmpty,
        )) {
          options.add(
            SetupBeatOption(
              id as String,
              _sbBool(
                    () => rust_sb.sbOptionLabelFallback(
                      labelIsString: label is String,
                      labelNonempty: label is String
                          ? label.isNotEmpty
                          : false,
                    ),
                    () => !(label is String && label.isNotEmpty),
                  )
                  ? id
                  : label as String,
            ),
          );
        }
      }
    }
    final suggested = data['suggested'];
    final toolCallId = params['tool_call_id'];
    return SetupBeatRequest(
      requestId: requestId,
      beat: beat!,
      question: _sbBool(
            () => rust_sb.sbQuestionFallback(
              questionIsNull: params['question'] == null,
            ),
            () => params['question'] == null,
          )
          ? ''
          : params['question'].toString().trim(),
      toolCallId: _sbBool(
            () => rust_sb.sbToolCallKeep(
              isString: toolCallId is String,
              nonempty: toolCallId is String
                  ? toolCallId.isNotEmpty
                  : false,
            ),
            () => toolCallId is String && toolCallId.isNotEmpty,
          )
          ? toolCallId as String
          : null,
      suggestedName: _sbBool(
            () => rust_sb.sbSuggestedKeep(
              beatCode: beat.index,
              isString: suggested is String,
            ),
            () => beat == SetupBeatKind.name && suggested is String,
          )
          ? (suggested as String).trim()
          : null,
      options: List.unmodifiable(options),
      names: List.unmodifiable(switch (_sbInt(
        () => rust_sb.sbNamesSourceCode(beatCode: beat.index),
        () => beat == SetupBeatKind.plugins
            ? 0
            : beat == SetupBeatKind.connectors
            ? 1
            : 2,
      )) {
        0 => strings(data['plugins']),
        1 => strings(suggested),
        _ => const <String>[],
      }),
    );
  }

  /// Whether Ares can answer this beat with a pick. The others only close.
  bool get answerable => _sbBool(
    () => rust_sb.sbAnswerable(
      beatCode: beat.index,
      optionsNonempty: options.isNotEmpty,
    ),
    () => switch (beat) {
      SetupBeatKind.name => true,
      SetupBeatKind.layout ||
      SetupBeatKind.tour ||
      SetupBeatKind.build => options.isNotEmpty,
      SetupBeatKind.theme ||
      SetupBeatKind.connectors ||
      SetupBeatKind.plugins => false,
    },
  );

  /// The `{answer: …}` result for [option] on an options beat.
  Map<String, dynamic> answerFor(SetupBeatOption option) => {
    'answer': switch (_sbInt(
      () => rust_sb.sbAnswerShapeCode(beatCode: beat.index),
      () => switch (beat) {
        SetupBeatKind.layout => 0,
        SetupBeatKind.tour => 1,
        _ => 2,
      },
    )) {
      0 => {'layout': option.id},
      1 => {'tour': option.id, 'label': option.label},
      _ => {'build': option.id, 'label': option.label},
    },
  };
}

/// What became of a card's answer.
enum SetupBeatSend {
  /// The answer went out on the request's socket; the card closes.
  sent,

  /// The request still waits here but the answer did not go out (its socket
  /// dropped). The card stays to be answered again, as on the Desktop,
  /// whose setup-beat store clears a card only once its answer is sent.
  failed,

  /// The request no longer waits here (answered elsewhere, withdrawn, or
  /// another chat's).
  closed,
}

/// Sends a result for the card.
typedef SetupBeatAnswer =
    Future<SetupBeatSend> Function(Map<String, dynamic> result);

/// The card for one waiting beat, drawn above the composer in both layouts.
class SetupBeatCard extends StatefulWidget {
  const SetupBeatCard({
    super.key,
    required this.request,
    required this.onAnswer,
  });

  final SetupBeatRequest request;
  final SetupBeatAnswer onAnswer;

  @override
  State<SetupBeatCard> createState() => _SetupBeatCardState();
}

class _SetupBeatCardState extends State<SetupBeatCard> {
  final _name = TextEditingController();
  var _sending = false;
  String? _error;

  @override
  void didUpdateWidget(SetupBeatCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_sbBool(
      () => rust_sb.sbRequestChanged(
        changed: oldWidget.request.requestId != widget.request.requestId,
      ),
      () => oldWidget.request.requestId != widget.request.requestId,
    )) {
      _name.clear();
      _sending = false;
      _error = null;
    }
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _send(Map<String, dynamic> result) async {
    if (_sbBool(
      () => rust_sb.sbSendBlocked(sending: _sending),
      () => _sending,
    )) {
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    final requestId = widget.request.requestId;
    SetupBeatSend outcome;
    try {
      outcome = await widget.onAnswer(result);
    } catch (_) {
      outcome = SetupBeatSend.failed;
    }
    if (!_sbBool(
      () => rust_sb.sbSendApply(
        mounted: mounted,
        requestIdEq: widget.request.requestId == requestId,
      ),
      () => mounted && widget.request.requestId == requestId,
    )) {
      return;
    }
    if (!mounted) return;
    final l = context.sharedL10n;
    setState(() {
      _sending = false;
      _error = switch (_sbInt(
        () => rust_sb.sbSendErrorCode(outcomeCode: outcome.index),
        () => switch (outcome) {
          SetupBeatSend.sent => 0,
          SetupBeatSend.failed => 1,
          SetupBeatSend.closed => 2,
        },
      )) {
        1 => l.setup_beat_send_failed,
        2 => l.setup_beat_not_waiting,
        _ => null,
      };
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = context.sharedL10n;
    final request = widget.request;
    final theme = Theme.of(context);
    final typed = _name.text.trim();
    final body = <Widget>[];
    switch (_sbInt(
      () => rust_sb.sbBodyCode(beatCode: request.beat.index),
      () => switch (request.beat) {
        SetupBeatKind.name => 0,
        SetupBeatKind.layout ||
        SetupBeatKind.tour ||
        SetupBeatKind.build => 1,
        SetupBeatKind.theme ||
        SetupBeatKind.connectors ||
        SetupBeatKind.plugins => 2,
      },
    )) {
      case 0:
        final suggested = request.suggestedName;
        if (_sbBool(
          () => rust_sb.sbSuggestedShown(
            present: suggested != null,
            nonempty: suggested?.isNotEmpty ?? false,
          ),
          () => suggested != null && suggested.isNotEmpty,
        )) {
          body.add(
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: ActionChip(
                key: const Key('setup-beat-suggested-name'),
                label: Text(l.setup_beat_use_name(suggested!)),
                onPressed: _sbBool(
                      () => rust_sb.sbSuggestedEnabled(sending: _sending),
                      () => !_sending,
                    )
                    ? () => _send({
                        'answer': {'name': suggested},
                      })
                    : null,
              ),
            ),
          );
        }
        body.add(
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const Key('setup-beat-name'),
                  controller: _name,
                  enabled: _sbBool(
                    () => rust_sb.sbNameFieldEnabled(sending: _sending),
                    () => !_sending,
                  ),
                  decoration: InputDecoration(
                    hintText: l.setup_beat_name_hint,
                    isDense: true,
                  ),
                  onChanged: (_) => setState(() {}),
                  onSubmitted: (value) {
                    if (_sbBool(
                      () => rust_sb.sbNameSubmitProceed(
                        trimNonempty: value.trim().isNotEmpty,
                      ),
                      () => value.trim().isNotEmpty,
                    )) {
                      _send({
                        'answer': {'name': value.trim()},
                      });
                    }
                  },
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                key: const Key('setup-beat-name-continue'),
                onPressed: _sbBool(
                      () => rust_sb.sbNameContinueEnabled(
                        sending: _sending,
                        typedEmpty: typed.isEmpty,
                      ),
                      () => !_sending && typed.isNotEmpty,
                    )
                    ? () => _send({
                        'answer': {'name': typed},
                      })
                    : null,
                child: Text(l.ng_continue),
              ),
            ],
          ),
        );
      case 1:
        body.add(
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final option in request.options)
                OutlinedButton(
                  key: Key('setup-beat-option-${option.id}'),
                  onPressed: _sbBool(
                        () => rust_sb.sbOptionEnabled(sending: _sending),
                        () => !_sending,
                      )
                      ? () => _send(request.answerFor(option))
                      : null,
                  child: Text(option.label),
                ),
            ],
          ),
        );
      default:
        if (_sbBool(
          () => rust_sb.sbNamesShown(namesNonempty: request.names.isNotEmpty),
          () => request.names.isNotEmpty,
        )) {
          body.add(Text(request.names.join(', ')));
        }
        body.add(
          Text(l.setup_beat_on_computer, style: theme.textTheme.bodySmall),
        );
    }
    // The composer stays below the card, so on a phone the card scrolls
    // within at most two fifths of the screen.
    return Card(
      key: Key('setup-beat-${request.requestId}'),
      margin: const EdgeInsets.fromLTRB(12, 6, 12, 6),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.4,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                _sbBool(
                      () => rust_sb.sbQuestionShown(
                        questionNonempty: request.question.isNotEmpty,
                      ),
                      () => request.question.isNotEmpty,
                    )
                    ? request.question
                    : l.setup_beat_title,
                style: theme.textTheme.titleSmall,
              ),
              const SizedBox(height: 8),
              ...body,
              if (_sbBool(
                () => rust_sb.sbErrorShown(errorPresent: _error != null),
                () => _error != null,
              )) ...[
                const SizedBox(height: 6),
                Text(
                  _error!,
                  key: const Key('setup-beat-error'),
                  style: TextStyle(color: theme.colorScheme.error),
                ),
              ],
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TextButton(
                  key: const Key('setup-beat-close'),
                  onPressed: _sbBool(
                        () => rust_sb.sbCloseEnabled(sending: _sending),
                        () => !_sending,
                      )
                      ? () => _send(const {})
                      : null,
                  child: Text(
                    _sbInt(
                              () => rust_sb.sbCloseLabelCode(
                                answerable: request.answerable,
                              ),
                              () => request.answerable ? 1 : 0,
                            ) ==
                            1
                        ? l.ng_not_now
                        : l.ng_continue,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
