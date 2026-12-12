// The one guard between an Ares producer and a session-authority (Hermes
// 0.23+) gateway's closed wire contracts.
//
// A gateway that advertises `session_authority` in `gateway.ready` routes
// session verbs through `gateway/session_controls.py::AuthorityConnection`:
// its params models forbid unknown keys (`4001 invalid_params`), several
// legacy verbs no longer exist there (`session.title`, `session.branch`,
// `session.compress` answer `-32601`), and approvals and questions are
// answered by prompt id and execution generation.
//
// [CanonicalWire] is Ares's counterpart of Hermes Desktop's
// `canonicalProducerFrame` / `CanonicalDesktopProtocol`
// (apps/desktop/src/api/canonical-protocol.ts): it translates a legacy shape
// the owner has a canonical form for and refuses the rest by name before the
// wire, so nothing a producer sends reaches the gateway in a shape it
// rejects. `WsClient.send` applies it to every request on an authority
// socket; a legacy socket never goes through it.
import 'dart:convert';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart'
    show Int64List;
import 'dart:ui' show PlatformDispatcher;

import 'package:uuid/uuid.dart';

import '../../l10n/app_localizations.dart';
import '../../src/rust/api/canonical.dart' as rust_canonical;
import '../../src/rust/api/canonical_adapt.dart' as rust_ca;
import '../../src/rust/frb_generated.dart' show RustLib;
import '../l10n/l10n.dart' show resolvePreferredLocale;
import '../utils/rust_fallback_counter.dart';

bool _rustCanonicalInitStarted = false;

/// Pure decision pieces live in Rust (`rust/src/api/canonical.rs`) as
/// flag/code crossings; any native failure falls back to the Dart
/// originals below. Key formatting, receipt shaping, and stateful
/// bookkeeping never leave this file.
void _noteRustCanonicalFailure() {
  if (!_rustCanonicalInitStarted) {
    _rustCanonicalInitStarted = true;
    RustLib.init().catchError((_) {
      RustFallbackCounter.record(
        RustFallbackModule.canonicalWire,
        RustFallbackReason.initFailed,
      );
    });
  }
}

/// Validates a Rust index plan before any side effect: decline `[-1]`
/// and malformed plans return null (Dart original runs); [header] leading
/// code slots are skipped, the tail must be strictly increasing indices
/// in range.
List<int>? _cnIndices(List<int> plan, int count, {int header = 0}) {
  if (plan.length < header || plan.length - header > count) return null;
  if (header == 0 && plan.length == 1 && plan.single == -1) return null;
  var previous = -1;
  for (var i = header; i < plan.length; i++) {
    final index = plan[i];
    if (index <= previous || index >= count) return null;
    previous = index;
  }
  return plan.sublist(header);
}

// Latched after the first native failure; cleared only when init lands
// (or twice-init proves Rust is already up after an uninitialized failure).
bool _caNativeFailed = false;
void _caNoteFailure(Object error) {
  if (_caNativeFailed) return;
  _caNativeFailed = true;
  if (!error.toString().contains('not been initialized')) return;
  RustLib.init()
      .then((_) {
        _caNativeFailed = false;
        RustFallbackCounter.record(
          RustFallbackModule.canonicalWire,
          RustFallbackReason.latchOff,
        );
      })
      .catchError((Object e) {
        if (e.toString().contains('twice')) {
          _caNativeFailed = false;
          RustFallbackCounter.record(
            RustFallbackModule.canonicalWire,
            RustFallbackReason.latchOff,
          );
        } else {
          RustFallbackCounter.record(
            RustFallbackModule.canonicalWire,
            RustFallbackReason.initFailed,
          );
        }
      });
}

bool _caBool(bool Function() call, bool Function() fallback) {
  if (_caNativeFailed) {
    RustFallbackCounter.record(
      RustFallbackModule.canonicalWire,
      RustFallbackReason.latchOn,
    );
    return fallback();
  }
  try {
    return call();
  } catch (e) {
    RustFallbackCounter.record(
      RustFallbackModule.canonicalWire,
      RustFallbackReason.boolThrow,
    );
    _caNoteFailure(e);
    return fallback();
  }
}

int _caCode(Object Function() call, int Function() fallback) {
  if (_caNativeFailed) {
    RustFallbackCounter.record(
      RustFallbackModule.canonicalWire,
      RustFallbackReason.latchOn,
    );
    return fallback();
  }
  try {
    final v = call();
    return v is int ? v : (v as dynamic).toInt() as int;
  } catch (e) {
    RustFallbackCounter.record(
      RustFallbackModule.canonicalWire,
      RustFallbackReason.codeThrow,
    );
    _caNoteFailure(e);
    return fallback();
  }
}

/// What a refusal before the wire is about.
enum CanonicalRefusalKind {
  /// A `config.set` key (or a `scope` on a key that takes none) the owner
  /// does not serve.
  setting,

  /// A method the owner does not serve for this owner (a session-owned
  /// connector verb outside the manage_connections card).
  method,

  /// `session.create` options the owner's create contract has no field for.
  sessionOptions,

  /// An approval or question that is no longer the one the owner waits on.
  promptStale,

  /// The session's revision is not known, so a fenced edit cannot be made.
  revisionUnavailable,

  /// The session's execution generation is not known.
  generationUnavailable,

  /// A branch at a message that has no durable id yet.
  messageNotSaved,
}

/// The JSON-RPC code of a request refused before the wire. Never sent by a
/// gateway: `4001` there means its own refusal (or, on a legacy gateway, an
/// unknown session), and `-32601` drives capability fallbacks.
const canonicalRefusalCode = 4999;

/// `error.data.reason` of a request refused before the wire.
const canonicalRefusalReason = 'canonical_unavailable';

/// A request Ares did not send, because the session-authority gateway has no
/// form for it. [subject] is the setting, method or option list it names.
class CanonicalWireRefusal implements Exception {
  const CanonicalWireRefusal(this.kind, this.method, {this.subject = ''});

  final CanonicalRefusalKind kind;
  final String method;
  final String subject;

  /// The text shown to the user, in [strings]' language.
  String message(AppLocalizations strings) => switch (kind) {
    CanonicalRefusalKind.setting => strings.ng_wire_setting_unavailable(
      subject,
    ),
    CanonicalRefusalKind.method => strings.ng_wire_method_unavailable(subject),
    CanonicalRefusalKind.sessionOptions =>
      strings.ng_wire_session_options_unsupported(subject),
    CanonicalRefusalKind.promptStale => strings.ng_wire_prompt_stale,
    CanonicalRefusalKind.revisionUnavailable =>
      strings.ng_wire_revision_unavailable,
    CanonicalRefusalKind.generationUnavailable =>
      strings.ng_wire_generation_unavailable,
    CanonicalRefusalKind.messageNotSaved => strings.ng_wire_message_not_saved,
  };

  /// The JSON-RPC `error` object `WsClient.send` answers with, so every
  /// caller reads it as a definite refusal: nothing was sent.
  Map<String, dynamic> toError([AppLocalizations? strings]) => {
    'code': canonicalRefusalCode,
    'message': message(strings ?? canonicalWireStrings()),
    'data': {
      'reason': canonicalRefusalReason,
      'kind': kind.name,
      'method': method,
      if (subject.isNotEmpty) 'subject': subject,
    },
  };

  /// The refusal an `error.data` map (or a `JsonRpcError.data`) carries, or
  /// null when it is any other error. Lets a view show [message] in its own
  /// language instead of the device language the service used.
  static CanonicalWireRefusal? fromData(Object? data) {
    if (data is Map) {
      try {
        // Flag-only: reason/kind equality and method/subject text stay Dart.
        final reasonMatches = data['reason'] == canonicalRefusalReason;
        final kindIndex = reasonMatches
            ? CanonicalRefusalKind.values.indexWhere(
                (value) => value.name == data['kind'],
              )
            : -1;
        final code = rust_canonical.cnRefusalCode(
          reasonMatches: reasonMatches,
          kindIndex: kindIndex,
        );
        if (code == 0) return null;
        if (code >= 1 && code <= CanonicalRefusalKind.values.length) {
          return CanonicalWireRefusal(
            CanonicalRefusalKind.values[code - 1],
            data['method']?.toString() ?? '',
            subject: data['subject']?.toString() ?? '',
          );
        }
      } catch (_) {
        _noteRustCanonicalFailure();
      }
    }
    if (data is! Map || data['reason'] != canonicalRefusalReason) return null;
    final kind = CanonicalRefusalKind.values
        .where((value) => value.name == data['kind'])
        .firstOrNull;
    if (kind == null) return null;
    return CanonicalWireRefusal(
      kind,
      data['method']?.toString() ?? '',
      subject: data['subject']?.toString() ?? '',
    );
  }

  @override
  String toString() => 'CanonicalWireRefusal($method): ${kind.name} $subject';
}

/// The app's strings for a refusal raised outside any widget: the device
/// language, as notifications use.
AppLocalizations canonicalWireStrings() => lookupAppLocalizations(
  resolvePreferredLocale(
    PlatformDispatcher.instance.locales,
    AppLocalizations.supportedLocales,
  ),
);

/// `config.set` keys the owner serves
/// (`tui_gateway/contracts/canonical_projections.py::CanonicalConfigSetParams`,
/// `gateway/session_tui_config.py`), as Desktop's `CANONICAL_CONFIG_KEYS`.
const canonicalConfigKeys = <String>{
  'busy',
  'verbose',
  'yolo',
  'model',
  'reasoning',
  'fast',
  'daybreak',
  'personality',
  'approvals.mode',
  'voice.voice_chat_mode',
  'display.message_reactions',
  'display.in_app_tips',
  'display.in_app_tours',
};

/// The keys that take a `scope` (`reasoning --global`, the global yolo zap).
const canonicalScopedConfigKeys = <String>{'reasoning', 'yolo'};

/// The manage_connections card's calls the owner serves for a session-owned
/// operation (`gateway/session_connections.py`); any other session-owned
/// connector call is refused.
const canonicalOwnerConnectionVerbs = <String>{
  'connection.respond',
  'connectors.operation.status',
  'connectors.operation.wake',
  'connectors.connect',
};

/// Legacy RPC answers to a sensitive prompt. A session authority asks for a
/// sudo password or a secret as a server request and takes the answer as
/// that request's response frame; neither it nor its sidecar serves these.
const canonicalUnservedMethods = <String>{'sudo.respond', 'secret.respond'};

/// The levels `hermes_constants.parse_reasoning_effort` accepts.
const canonicalReasoningEfforts = <String>{
  'none',
  'false',
  'disabled',
  'minimal',
  'low',
  'medium',
  'high',
  'xhigh',
  'max',
  'ultra',
};

const _createKeys = <String>{
  'request_id',
  'source',
  'cwd',
  'model',
  'provider',
  'toolsets',
  'reasoning',
  'profile',
  'title',
  'hidden',
  'follow_profile_config',
  'service_tier',
  'cwd_explicit',
};

const _canonicalSources = <String>{
  'cli',
  'tui',
  'gui',
  'acp',
  'tool',
  'oneshot',
};

/// Whether a `config.set` for [key] can be sent on a session-authority
/// socket; a control for one that cannot is hidden or disabled there.
bool canonicalConfigAvailable(String key, {String? scope}) {
  try {
    // Flag-only: key/scope set membership stays Dart, guarded in order.
    final code = rust_canonical.cnConfigCode(
      keyInSet: canonicalConfigKeys.contains(key),
      hasScope: scope != null,
      keyScoped: scope != null && canonicalScopedConfigKeys.contains(key),
    );
    if (code == 0 || code == 1) return code == 1;
  } catch (_) {
    _noteRustCanonicalFailure();
  }
  return canonicalConfigKeys.contains(key) &&
      (scope == null || canonicalScopedConfigKeys.contains(key));
}

/// The composer picker's `config.set key=model` value (a model name, then
/// an optional `--provider id` and an optional `--session`) as the owner's
/// model mutation payload; null for a value with any other flag, which has
/// no canonical field.
Map<String, dynamic>? canonicalModelPick(Object? value) {
  try {
    // Flag-only: trim/split/equality and model/provider text stay Dart,
    // flags guarded in the Dart original's short-circuit order.
    final tokens = (value?.toString() ?? '').trim().split(RegExp(r'\s+'));
    final firstEmpty = tokens.first.isEmpty;
    final firstStartsDash = !firstEmpty && tokens.first.startsWith('-');
    var flags = tokens.sublist(1);
    final lastIsSession =
        !firstEmpty &&
        !firstStartsDash &&
        flags.isNotEmpty &&
        flags.last == '--session';
    if (lastIsSession) flags = flags.sublist(0, flags.length - 1);
    final flag0IsProvider =
        !firstEmpty &&
        !firstStartsDash &&
        flags.length == 2 &&
        flags[0] == '--provider';
    final code = rust_canonical.cnModelPickCode(
      tokenCount: tokens.length,
      firstEmpty: firstEmpty,
      firstStartsDash: firstStartsDash,
      lastIsSession: lastIsSession,
      flagCount: flags.length,
      flag0IsProvider: flag0IsProvider,
      providerEmpty: flag0IsProvider && flags[1].isEmpty,
      providerStartsDash: flag0IsProvider && flags[1].startsWith('-'),
    );
    if (code == 0) return null;
    if (code == 1 && tokens.length == (lastIsSession ? 2 : 1)) {
      return {'model': tokens.first};
    }
    if (code == 2 && tokens.length == (lastIsSession ? 4 : 3)) {
      return {'model': tokens.first, 'provider': tokens[2]};
    }
  } catch (_) {
    _noteRustCanonicalFailure();
  }
  return _canonicalModelPickDart(value);
}

Map<String, dynamic>? _canonicalModelPickDart(Object? value) {
  final tokens = (value?.toString() ?? '').trim().split(RegExp(r'\s+'));
  if (tokens.isEmpty || tokens.first.isEmpty || tokens.first.startsWith('-')) {
    return null;
  }
  final model = tokens.first;
  var flags = tokens.sublist(1);
  // The canonical model mutation is always session-scoped policy.
  if (flags.isNotEmpty && flags.last == '--session') {
    flags = flags.sublist(0, flags.length - 1);
  }
  if (flags.isEmpty) return {'model': model};
  if (flags.length != 2 ||
      flags[0] != '--provider' ||
      flags[1].isEmpty ||
      flags[1].startsWith('-')) {
    return null;
  }
  return {'model': model, 'provider': flags[1]};
}

/// A request as it goes on the wire, with the producer's own call kept for
/// reading the answer back in the shape that producer expects.
class CanonicalRequest {
  CanonicalRequest._(
    this.sourceMethod,
    this.sourceParams,
    this.method,
    this.params, {
    this.operation,
  });

  final String sourceMethod;
  final Map<String, dynamic> sourceParams;
  final String method;
  final Map<String, dynamic> params;

  /// The `session.mutate` operation this request became, if it did.
  final String? operation;

  bool get translated => method != sourceMethod || operation != null;
}

/// Raised inside [CanonicalWire.prepare] when a fenced edit needs the
/// session's revision or generation and the socket has not learned it: the
/// caller reads them (`session.resume`) and prepares again.
class CanonicalFencesNeeded implements Exception {
  const CanonicalFencesNeeded(this.sessionId, this.refusal);
  final String sessionId;
  final CanonicalWireRefusal refusal;
}

class _Prompt {
  _Prompt(this.kind, this.sessionId, this.generation, this.payload);
  final String kind;
  final String sessionId;
  final int generation;
  final Map<String, dynamic> payload;
}

/// One socket's canonical state: session revisions, the prompts its owner
/// waits on, and the edits whose answer is still unknown.
class CanonicalWire {
  CanonicalWire({required this.generationFor, String Function()? newId})
    : _newId = newId ?? const Uuid().v4;

  /// The execution generation the socket last admitted for a session.
  final int? Function(String sessionId) generationFor;
  final String Function() _newId;

  final _revisions = <String, int>{};
  final _prompts = <String, _Prompt>{};
  // [owner, operation, payload] -> the request whose outcome is unknown. A
  // retry after a lost reply re-presents it with the same request id, so the
  // owner answers with its first receipt instead of editing twice.
  final _mutations = <String, Map<String, dynamic>>{};
  // [owner, model payload] -> the owner's one-time token for a guarded model.
  final _modelConfirmations = <String, ({String token, bool sent})>{};

  // Key formatting stays Dart: jsonEncode of the pair is the whole job, so
  // profile/session text never crosses to Rust.
  static String _owner(Object? sessionId, Object? profile) => jsonEncode([
    profile is String && profile.isNotEmpty ? profile : 'default',
    sessionId,
  ]);

  /// The revision the next edit of [sessionId] must present, when known.
  int? revisionFor(String sessionId, {Object? profile}) =>
      _revisions[_owner(sessionId, profile)];

  /// Whether [id] is a prompt the owner published (`approval.request` /
  /// `clarify.request`) and still waits on.
  bool holdsPrompt(String id) => _prompts.containsKey(id);

  /// The request frame Ares hands its views for a canonical prompt, shaped
  /// like the legacy server request of the same kind so both layouts show
  /// their existing card (Desktop's `canonicalPromptParams`).
  static Map<String, dynamic> promptRequestParams(
    String kind,
    String sessionId,
    Map<String, dynamic> prompt,
  ) {
    try {
      // Flag-only shape code: kind equality and every value stay Dart.
      final isClarify = kind == 'clarify';
      final choices = prompt['choices'];
      final choicesIsList = choices is List;
      final code = rust_canonical.cnPromptRequestCode(
        isClarify: isClarify,
        choicesIsList: choicesIsList,
        choicesHasAlways:
            !isClarify && choicesIsList && choices.contains('always'),
        answersPresent: isClarify && prompt['answers'] != null,
        questionsIsList: isClarify && prompt['questions'] is List,
        multiSelectTrue:
            isClarify &&
            prompt['questions'] is! List &&
            prompt['multi_select'] == true,
        editPresent: !isClarify && prompt['edit'] != null,
      );
      final valid = isClarify
          ? const {1, 3, 5, 7}.contains(code)
          : const {0, 8, 16, 24}.contains(code);
      if (valid &&
          (code & 2 != 0) == (isClarify && prompt['answers'] != null) &&
          (code & 4 != 0) == (isClarify && prompt['questions'] is List) &&
          (code & 16 != 0) == (!isClarify && prompt['edit'] != null)) {
        return _promptRequestParamsDart(kind, sessionId, prompt);
      }
    } catch (_) {
      _noteRustCanonicalFailure();
    }
    return _promptRequestParamsDart(kind, sessionId, prompt);
  }

  static Map<String, dynamic> _promptRequestParamsDart(
    String kind,
    String sessionId,
    Map<String, dynamic> prompt,
  ) {
    final choices = prompt['choices'] is List
        ? List<dynamic>.from(prompt['choices'] as List)
        : const <dynamic>[];
    if (kind == 'clarify') {
      return {
        'session_id': sessionId,
        if (prompt['answers'] != null) 'answers': prompt['answers'],
        'questions': prompt['questions'] is List
            ? prompt['questions']
            : [
                {
                  'qid': prompt['prompt_id'],
                  'question': prompt['question'],
                  'choices': choices,
                  'multi_select': prompt['multi_select'] == true,
                },
              ],
      };
    }
    return {
      'session_id': sessionId,
      'request_id': prompt['prompt_id'],
      'command': prompt['command'],
      'description': prompt['description'],
      'choices': choices,
      'allow_permanent': choices.contains('always'),
      if (prompt['edit'] != null) 'edit': prompt['edit'],
    };
  }

  /// The open prompts of a `session.resume` / `session.create` snapshot as
  /// `open_requests` rows, after recording them.
  List<Map<String, dynamic>> _adoptSnapshotPrompts(Map<String, dynamic> value) {
    try {
      // Flag-only index plan: kind/id equality, payload and generations
      // stay Dart, guarded in the Dart original's short-circuit order.
      final sessionId = value['session_id'];
      final hasSession = sessionId is String;
      final prompts = hasSession ? value['prompts'] : null;
      final hasPrompts = prompts is List;
      final rawPrompts = hasPrompts ? prompts : const <dynamic>[];
      final isMap = <bool>[];
      final kindCodes = <int>[];
      final idIsString = <bool>[];
      final generationIsInt = <bool>[];
      final generations = <int>[];
      for (final raw in rawPrompts) {
        final map = raw is Map;
        final kind = map ? raw['kind'] : null;
        final kindCode = kind == 'approval'
            ? 1
            : kind == 'clarify'
            ? 2
            : 0;
        final idOk = kindCode != 0 && raw['prompt_id'] is String;
        final generation = idOk
            ? (raw as Map)['execution_generation'] ??
                  value['execution_generation']
            : null;
        isMap.add(map);
        kindCodes.add(kindCode);
        idIsString.add(idOk);
        generationIsInt.add(generation is int);
        generations.add(generation is int ? generation : 0);
      }
      final plan = rust_canonical.cnSnapshotPromptsPlan(
        hasSession: hasSession,
        hasPrompts: hasPrompts,
        isMap: isMap,
        kindCodes: kindCodes,
        idIsString: idIsString,
        generationIsInt: generationIsInt,
      );
      final indices = _cnIndices(plan, rawPrompts.length);
      if (indices != null &&
          indices.every(
            (i) => generationIsInt[i] && kindCodes[i] != 0 && idIsString[i],
          )) {
        if (!hasSession || !hasPrompts) return const [];
        return [
          for (final i in indices)
            () {
              final prompt = Map<String, dynamic>.from(rawPrompts[i] as Map);
              final kind = kindCodes[i] == 1 ? 'approval' : 'clarify';
              final id = prompt['prompt_id'] as String;
              _prompts[id] = _Prompt(
                kind,
                sessionId,
                generations[i],
                prompt,
              );
              return {
                'id': id,
                'method': kind,
                'params': promptRequestParams(kind, sessionId, prompt),
              };
            }(),
        ];
      }
    } catch (_) {
      _noteRustCanonicalFailure();
    }
    return _adoptSnapshotPromptsDart(value);
  }

  List<Map<String, dynamic>> _adoptSnapshotPromptsDart(
    Map<String, dynamic> value,
  ) {
    final sessionId = value['session_id'];
    final prompts = value['prompts'];
    if (!_caBool(
      () => rust_ca.caSnapshotGate(
        sessionString: sessionId is String,
        promptsList: sessionId is String && prompts is List,
      ),
      () => sessionId is String && prompts is List,
    )) {
      return const [];
    }
    final rows = <Map<String, dynamic>>[];
    for (final raw in prompts as List) {
      final prompt = raw is Map ? Map<String, dynamic>.from(raw) : null;
      final kind = prompt?['kind'];
      final id = prompt?['prompt_id'];
      final generation = prompt == null
          ? null
          : prompt['execution_generation'] ?? value['execution_generation'];
      // Flags guarded in the original short-circuit order; the
      // kind/id text and generation stay Dart.
      final rawMap = raw is Map;
      final kindString = rawMap && kind is String;
      final idString = kindString && id is String;
      final generationInt = idString && generation is int;
      final kindKnown =
          generationInt && (kind == 'approval' || kind == 'clarify');
      if (!_caBool(
        () => rust_ca.caSnapshotRowKeep(
          rawMap: rawMap,
          kindString: kindString,
          idString: idString,
          generationInt: generationInt,
          kindKnown: kindKnown,
        ),
        () =>
            raw is Map &&
            kind is String &&
            id is String &&
            generation is int &&
            (kind == 'approval' || kind == 'clarify'),
      )) {
        continue;
      }
      _prompts[id as String] = _Prompt(
        kind as String,
        sessionId as String,
        generation as int,
        prompt!,
      );
      rows.add({
        'id': id,
        'method': kind,
        'params': promptRequestParams(kind, sessionId, prompt),
      });
    }
    return rows;
  }

  /// A live `approval.request` / `clarify.request` event: the server-request
  /// frame to hand the views, or null when the event is not a canonical
  /// prompt.
  ({String id, String method, Map<String, dynamic> params})? adoptPromptEvent(
    String type,
    String? sessionId,
    Map<String, dynamic> payload,
    Object? envelopeGeneration,
  ) {
    try {
      // Flag-only: type equality and id/generation/payload stay Dart,
      // guarded in the Dart original's short-circuit order.
      final kindCode = type == 'approval.request'
          ? 1
          : type == 'clarify.request'
          ? 2
          : 0;
      final hasSession = kindCode != 0 && sessionId != null;
      final idIsString = hasSession && payload['prompt_id'] is String;
      final generation = envelopeGeneration ?? payload['execution_generation'];
      final code = rust_canonical.cnPromptEventCode(
        kindCode: kindCode,
        hasSession: hasSession,
        idIsString: idIsString,
        generationIsInt: idIsString && generation is int,
      );
      if (code == 0) return null;
      if ((code == 1 || code == 2) &&
          code == kindCode &&
          sessionId != null &&
          payload['prompt_id'] is String &&
          generation is int) {
        final id = payload['prompt_id'] as String;
        final kind = code == 1 ? 'approval' : 'clarify';
        _prompts[id] = _Prompt(kind, sessionId, generation, payload);
        return (
          id: id,
          method: kind,
          params: promptRequestParams(kind, sessionId, payload),
        );
      }
    } catch (_) {
      _noteRustCanonicalFailure();
    }
    final id = payload['prompt_id'];
    final generation = envelopeGeneration ?? payload['execution_generation'];
    final typeKnown = type == 'approval.request' || type == 'clarify.request';
    final sessionPresent = typeKnown && sessionId != null;
    final idString = sessionPresent && id is String;
    if (!_caBool(
      () => rust_ca.caPromptEventKeep(
        typeKnown: typeKnown,
        sessionPresent: sessionPresent,
        idString: idString,
        generationInt: idString && generation is int,
      ),
      () =>
          (type == 'approval.request' || type == 'clarify.request') &&
          sessionId != null &&
          id is String &&
          generation is int,
    )) {
      return null;
    }
    final kind = type.substring(0, type.length - '.request'.length);
    _prompts[id as String] = _Prompt(
      kind,
      sessionId!,
      generation as int,
      payload,
    );
    return (
      id: id,
      method: kind,
      params: promptRequestParams(kind, sessionId, payload),
    );
  }

  /// A settled prompt's id, when [type] is `approval.settled` /
  /// `clarify.settled` for one this socket holds.
  String? settlePromptEvent(String type, Map<String, dynamic> payload) {
    // The remove side effect runs before the decision, exactly
    // once: the fallback reads its captured result and never
    // removes a second time. Only flags cross to Rust.
    final typeSettled = type.endsWith('.settled');
    final id = typeSettled ? payload['prompt_id'] : null;
    final removed = typeSettled && id is String && _prompts.remove(id) != null;
    final keep = _caBool(
      () => rust_ca.caSettlePromptKeep(
        typeSettled: typeSettled,
        idString: typeSettled && id is String,
        removed: removed,
      ),
      () => typeSettled && id is String && removed,
    );
    return keep ? id as String : null;
  }

  /// Revisions the owner announces between this socket's own requests:
  /// `session.info` states it, `session.updated` is another viewer's
  /// committed edit (never moves it backwards).
  void noteEvent(String type, String? sessionId, Map<String, dynamic> payload) {
    if (sessionId != null) {
      try {
        // Flag-only: equality and the confirmation token/payload stay
        // Dart, guarded in the Dart original's short-circuit order; only
        // flags and revision counts cross.
        final owner = _owner(sessionId, null);
        final revisionValue = payload['revision'];
        final revisionIsInt = revisionValue is int;
        final eventCode = !revisionIsInt
            ? 0
            : type == 'session.info'
            ? 1
            : type == 'session.updated'
            ? 2
            : 0;
        final sameSession =
            eventCode == 2 && (payload['session_id'] ?? sessionId) == sessionId;
        final current = eventCode == 2 && sameSession
            ? _revisions[owner]
            : null;
        final confirmOpModel =
            eventCode == 2 && payload['operation'] == 'model';
        final confirmStatus =
            confirmOpModel && payload['status'] == 'confirmation_required';
        final confirmIsString =
            confirmStatus && payload['confirm'] is String;
        final confirmPayloadIsMap =
            confirmIsString && payload['payload'] is Map;
        final code = rust_canonical.cnNoteEventCode(
          hasSession: true,
          revisionIsInt: revisionIsInt,
          eventCode: eventCode,
          sameSession: sameSession,
          hasCurrent: current != null,
          currentRevision: current ?? 0,
          revision: revisionIsInt ? revisionValue : 0,
          confirmOpModel: confirmOpModel,
          confirmStatus: confirmStatus,
          confirmIsString: confirmIsString,
          confirmPayloadIsMap: confirmPayloadIsMap,
        );
        if (const {0, 1, 3, 4, 7}.contains(code) &&
            (code & 1 == 0 || revisionIsInt) &&
            (code & 4 == 0 || confirmPayloadIsMap)) {
          if (code & 1 != 0) {
            final revision = revisionValue as int;
            _revisions[owner] = revision;
            if (code & 2 != 0) _retireSuperseded(owner, revision);
          }
          if (code & 4 != 0) {
            _modelConfirmations[_confirmationKey(
              owner,
              Map<String, dynamic>.from(payload['payload'] as Map),
            )] = (token: payload['confirm'] as String, sent: false);
          }
          return;
        }
      } catch (_) {
        _noteRustCanonicalFailure();
      }
    }
    final revision = payload['revision'];
    final owner = sessionId == null ? null : _owner(sessionId, null);
    // Route 0 drop, 1 session.info, 2 newer session.updated,
    // 3 keep; flags guarded in the original short-circuit
    // order, revision counts only cross.
    final routeSession = sessionId != null;
    final routeRevisionInt = routeSession && revision is int;
    final routeUpdated = routeRevisionInt && type == 'session.updated';
    final routeSame =
        routeUpdated && (payload['session_id'] ?? sessionId) == sessionId;
    final routeCurrent = routeSame ? _revisions[owner] : null;
    final route = _caCode(
      () => rust_ca.caNoteEventRoute(
        sessionPresent: routeSession,
        revisionInt: routeRevisionInt,
        eventCode: !routeRevisionInt
            ? 0
            : type == 'session.info'
            ? 1
            : routeUpdated
            ? 2
            : 0,
        sameSession: routeSame,
        hasCurrent: routeSame && routeCurrent != null,
        current: routeCurrent ?? 0,
        revision: revision is int ? revision : 0,
      ),
      () => sessionId == null || revision is! int
          ? 0
          : type == 'session.info'
          ? 1
          : type == 'session.updated' &&
                (payload['session_id'] ?? sessionId) == sessionId &&
                revision > (_revisions[_owner(sessionId, null)] ?? -1)
          ? 2
          : 3,
    );
    if (route == 0) return;
    if (route == 1) {
      _revisions[owner!] = revision as int;
    } else if (route == 2) {
      _revisions[owner!] = revision as int;
      _retireSuperseded(owner, revision);
    }
    final confirmUpdated = type == 'session.updated';
    final confirmOpModel = confirmUpdated && payload['operation'] == 'model';
    final confirmStatus =
        confirmOpModel && payload['status'] == 'confirmation_required';
    final confirmString = confirmStatus && payload['confirm'] is String;
    if (_caBool(
      () => rust_ca.caNoteConfirmation(
        isUpdated: confirmUpdated,
        opModel: confirmOpModel,
        statusConfirmation: confirmStatus,
        confirmString: confirmString,
        payloadMap: confirmString && payload['payload'] is Map,
      ),
      () =>
          type == 'session.updated' &&
          payload['operation'] == 'model' &&
          payload['status'] == 'confirmation_required' &&
          payload['confirm'] is String &&
          payload['payload'] is Map,
    )) {
      _modelConfirmations[_confirmationKey(
        owner!,
        Map<String, dynamic>.from(payload['payload'] as Map),
      )] = (
        token: payload['confirm'] as String,
        sent: false,
      );
    }
  }

  String _confirmationKey(String owner, Map<String, dynamic> payload) =>
      jsonEncode([
        owner,
        _sorted({...payload}..remove('confirm')),
      ]);

  static Map<String, dynamic> _sorted(Map<String, dynamic> map) => {
    for (final key in map.keys.toList()..sort()) key: map[key],
  };

  Map<String, dynamic> _mutation(
    String method,
    Object? sessionId,
    Object? profile,
    String operation,
    Map<String, dynamic> payload, {
    required bool withGeneration,
  }) {
    if (sessionId is! String || sessionId.isEmpty) {
      throw CanonicalWireRefusal(
        CanonicalRefusalKind.revisionUnavailable,
        method,
      );
    }
    final owner = _owner(sessionId, profile);
    final key = jsonEncode([owner, operation, _sorted(payload)]);
    final revision = _revisions[owner];
    final generation = withGeneration ? generationFor(sessionId) : null;
    // Rust decides prune/retained/fence; Dart applies it to its maps and
    // keeps the original below as fallback.
    String? action;
    try {
      // Flag-only index plan: key/owner equality stays Dart, guarded;
      // the whole plan is validated before the first prune.
      final keys = _mutations.keys.toList();
      final isKey = [for (final other in keys) other == key];
      final sameOwner = [
        for (var i = 0; i < keys.length; i++)
          !isKey[i] && (jsonDecode(keys[i]) as List).first == owner,
      ];
      final plan = rust_canonical.cnMutationPlan(
        isKey: isKey,
        sameOwner: sameOwner,
        hasRevision: revision != null,
        withGeneration: withGeneration,
        hasGeneration: withGeneration && generation != null,
      );
      final prune = plan.isEmpty
          ? null
          : _cnIndices(plan, keys.length, header: 1);
      final code = plan.isEmpty ? -1 : plan.first;
      final retained = isKey.contains(true);
      final consistent =
          (code == 0) == retained &&
          (code != 1 || (!retained && revision == null)) &&
          (code != 2 ||
              (!retained &&
                  revision != null &&
                  withGeneration &&
                  generation == null)) &&
          (code != 3 ||
              (!retained &&
                  revision != null &&
                  !(withGeneration && generation == null)));
      if (prune != null &&
          code >= 0 &&
          code <= 3 &&
          consistent &&
          prune.every((i) => sameOwner[i] && !isKey[i])) {
        for (final i in prune) {
          _mutations.remove(keys[i]);
        }
        action = const ['retained', 'revision', 'generation', 'create'][code];
      }
    } catch (_) {
      _noteRustCanonicalFailure();
    }
    if (action == null) {
      // Only a session's very next control may retry an ambiguous one.
      _mutations.removeWhere(
        (other, _) => _caBool(
          () => rust_ca.caMutationPrune(
            sameKey: other == key,
            sameOwner:
                other != key && (jsonDecode(other) as List).first == owner,
          ),
          () => other != key && (jsonDecode(other) as List).first == owner,
        ),
      );
      final retained = _mutations.containsKey(key);
      final actionCode = _caCode(
        () => rust_ca.caMutationActionCode(
          retained: retained,
          hasRevision: !retained && revision != null,
          withGeneration: !retained && revision != null && withGeneration,
          hasGeneration:
              !retained &&
              revision != null &&
              withGeneration &&
              generation != null,
        ),
        () => retained
            ? 0
            : revision == null
            ? 1
            : withGeneration && generation == null
            ? 2
            : 3,
      );
      action = const [
        'retained',
        'revision',
        'generation',
        'create',
      ][actionCode];
    }
    if (action == 'retained') return _mutations[key]!;
    if (action == 'revision') {
      throw CanonicalFencesNeeded(
        sessionId,
        CanonicalWireRefusal(CanonicalRefusalKind.revisionUnavailable, method),
      );
    }
    if (action == 'generation') {
      throw CanonicalFencesNeeded(
        sessionId,
        CanonicalWireRefusal(
          CanonicalRefusalKind.generationUnavailable,
          method,
        ),
      );
    }
    return _mutations[key] = {
      'session_id': sessionId,
      'request_id': _newId(),
      'expected_revision': revision,
      'expected_generation': ?generation,
      'operation': operation,
      'payload': payload,
    };
  }

  CanonicalRequest _mutate(
    String method,
    Map<String, dynamic> params,
    String operation,
    Map<String, dynamic> payload, {
    required bool withGeneration,
    Object? session,
  }) {
    final mutation = _mutation(
      method,
      session ?? params['session_id'],
      params['profile'],
      operation,
      payload,
      withGeneration: withGeneration,
    );
    return CanonicalRequest._(method, params, 'session.mutate', {
      ...mutation,
      if (params['profile'] != null) 'profile': params['profile'],
    }, operation: operation);
  }

  Map<String, dynamic> _confirmedModel(
    Map<String, dynamic> params,
    Map<String, dynamic> payload,
  ) {
    final key = _confirmationKey(
      _owner(params['session_id'], params['profile']),
      payload,
    );
    final confirmation = _modelConfirmations[key];
    if (!_caBool(
      () => rust_ca.caConfirmedApply(
        hasConfirmation: confirmation != null,
        confirmFlag:
            confirmation != null && params['confirm_expensive_model'] == true,
        alreadySent:
            confirmation != null &&
            params['confirm_expensive_model'] != true &&
            confirmation.sent,
      ),
      () =>
          confirmation != null &&
          (params['confirm_expensive_model'] == true || confirmation.sent),
    )) {
      return payload;
    }
    _modelConfirmations[key] = (token: confirmation!.token, sent: true);
    return {...payload, 'confirm': confirmation.token};
  }

  /// [method] and [params] as the owner's contract takes them. Throws
  /// [CanonicalWireRefusal] for a request it has no form for, and
  /// [CanonicalFencesNeeded] when a fenced edit must first learn the
  /// session's revision or generation.
  CanonicalRequest prepare(String method, Map<String, dynamic> params) {
    CanonicalRequest same([Map<String, dynamic>? wire]) =>
        CanonicalRequest._(method, params, method, wire ?? params);
    try {
      // Flag/code-only dispatch: method name, payload and session stay
      // Dart, guarded; Dart builds payloads from its own params.
      final methodCode = switch (method) {
        'config.set' => 1,
        'session.title' => 2,
        'session.archive' => 3,
        'session.compress' => 4,
        'session.branch' ||
        'session.branch_stored' ||
        'session.branch_whole' => 5,
        'session.cwd.set' => 6,
        'session.workspace.move' => 7,
        'session.activate' => 8,
        'session.resume' => 9,
        'session.create' => 10,
        'session.interrupt' || 'session.redirect' || 'session.steer' => 11,
        'approval.respond' => 12,
        'clarify.respond' => 13,
        'clarify.lock' => 14,
        'prompt.submit' => 15,
        'bot_relay.deliver' => 16,
        _ => 0,
      };
      final isUnserved =
          methodCode == 0 && canonicalUnservedMethods.contains(method);
      final startsConnect =
          methodCode == 0 && !isUnserved && method.startsWith('connect');
      final isOwnerVerb =
          startsConnect && canonicalOwnerConnectionVerbs.contains(method);
      final owner = params['owner'];
      final submissionId = params['submission_id'] ?? params['input_id'];
      final action = rust_canonical.cnPrepareCode(
        methodCode: methodCode,
        branchThroughNonnull:
            methodCode == 5 && params['through_message_id'] != null,
        branchCountNonnull: methodCode == 5 && params['count'] != null,
        resumeHasLazy: methodCode == 9 && params.containsKey('lazy'),
        resumeHasInline: methodCode == 9 && params.containsKey('inline_images'),
        generationIsInt:
            methodCode == 11 && params['execution_generation'] is int,
        submissionIdOk:
            methodCode == 15 &&
            submissionId is String &&
            submissionId.isNotEmpty,
        startsConnect: startsConnect,
        isOwnerVerb: isOwnerVerb,
        isUnserved: isUnserved,
        ownerIsSession:
            startsConnect &&
            !isOwnerVerb &&
            owner is Map &&
            owner['type'] == 'session',
      );
      final expectedAction = switch (methodCode) {
        1 => 13,
        2 => 1,
        3 => 2,
        4 => 3,
        5 =>
          params['through_message_id'] == null && params['count'] != null
              ? 11
              : 4,
        6 => 5,
        7 => 6,
        8 => 7,
        9 =>
          params.containsKey('lazy') || params.containsKey('inline_images')
              ? 8
              : 0,
        10 => 14,
        11 => params['execution_generation'] is int ? 0 : 9,
        12 || 13 => 15,
        14 => 16,
        15 => submissionId is String && submissionId.isNotEmpty ? 0 : 10,
        16 => 17,
        _ =>
          isUnserved ||
                  (startsConnect &&
                      !isOwnerVerb &&
                      owner is Map &&
                      owner['type'] == 'session')
              ? 12
              : 0,
      };
      if (action == expectedAction) {
        switch (action) {
          case 0:
            return same();
          case 1:
            return _mutate(method, params, 'rename', {
              'title': params['title'],
            }, withGeneration: false);
          case 2:
            return _mutate(method, params, 'archive', {
              'archived': params['archived'],
            }, withGeneration: false);
          case 3:
            final focus = params['focus_topic'];
            return _mutate(method, params, 'compress', {
              if (focus is String && focus.isNotEmpty) 'focus': focus,
            }, withGeneration: true);
          case 4:
            final through = params['through_message_id'];
            final title = params['title'] ?? params['name'];
            return _mutate(
              method,
              params,
              'branch',
              {
                if (title is String && title.isNotEmpty) 'title': title,
                if (through is int && through > 0)
                  'through_message_id': through,
              },
              withGeneration: true,
              session: params['parent_session_id'] ?? params['session_id'],
            );
          case 5:
            return _mutate(method, params, 'workspace', {
              'cwd': params['cwd'],
            }, withGeneration: true);
          case 6:
            return _mutate(
              method,
              params,
              'workspace',
              {'cwd': params['cwd']},
              withGeneration: true,
              session: params['session_key'] ?? params['session_id'],
            );
          case 7:
            return CanonicalRequest._(method, params, 'session.resume', {
              'session_id': params['session_id'],
              if (params['profile'] != null) 'profile': params['profile'],
            });
          case 8:
            return same({
              for (final entry in params.entries)
                if (entry.key != 'lazy' && entry.key != 'inline_images')
                  entry.key: entry.value,
              if (params.containsKey('lazy')) 'omit_messages': false,
            });
          case 9:
            final sessionId = params['session_id'];
            final generation = sessionId is String
                ? generationFor(sessionId)
                : null;
            if (generation == null) {
              throw CanonicalWireRefusal(
                CanonicalRefusalKind.generationUnavailable,
                method,
              );
            }
            return same({...params, 'execution_generation': generation});
          case 10:
            return same({...params, 'submission_id': _newId()});
          case 11:
            throw CanonicalWireRefusal(
              CanonicalRefusalKind.messageNotSaved,
              method,
            );
          case 12:
            throw CanonicalWireRefusal(
              CanonicalRefusalKind.method,
              method,
              subject: method,
            );
          default:
            // 13-17: Dart branch bodies below.
            break;
        }
      }
    } on CanonicalWireRefusal {
      rethrow;
    } on CanonicalFencesNeeded {
      rethrow;
    } catch (_) {
      _noteRustCanonicalFailure();
    }
    switch (method) {
      case 'config.set':
        final key = params['key']?.toString() ?? '';
        final hasScope = params.containsKey('scope');
        if (!canonicalConfigKeys.contains(key) ||
            (hasScope && !canonicalScopedConfigKeys.contains(key))) {
          throw CanonicalWireRefusal(
            CanonicalRefusalKind.setting,
            method,
            subject: hasScope ? '$key (${params['scope']})' : key,
          );
        }
        if (key == 'model') {
          // A model pick is the owner's revision-fenced mutation; a config
          // write is refused there (`use_session_mutation_model`).
          final pick = canonicalModelPick(params['value']);
          if (pick == null) {
            throw CanonicalWireRefusal(
              CanonicalRefusalKind.setting,
              method,
              subject: key,
            );
          }
          return _mutate(
            method,
            params,
            'model',
            _confirmedModel(params, pick),
            withGeneration: true,
          );
        }
        final effort = (params['value']?.toString() ?? '').trim().toLowerCase();
        if (key == 'reasoning' &&
            params['scope'] != 'global' &&
            canonicalReasoningEfforts.contains(effort)) {
          try {
            return _mutate(method, params, 'reasoning', {
              'effort': effort,
            }, withGeneration: true);
          } on CanonicalFencesNeeded {
            // The owner also serves `config.set reasoning` itself (the
            // `/reasoning` command): send that instead of refusing.
            return same();
          } on CanonicalWireRefusal {
            return same();
          }
        }
        return same();
      case 'session.title':
        return _mutate(method, params, 'rename', {
          'title': params['title'],
        }, withGeneration: false);
      case 'session.archive':
        return _mutate(method, params, 'archive', {
          'archived': params['archived'],
        }, withGeneration: false);
      case 'session.compress':
        final focus = params['focus_topic'];
        return _mutate(method, params, 'compress', {
          if (focus is String && focus.isNotEmpty) 'focus': focus,
        }, withGeneration: true);
      case 'session.branch' ||
          'session.branch_stored' ||
          'session.branch_whole':
        final through = params['through_message_id'];
        if (through == null && params['count'] != null) {
          // Without a durable id the owner would copy the whole history.
          throw CanonicalWireRefusal(
            CanonicalRefusalKind.messageNotSaved,
            method,
          );
        }
        final title = params['title'] ?? params['name'];
        return _mutate(
          method,
          params,
          'branch',
          {
            if (title is String && title.isNotEmpty) 'title': title,
            if (through is int && through > 0) 'through_message_id': through,
          },
          withGeneration: true,
          session: params['parent_session_id'] ?? params['session_id'],
        );
      case 'session.cwd.set':
        return _mutate(method, params, 'workspace', {
          'cwd': params['cwd'],
        }, withGeneration: true);
      case 'session.workspace.move':
        return _mutate(
          method,
          params,
          'workspace',
          {'cwd': params['cwd']},
          withGeneration: true,
          session: params['session_key'] ?? params['session_id'],
        );
      case 'session.activate':
        // The canonical attach is `session.resume`.
        return CanonicalRequest._(method, params, 'session.resume', {
          'session_id': params['session_id'],
          if (params['profile'] != null) 'profile': params['profile'],
        });
      case 'session.resume':
        if (!params.containsKey('lazy') &&
            !params.containsKey('inline_images')) {
          return same();
        }
        return same({
          for (final entry in params.entries)
            if (entry.key != 'lazy' && entry.key != 'inline_images')
              entry.key: entry.value,
          // A lazy attach skipped the transcript prefetch: it takes it here.
          if (params.containsKey('lazy')) 'omit_messages': false,
        });
      case 'session.create':
        return same(_create(method, params));
      case 'session.interrupt' || 'session.redirect' || 'session.steer':
        if (params['execution_generation'] is int) return same();
        final sessionId = params['session_id'];
        final generation = sessionId is String
            ? generationFor(sessionId)
            : null;
        if (generation == null) {
          throw CanonicalWireRefusal(
            CanonicalRefusalKind.generationUnavailable,
            method,
          );
        }
        return same({...params, 'execution_generation': generation});
      case 'approval.respond' || 'clarify.respond':
        return same(_promptResponse(method, params));
      case 'clarify.lock':
        // A projected canonical question is answered by prompt id; a batch
        // request the owner sent as one frame keeps `clarify.lock`.
        final id = params['request_id'];
        if (id is! String || !_prompts.containsKey(id)) return same();
        return CanonicalRequest._(
          method,
          params,
          'clarify.respond',
          _promptResponse('clarify.respond', params),
        );
      case 'prompt.submit':
        // The owner admits identified input only.
        final id = params['submission_id'] ?? params['input_id'];
        if (id is String && id.isNotEmpty) return same();
        return same({...params, 'submission_id': _newId()});
      case 'bot_relay.deliver':
        return same(_botDelivery(params));
    }
    final owner = params['owner'];
    if (canonicalUnservedMethods.contains(method) ||
        method.startsWith('connect') &&
            owner is Map &&
            owner['type'] == 'session' &&
            !canonicalOwnerConnectionVerbs.contains(method)) {
      throw CanonicalWireRefusal(
        CanonicalRefusalKind.method,
        method,
        subject: method,
      );
    }
    return same();
  }

  Map<String, dynamic> _create(String method, Map<String, dynamic> input) {
    try {
      // Flag/code/index plan: key names and values stay Dart; Dart runs
      // the original mutations in original order after validation.
      final keys = input.keys.toList();
      int keyCode(String key) => switch (key) {
        'reasoning_effort' => 1,
        'fast' => 2,
        'room_plumbing' => 3,
        'service_tier' => 4,
        'cwd_explicit' => 5,
        'source' => 6,
        'reasoning' => 7,
        'follow_profile_config' => 8,
        _ => _createKeys.contains(key) ? 9 : 0,
      };
      final effort = input['reasoning_effort'];
      final picked = input['service_tier'];
      final pickedNonempty = picked is String && picked.isNotEmpty;
      final fast = input['fast'];
      final plan = rust_canonical.cnCreatePlan(
        keyCodes: [for (final key in keys) keyCode(key)],
        roomPlumbingTrue: input['room_plumbing'] == true,
        effortNonempty: effort is String && effort.isNotEmpty,
        pickedTierNonempty: pickedNonempty,
        fastCode: pickedNonempty
            ? 0
            : fast == true
            ? 1
            : fast == false
            ? -1
            : 0,
        cwdExplicitIsBool: input['cwd_explicit'] is bool,
        sourceCanonical: _canonicalSources.contains(input['source']),
      );
      final unsupportedIdx = plan.length < 2
          ? null
          : _cnIndices(plan, keys.length, header: 2);
      if (unsupportedIdx != null &&
          (plan[0] == 0 || plan[0] == 1) &&
          (plan[0] == 1) == unsupportedIdx.isNotEmpty &&
          unsupportedIdx.every((i) => !_createKeys.contains(keys[i])) &&
          keys.where((k) => !_createKeys.contains(k)).length ==
              unsupportedIdx.length) {
        final params = {...input};
        final effortValue = params.remove('reasoning_effort');
        final fastValue = params.remove('fast');
        final pickedValue = params['service_tier'];
        final roomPlumbing = params.remove('room_plumbing');
        final mask = plan[1];
        if (mask & 1 != 0 && roomPlumbing == true) {
          params['follow_profile_config'] = true;
        }
        if (mask & 2 != 0 && effortValue is String && effortValue.isNotEmpty) {
          params['reasoning'] = effortValue;
        }
        if (!(pickedValue is String && pickedValue.isNotEmpty)) {
          params.remove('service_tier');
          if (mask & 4 != 0 && fastValue == true) {
            params['service_tier'] = 'priority';
          }
          if (mask & 8 != 0 && fastValue == false) {
            params['service_tier'] = 'normal';
          }
        }
        if (mask & 32 != 0) params.remove('cwd_explicit');
        if (plan[0] == 1) {
          throw CanonicalWireRefusal(
            CanonicalRefusalKind.sessionOptions,
            method,
            subject: [for (final i in unsupportedIdx) keys[i]].join(', '),
          );
        }
        if (mask & 16 != 0) params['source'] = 'gui';
        return params;
      }
    } on CanonicalWireRefusal {
      rethrow;
    } catch (_) {
      _noteRustCanonicalFailure();
    }
    return _createDart(method, input);
  }

  Map<String, dynamic> _createDart(String method, Map<String, dynamic> input) {
    final params = {...input};
    final effort = params.remove('reasoning_effort');
    final fast = params.remove('fast');
    final picked = params['service_tier'];
    final roomPlumbing = params.remove('room_plumbing');
    // Mutation and throw order is the original's; only flags
    // and the unsupported count cross to Rust.
    if (_caBool(
      () =>
          rust_ca.caCreateRoomPlumbing(roomPlumbingTrue: roomPlumbing == true),
      () => roomPlumbing == true,
    )) {
      params['follow_profile_config'] = true;
    }
    if (_caBool(
      () => rust_ca.caCreateReasoning(
        effortString: effort is String,
        effortEmpty: effort is String && effort.isEmpty,
      ),
      () => effort is String && effort.isNotEmpty,
    )) {
      params['reasoning'] = effort;
    }
    final pickedKept = picked is String && picked.isNotEmpty;
    final tierCode = _caCode(
      () => rust_ca.caCreateTierCode(
        pickedString: picked is String,
        pickedEmpty: picked is String && picked.isEmpty,
        fastTrue: !pickedKept && fast == true,
        fastFalse: !pickedKept && fast != true && fast == false,
      ),
      () => picked is String && picked.isNotEmpty
          ? 0
          : fast == true
          ? 1
          : fast == false
          ? 2
          : 3,
    );
    if (tierCode != 0) {
      params.remove('service_tier');
      if (tierCode == 1) params['service_tier'] = 'priority';
      if (tierCode == 2) params['service_tier'] = 'normal';
    }
    if (_caBool(
      () => rust_ca.caCreateCwdExplicitDrop(
        isBool: params['cwd_explicit'] is bool,
      ),
      () => params['cwd_explicit'] is! bool,
    )) {
      params.remove('cwd_explicit');
    }
    final unsupported = [
      for (final key in params.keys)
        if (!_createKeys.contains(key)) key,
    ];
    if (_caBool(
      () => rust_ca.caCreateUnsupported(count: unsupported.length),
      () => unsupported.isNotEmpty,
    )) {
      throw CanonicalWireRefusal(
        CanonicalRefusalKind.sessionOptions,
        method,
        subject: unsupported.join(', '),
      );
    }
    // 'desktop' is the legacy surface hint; the canonical graphical-chat
    // surface is 'gui'.
    if (_caBool(
      () => rust_ca.caCreateSourceGui(
        knownSource: _canonicalSources.contains(params['source']),
      ),
      () => !_canonicalSources.contains(params['source']),
    )) {
      params['source'] = 'gui';
    }
    return params;
  }

  Map<String, dynamic> _promptResponse(
    String method,
    Map<String, dynamic> params,
  ) {
    final approval = method == 'approval.respond';
    final named = params['prompt_id'] ?? params['request_id'];
    final requested = params['session_id'];
    _Prompt? prompt;
    String? id;
    try {
      // Flag-only selection plan: id/session/kind equality and
      // generations stay Dart, guarded; [0] is the stale refusal.
      final entries = _prompts.entries.toList();
      final namedBranch = named is String && named.isNotEmpty;
      final requestedIsString = requested is String;
      final wantKind = approval ? 'approval' : 'clarify';
      final namedMatch = [
        for (final entry in entries) namedBranch && entry.key == named,
      ];
      final sessionMatch = [
        for (final entry in entries)
          !namedBranch &&
              requestedIsString &&
              entry.value.sessionId == requested,
      ];
      final kindMatch = [
        for (var i = 0; i < entries.length; i++)
          (namedMatch[i] || sessionMatch[i]) &&
              entries[i].value.kind == wantKind,
      ];
      final requestedMatch = [
        for (var i = 0; i < entries.length; i++)
          namedMatch[i] &&
              requestedIsString &&
              entries[i].value.sessionId == requested,
      ];
      final plan = rust_canonical.cnPromptResponsePlan(
        namedBranch: namedBranch,
        requestedIsString: requestedIsString,
        namedMatch: namedMatch,
        sessionMatch: sessionMatch,
        kindMatch: kindMatch,
        requestedMatch: requestedMatch,
      );
      if (plan.length == 1 && plan.single == 0) {
        throw CanonicalWireRefusal(CanonicalRefusalKind.promptStale, method);
      }
      if (plan.length == 2 &&
          plan.first == 1 &&
          plan[1] >= 0 &&
          plan[1] < entries.length &&
          kindMatch[plan[1]]) {
        id = entries[plan[1]].key;
        prompt = entries[plan[1]].value;
      }
    } on CanonicalWireRefusal {
      rethrow;
    } catch (_) {
      _noteRustCanonicalFailure();
    }
    if (prompt != null) {
      // Rust plan already selected this prompt.
    } else if (named is String && named.isNotEmpty) {
      id = named;
      prompt = _prompts[named];
    } else if (requested is String) {
      // The legacy call names only the session: its one open prompt.
      final open = [
        for (final entry in _prompts.entries)
          if (entry.value.sessionId == requested &&
              entry.value.kind == (approval ? 'approval' : 'clarify'))
            entry,
      ];
      if (open.length == 1) {
        id = open.single.key;
        prompt = open.single.value;
      }
    }
    // Flags guarded in the original short-circuit order;
    // generationFor runs at its original point, ids stay Dart.
    final staleHasPrompt = prompt != null;
    final staleHasId = staleHasPrompt && id != null;
    final staleKindMatches =
        staleHasId && prompt.kind == (approval ? 'approval' : 'clarify');
    final staleRequestedString = staleKindMatches && requested is String;
    final staleSessionMatches =
        staleRequestedString && requested == prompt.sessionId;
    final staleGenerationMatches =
        staleKindMatches &&
        !(staleRequestedString && !staleSessionMatches) &&
        prompt.generation == generationFor(prompt.sessionId);
    if (_caBool(
      () => rust_ca.caPromptResponseStale(
        hasPrompt: staleHasPrompt,
        hasId: staleHasId,
        kindMatches: staleKindMatches,
        requestedString: staleRequestedString,
        sessionMatches: staleSessionMatches,
        generationMatches: staleGenerationMatches,
      ),
      () =>
          prompt == null ||
          id == null ||
          prompt.kind != (approval ? 'approval' : 'clarify') ||
          (requested is String && requested != prompt.sessionId) ||
          prompt.generation != generationFor(prompt.sessionId),
    )) {
      throw CanonicalWireRefusal(CanonicalRefusalKind.promptStale, method);
    }
    final field = approval ? 'choice' : 'answer';
    final value = params[field];
    return {
      'session_id': prompt!.sessionId,
      'execution_generation': prompt.generation,
      'prompt_id': id,
      field:
          _caCode(
                () => rust_ca.caPromptValueCode(
                  approval: approval,
                  valueString: !approval && value is String,
                ),
                () => approval || value is String ? 0 : 1,
              ) ==
              0
          ? value
          : jsonEncode(value ?? ''),
      if (approval && params['profile'] != null) 'profile': params['profile'],
    };
  }

  static final _relayHandle = RegExp(r'^[a-zA-Z0-9][a-zA-Z0-9_-]{0,63}$');
  static final _relaySenderStamp = RegExp(
    r'^(Message from 🤖 [\s\S]+? \(@)[A-Za-z0-9_-]+(\): )',
    unicode: true,
  );

  // The canonical `bot_relay.deliver` is a closed key set without the legacy
  // `from_*` sender fields: a bot author keyed by the sender's connection,
  // and the message's `(@handle)` stamp qualified with that connection.
  static Map<String, dynamic> _botDelivery(Map<String, dynamic> params) {
    try {
      // Flag-only shape code: sender text, trim and regex stay Dart.
      final hasFrom = params.keys.any((key) => key.startsWith('from_'));
      final profile = hasFrom
          ? (params['from_profile']?.toString() ?? '').trim()
          : '';
      final handle = profile.isNotEmpty
          ? (params['from_handle']?.toString() ?? '').trim().replaceFirst(
              RegExp('^@'),
              '',
            )
          : '';
      final connection = profile.isNotEmpty
          ? (params['from_connection']?.toString() ?? '').trim()
          : '';
      final code = rust_canonical.cnBotDeliveryCode(
        hasFromPrefix: hasFrom,
        profileNonempty: profile.isNotEmpty,
        handleRelayOk: profile.isNotEmpty && _relayHandle.hasMatch(handle),
        connectionRelayOk:
            profile.isNotEmpty && _relayHandle.hasMatch(connection),
        messageIsString: profile.isNotEmpty && params['message'] is String,
      );
      if (const {0, 1, 3, 7}.contains(code) &&
          (code == 0) == !hasFrom &&
          (code & 2 != 0) == profile.isNotEmpty) {
        return _botDeliveryDart(params);
      }
    } catch (_) {
      _noteRustCanonicalFailure();
    }
    return _botDeliveryDart(params);
  }

  static Map<String, dynamic> _botDeliveryDart(Map<String, dynamic> params) {
    // Route 0 no sender fields, 1 empty profile, 2 stamp the
    // author; sender text, trim and regex stay Dart.
    final hasFrom = params.keys.any((key) => key.startsWith('from_'));
    final profile = hasFrom
        ? (params['from_profile']?.toString() ?? '').trim()
        : '';
    final route = _caCode(
      () => rust_ca.caBotDeliveryRoute(
        hasFrom: hasFrom,
        profileEmpty: hasFrom && profile.isEmpty,
      ),
      () => !hasFrom
          ? 0
          : profile.isEmpty
          ? 1
          : 2,
    );
    if (route == 0) return params;
    final rest = {
      for (final entry in params.entries)
        if (!const {
          'from_profile',
          'from_handle',
          'from_connection',
        }.contains(entry.key))
          entry.key: entry.value,
    };
    final connection = (params['from_connection']?.toString() ?? '').trim();
    final handle = (params['from_handle']?.toString() ?? '')
        .trim()
        .replaceFirst(RegExp('^@'), '');
    if (route == 1) return rest;
    final message = rest['message'];
    return {
      ...rest,
      if (_caBool(
        () => rust_ca.caBotStamp(
          messageString: message is String,
          handleOk: message is String && _relayHandle.hasMatch(handle),
          connectionOk:
              message is String &&
              _relayHandle.hasMatch(handle) &&
              _relayHandle.hasMatch(connection),
        ),
        () =>
            message is String &&
            _relayHandle.hasMatch(handle) &&
            _relayHandle.hasMatch(connection),
      ))
        'message': (message as String).replaceFirstMapped(
          _relaySenderStamp,
          (match) => '${match[1]}$handle@$connection${match[2]}',
        ),
      'author': {
        'id': connection.isEmpty ? 'bot:$profile' : 'bot:$connection/$profile',
        'name': handle.isEmpty ? profile : handle,
        'is_bot': true,
      },
    };
  }

  // Forget stays Dart: request_id equality (null == null, numeric,
  // identity for collections) is Dart semantics with no Rust decision.
  void _forget(Map<String, dynamic> wire) {
    if (_mutations.isEmpty) return;
    _mutations.removeWhere(
      (_, mutation) => mutation['request_id'] == wire['request_id'],
    );
  }

  // Settling stays Dart: the held confirmation tokens never cross to Rust.
  void _settleConfirmation(Map<String, dynamic> wire) {
    final payload = wire['payload'];
    if (wire['operation'] != 'model' ||
        payload is! Map ||
        payload['confirm'] is! String) {
      return;
    }
    final key = _confirmationKey(
      _owner(wire['session_id'], wire['profile']),
      Map<String, dynamic>.from(payload),
    );
    if (_modelConfirmations[key]?.token == payload['confirm']) {
      _modelConfirmations.remove(key);
    }
  }

  // An acknowledged edit at revision R settles every older retained
  // value-setting request of the same owner; branch/compress stay retained
  // (a new request id there would run a second time).
  void _retireSuperseded(String owner, int revision) {
    if (_mutations.isNotEmpty) {
      try {
        // Flag-only index plan: owner/operation equality stays Dart,
        // guarded in the original && order; validated before removal.
        final entries = _mutations.entries.toList();
        const values = {'rename', 'archive', 'model', 'reasoning', 'workspace'};
        final sameOwner = <bool>[];
        final valueOp = <bool>[];
        final expected = <int>[];
        for (final entry in entries) {
          final parts = jsonDecode(entry.key) as List;
          final same = parts[0] == owner;
          final value = same && values.contains(parts[1]);
          sameOwner.add(same);
          valueOp.add(value);
          expected.add(value ? entry.value['expected_revision'] as int : 0);
        }
        final plan = rust_canonical.cnRetireSupersededPlan(
          sameOwner: sameOwner,
          valueOp: valueOp,
          expectedRevisions: Int64List.fromList(expected),
          revision: revision,
        );
        final indices = _cnIndices(plan, entries.length);
        if (indices != null &&
            indices.every((i) => valueOp[i] && expected[i] < revision)) {
          for (final i in indices) {
            _mutations.remove(entries[i].key);
          }
          return;
        }
      } catch (_) {
        _noteRustCanonicalFailure();
      }
    }
    const values = {'rename', 'archive', 'model', 'reasoning', 'workspace'};
    _mutations.removeWhere((key, mutation) {
      final parts = jsonDecode(key) as List;
      // The expected-revision cast stays guarded behind the
      // owner and operation checks, as in the original.
      final sameOwner = parts[0] == owner;
      final opValue = sameOwner && values.contains(parts[1]);
      return _caBool(
        () => rust_ca.caRetireSuperseded(
          sameOwner: sameOwner,
          opValue: opValue,
          expected: opValue ? mutation['expected_revision'] as int : 0,
          revision: revision,
        ),
        () =>
            parts[0] == owner &&
            values.contains(parts[1]) &&
            (mutation['expected_revision'] as int) < revision,
      );
    });
  }

  /// The owner's error for [request]: a typed refusal settles a retained
  /// edit; a fence refusal also names the fences the next attempt presents.
  void noteFailure(CanonicalRequest request, Object? error) {
    if (error is! Map) return;
    final owner = _owner(
      request.params['session_id'],
      request.params['profile'],
    );
    try {
      // Flag-only: operation/reason text and the error payload stay
      // Dart, guarded in the Dart original's short-circuit order.
      final hasOperation = request.operation != null;
      final data = hasOperation ? error['data'] : null;
      final reasonIsString = data is Map && data['reason'] is String;
      final revisionValue = reasonIsString ? data['revision'] : null;
      final revisionIsInt = revisionValue is int;
      final current = revisionIsInt ? _revisions[owner] : null;
      final code = rust_canonical.cnFailureCode(
        hasOperation: hasOperation,
        reasonIsString: reasonIsString,
        revisionIsInt: revisionIsInt,
        hasCurrent: current != null,
        currentRevision: current ?? 0,
        revision: revisionIsInt ? revisionValue : 0,
      );
      if (code == 0 && !reasonIsString) return;
      if ((code == 1 || code == 2) &&
          reasonIsString &&
          (code == 1 || revisionIsInt)) {
        _settleConfirmation(request.params);
        _forget(request.params);
        if (code == 2) _revisions[owner] = revisionValue as int;
        return;
      }
    } catch (_) {
      _noteRustCanonicalFailure();
    }
    final data = error['data'];
    final reason = data is Map ? data['reason'] : null;
    if (!_caBool(
      () => rust_ca.caFailureApply(
        opPresent: request.operation != null,
        reasonString: request.operation != null && reason is String,
      ),
      () => request.operation != null && reason is String,
    )) {
      return; // transport: the outcome is unknown
    }
    _settleConfirmation(request.params);
    _forget(request.params);
    final revision = data is Map ? data['revision'] : null;
    // The revision fence rises strictly, never sideways.
    if (_caBool(
      () => rust_ca.caFailureRevisionApply(
        revisionInt: revision is int,
        hasCurrent: revision is int && _revisions[owner] != null,
        current: revision is int ? (_revisions[owner] ?? 0) : 0,
        revision: revision is int ? revision : 0,
      ),
      () => revision is int && revision > (_revisions[owner] ?? -1),
    )) {
      _revisions[owner] = revision as int;
    }
  }

  /// Whether a fence refusal of [request] may be sent once more at the
  /// fences the owner named: re-applying a value pick is harmless.
  bool retryableFence(CanonicalRequest request, Object? error) {
    if (error is! Map) return false;
    try {
      // Flag-only: operation/data/revision/reason equality stays Dart,
      // guarded in the Dart original's short-circuit order.
      final opIsValuePick = const {
        'model',
        'reasoning',
      }.contains(request.operation);
      final data = opIsValuePick ? error['data'] : null;
      final revisionIsInt = data is Map && data['revision'] is int;
      final code = rust_canonical.cnRetryableFenceCode(
        opIsValuePick: opIsValuePick,
        dataIsMap: data is Map,
        revisionIsInt: revisionIsInt,
        reasonMatches:
            revisionIsInt &&
            (data['reason'] == 'revision_conflict' ||
                data['reason'] == 'stale_generation'),
      );
      if (code == 0 || code == 1) return code == 1;
    } catch (_) {
      _noteRustCanonicalFailure();
    }
    final data = error['data'];
    final opValuePick = const {
      'model',
      'reasoning',
    }.contains(request.operation);
    final dataMap = opValuePick && data is Map;
    final revisionInt = dataMap && data['revision'] is int;
    return _caBool(
      () => rust_ca.caRetryableFence(
        opValuePick: opValuePick,
        dataMap: dataMap,
        revisionInt: revisionInt,
        reasonKnown:
            revisionInt &&
            (data['reason'] == 'revision_conflict' ||
                data['reason'] == 'stale_generation'),
      ),
      () =>
          const {'model', 'reasoning'}.contains(request.operation) &&
          data is Map &&
          data['revision'] is int &&
          (data['reason'] == 'revision_conflict' ||
              data['reason'] == 'stale_generation'),
    );
  }

  /// Sends [method] through the guard over [wire] and returns the JSON-RPC
  /// reply in the shape the producer's own method answers with.
  ///
  /// [wire] writes one frame and returns its reply (`own` is false for a
  /// read the guard adds itself). A request with no canonical form is not
  /// sent: the reply is a [canonicalRefusalCode] error. A fenced edit whose
  /// revision or generation is unknown first reads the session
  /// (`session.resume`, no transcript). A value pick refused on a stale
  /// fence is presented once more at the fences the owner named.
  Future<Map<String, dynamic>> run(
    String method,
    Map<String, dynamic> params, {
    required Future<Map<String, dynamic>> Function(
      String method,
      Map<String, dynamic> params, {
      required bool own,
    })
    wire,
    required void Function(String sessionId, Object? generation) noteGeneration,
    bool Function()? current,
    AppLocalizations? strings,
  }) async {
    bool live() => current?.call() ?? true;
    void adoptGeneration(Object? value) {
      if (value is! Map) return;
      final sessionId = value['session_id'];
      if (sessionId is String) {
        noteGeneration(sessionId, value['execution_generation']);
      }
    }

    void failed(CanonicalRequest request, Object? error) {
      noteFailure(request, error);
      final data = error is Map ? error['data'] : null;
      final sessionId = request.params['session_id'];
      if (data is Map && sessionId is String) {
        noteGeneration(sessionId, data['execution_generation']);
      }
    }

    CanonicalRequest request;
    try {
      try {
        request = prepare(method, params);
      } on CanonicalFencesNeeded catch (needed) {
        final resume = prepare('session.resume', {
          'session_id': needed.sessionId,
          'omit_messages': true,
          'defer_history': true,
          if (params['profile'] != null) 'profile': params['profile'],
        });
        final reply = await wire(resume.method, resume.params, own: false);
        // live() is evaluated here, after the await, guarded
        // behind the error check as in the original.
        if (_caBool(
          () => rust_ca.caRunAdopt(
            errorPresent: reply['error'] != null,
            live: reply['error'] == null && live(),
          ),
          () => reply['error'] == null && live(),
        )) {
          adoptGeneration(reply['result']);
          adaptResult(resume, reply['result']);
        }
        try {
          request = prepare(method, params);
        } on CanonicalFencesNeeded catch (still) {
          throw still.refusal;
        }
      }
    } on CanonicalWireRefusal catch (refusal) {
      // Nothing was sent: a definite refusal, in the reply shape every
      // caller already reads.
      return {'jsonrpc': '2.0', 'error': refusal.toError(strings)};
    }
    var reply = await wire(request.method, request.params, own: true);
    // live() and retryableFence stay guarded behind the error
    // check, evaluated after the await at the original point.
    if (_caBool(
      () {
        final errorPresent = reply['error'] != null;
        final liveNow = errorPresent && live();
        return rust_ca.caRunRetry(
          errorPresent: errorPresent,
          live: liveNow,
          retryable: liveNow && retryableFence(request, reply['error']),
        );
      },
      () =>
          reply['error'] != null &&
          live() &&
          retryableFence(request, reply['error']),
    )) {
      failed(request, reply['error']);
      try {
        request = prepare(method, params);
      } on Object {
        return reply;
      }
      reply = await wire(request.method, request.params, own: false);
    }
    if (!live()) return reply;
    final error = reply['error'];
    if (_caBool(
      () => rust_ca.caRunFailed(errorPresent: error != null),
      () => error != null,
    )) {
      failed(request, error);
      return reply;
    }
    final result = reply['result'];
    adoptGeneration(result);
    final adapted = adaptResult(request, result);
    return _caCode(
              () => rust_ca.caRunAdaptedReply(
                identical: identical(adapted, result),
              ),
              () => identical(adapted, result) ? 0 : 1,
            ) ==
            0
        ? reply
        : {...reply, 'result': adapted};
  }

  /// The owner's result for [request], in the shape the producer's own
  /// method answered with on a legacy gateway.
  Object? adaptResult(CanonicalRequest request, Object? value) {
    if (_caCode(
          () => rust_ca.caValueRoute(isMap: value is Map),
          () => value is Map ? 0 : 1,
        ) !=
        0) {
      return value;
    }
    final result = Map<String, dynamic>.from(value as Map);
    final sessionId = result['session_id'];
    final revision = result['revision'];
    final profile = request.params['profile'];
    final mutation = request.operation != null;
    // An exact-retry receipt replays its original revision; the plan is
    // flag/count only and Dart keeps writing its own map.
    final owner = sessionId is String ? _owner(sessionId, profile) : null;
    final current = owner == null ? null : _revisions[owner];
    if (_caBool(
      () => rust_ca.caRevisionApply(
        sessionString: sessionId is String,
        revisionInt: revision is int,
        mutation: mutation,
        hasCurrent: current != null,
        current: current ?? 0,
        revision: revision is int ? revision : 0,
      ),
      () =>
          sessionId is String &&
          revision is int &&
          (!mutation || revision >= (current ?? -1)),
    )) {
      _revisions[owner!] = revision as int;
    }
    final route = _caCode(
      () => rust_ca.caAdaptRoute(
        mutation: mutation,
        snapshot:
            request.method == 'session.resume' ||
            request.method == 'session.create',
        clarify:
            request.sourceMethod == 'clarify.lock' &&
            request.method == 'clarify.respond',
      ),
      () => mutation
          ? 0
          : (request.method == 'session.resume' ||
                request.method == 'session.create')
          ? 1
          : (request.sourceMethod == 'clarify.lock' &&
                request.method == 'clarify.respond')
          ? 2
          : 3,
    );
    if (route == 0) {
      _receiptSideEffects(request, result);
      return _receiptShapeDart(request, result);
    }
    if (route == 1) {
      final prompts = _adoptSnapshotPrompts(result);
      if (_caBool(
        () => rust_ca.caSnapshotReturn(promptsEmpty: prompts.isEmpty),
        () => prompts.isEmpty,
      )) {
        return result;
      }
      final open = result['open_requests'];
      return {
        ...result,
        'open_requests': [
          ...(_caCode(
                    () => rust_ca.caOpenRequestsCode(isList: open is List),
                    () => open is List ? 0 : 1,
                  ) ==
                  0
              ? open as List
              : const []),
          ...prompts,
        ],
      };
    }
    if (route == 2) {
      // The one question of a projected prompt is now answered.
      return {...result, 'status': 'ok', 'remaining': const <String>[]};
    }
    return result;
  }

  /// Receipt bookkeeping that stays Dart: forget the retained edit, settle
  /// its confirmation, retire superseded edits, keep a confirmation token.
  void _receiptSideEffects(
    CanonicalRequest request,
    Map<String, dynamic> value,
  ) {
    final wire = request.params;
    _forget(wire);
    _settleConfirmation(wire);
    final revision = value['revision'];
    if (_caBool(
      () => rust_ca.caReceiptRetire(revisionInt: revision is int),
      () => revision is int,
    )) {
      _retireSuperseded(
        _owner(wire['session_id'], wire['profile']),
        revision as int,
      );
    }
    if (_caBool(
      () => rust_ca.caConfirmationKeep(
        opModel: request.operation == 'model',
        statusConfirmation: value['status'] == 'confirmation_required',
        confirmString: value['confirm'] is String,
      ),
      () =>
          request.operation == 'model' &&
          value['status'] == 'confirmation_required' &&
          value['confirm'] is String,
    )) {
      // Nothing was written: keep the owner's token for the confirmed resend.
      _modelConfirmations[_confirmationKey(
        _owner(wire['session_id'], wire['profile']),
        Map<String, dynamic>.from(wire['payload'] as Map),
      )] = (
        token: value['confirm'] as String,
        sent: false,
      );
    }
  }

  Map<String, dynamic> _receiptShapeDart(
    CanonicalRequest request,
    Map<String, dynamic> value,
  ) {
    final wire = request.params;
    final shape = _caCode(
      () => rust_ca.caReceiptShapeCode(
        opModel: request.operation == 'model',
        statusConfirmation: value['status'] == 'confirmation_required',
        confirmString: value['confirm'] is String,
        opBranch: request.operation == 'branch',
        statusDeferred: value['status'] == 'deferred',
        opReasoning: request.operation == 'reasoning',
      ),
      () =>
          request.operation == 'model' &&
              value['status'] == 'confirmation_required' &&
              value['confirm'] is String
          ? 0
          : request.operation == 'branch'
          ? 1
          : request.operation == 'model' && value['status'] == 'deferred'
          ? 2
          : request.operation == 'reasoning'
          ? 3
          : 4,
    );
    if (shape == 0) {
      return {...value, 'confirm_required': true};
    }
    if (shape == 1) {
      return {
        ...value,
        'session_id': value['branched_session_id'],
        'stored_session_id': value['branched_session_id'],
        'parent_session_id': wire['session_id'],
        'message_count': value['copied_messages'],
      };
    }
    if (shape == 2) {
      return {...value, 'ok': true, 'deferred': true};
    }
    if (shape == 3) {
      return {...value, 'ok': true, 'value': value['effort']};
    }
    return {...value, 'ok': true};
  }
}
