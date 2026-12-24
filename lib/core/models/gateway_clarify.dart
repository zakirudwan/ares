import '../../src/rust/api/clarify.dart' as rust_clarify;

/// Rust plan disagreed with the exact Dart twin or native call failed.
final class GatewayClarifyPlanError extends StateError {
  GatewayClarifyPlanError(super.message);
}

T _gcPlan<T>(T Function() call) {
  try {
    return call();
  } on GatewayClarifyPlanError {
    rethrow;
  } catch (_) {
    throw GatewayClarifyPlanError('clarify plan failed');
  }
}

bool _gcNonAscii(String value) => value.codeUnits.any((unit) => unit >= 128);

/// Tier 10 (integrate24) F1/F2, classic twin of the nextgen
/// judge: a present non-string qid/question only stringifies
/// into a prompt nobody sent, and a present non-bool
/// multi_select was silently read as single-select, changing
/// how many answers the user may pick. Decline both.
void _gcDeclineSpoof(Map<dynamic, dynamic> data) {
  for (final field in const ['qid', 'question']) {
    if (data[field] != null && data[field] is! String) {
      throw GatewayClarifyPlanError('clarify field not string: $field');
    }
  }
  // Tier 11 (integrate25) F3: multi_select null declines too,
  // matching the classic approval flags (containsKey). Divergence
  // noted: the nextgen judge still treats null as absent.
  if (data.containsKey('multi_select') && data['multi_select'] is! bool) {
    throw GatewayClarifyPlanError('clarify multi_select not bool');
  }
  // Tier 11 F3 shape: present non-List choices declines instead
  // of silently becoming no choices (free-text only).
  final choices = data['choices'];
  if (choices != null && choices is! List) {
    throw GatewayClarifyPlanError('clarify choices not a list');
  }
  // Non-string entries keep Desktop-parity normalisation
  // (dropped in _normalizeChoices, official-shape test).
}

bool _gcLoneSurrogate(String value) {
  final units = value.codeUnits;
  for (var i = 0; i < units.length; i++) {
    final unit = units[i];
    if (unit >= 0xD800 && unit <= 0xDBFF) {
      if (i + 1 >= units.length ||
          units[i + 1] < 0xDC00 ||
          units[i + 1] > 0xDFFF) {
        return true;
      }
      i++;
    } else if (unit >= 0xDC00 && unit <= 0xDFFF) {
      return true;
    }
  }
  return false;
}

/// A request-ID keyed clarification prompt emitted by Hermes.
///
/// Stock Hermes gateways emit clarification prompts in three wire shapes:
///
/// * Flat (single question, legacy):
///   `{"request_id": ..., "question": ..., "choices": [...], "multi_select": ...}`
/// * Batch (current Hermes agent builds, even for a single question):
///   `{"request_id": ..., "questions": [{"qid": ..., "question": ..., "choices": [...], "multi_select": ...}]}`
/// * Canonical (session-authority gateway publishing one prompt per event):
///   `{"prompt_id": ..., "execution_generation": ..., "question": ..., "choices": [...], "multi_select": ...}`
///
/// Batch responses must echo the per-question `qid` back as `question_id` so
/// the gateway can lock each answer independently.
class GatewayClarifyRequest {
  final String requestId;

  /// The per-question id inside a batch `questions[]` payload. Null for the
  /// flat single-question shape.
  final String? questionId;
  final String question;
  final List<String> choices;
  final bool multiSelect;

  const GatewayClarifyRequest({
    required this.requestId,
    required this.question,
    required this.choices,
    required this.multiSelect,
    this.questionId,
  });

  bool get hasChoices => choices.isNotEmpty;

  /// Parses a `clarify.request` event payload into zero or more prompts.
  ///
  /// Batch payloads expand to one prompt per question (each carrying its own
  /// `questionId`); flat payloads expand to a single prompt with no
  /// `questionId`. Questions missing a usable `qid` in a batch are dropped,
  /// since the gateway cannot correlate an answer without one.
  /// Resolves the gateway-side request identity: canonical events carry
  /// `prompt_id`, legacy `clarify` events carry `request_id` (an `id` fallback
  /// covers session-authority replay payloads).
  static String canonicalRequestId(Map<String, dynamic> data) {
    // Tier 10 (integrate24) F1: a present non-string identity
    // only stringifies into a request id nobody sent; decline
    // instead of answering under a spoofed identity.
    for (final field in const ['prompt_id', 'request_id', 'id']) {
      if (data[field] != null && data[field] is! String) {
        throw GatewayClarifyPlanError('clarify identity not string: $field');
      }
    }
    final prompt = data['prompt_id']?.toString() ?? '';
    final request = data['request_id']?.toString() ?? '';
    final id = data['id']?.toString() ?? '';
    final want = prompt.trim().isNotEmpty
        ? prompt.trim()
        : request.trim().isNotEmpty
        ? request.trim()
        : id.trim();
    if ([prompt, request, id].any(_gcLoneSurrogate)) return want;
    final plan = _gcPlan(
      () => rust_clarify.clarifyRequestIdPlan(
        prompt: prompt,
        request: request,
        id: id,
      ),
    );
    if (plan == null) {
      if (![prompt, request, id].any(_gcNonAscii)) {
        throw GatewayClarifyPlanError('request id decline w/o trigger');
      }
      return want;
    }
    if (plan != want) {
      throw GatewayClarifyPlanError('request id plan mismatch');
    }
    return plan;
  }

  static List<GatewayClarifyRequest> fromEventDataList(
    Map<String, dynamic> data,
  ) {
    final requestId = canonicalRequestId(data);
    if (requestId.isEmpty) return const [];

    final rawQuestions = data['questions'];
    // Tier 11 F3 shape: present non-List questions declines
    // instead of falling back to the flat shape, and a non-Map
    // entry declines instead of being silently dropped.
    if (rawQuestions != null && rawQuestions is! List) {
      throw GatewayClarifyPlanError('clarify questions not a list');
    }
    if (rawQuestions is List) {
      final requests = <GatewayClarifyRequest>[];
      for (final rawQuestion in rawQuestions) {
        if (rawQuestion is! Map) {
          throw GatewayClarifyPlanError('clarify question not a map');
        }
        // Tier 10 F1/F2: spoofed qid/question and a present
        // non-bool multi_select decline (see flat shape below).
        _gcDeclineSpoof(rawQuestion);
        final qid = rawQuestion['qid']?.toString().trim() ?? '';
        if (qid.isEmpty) continue;
        final choices = _normalizeChoices(rawQuestion['choices']);
        requests.add(
          GatewayClarifyRequest(
            requestId: requestId,
            questionId: qid,
            question: _normalizeQuestion(rawQuestion['question']?.toString()),
            choices: choices,
            multiSelect:
                rawQuestion['multi_select'] == true && choices.isNotEmpty,
          ),
        );
      }
      return requests;
    }

    final flat = fromEventData(data);
    return flat == null ? const [] : [flat];
  }

  /// Parses the legacy flat single-question payload.
  static GatewayClarifyRequest? fromEventData(Map<String, dynamic> data) {
    _gcDeclineSpoof(data);
    final requestId = canonicalRequestId(data);
    if (requestId.isEmpty) return null;

    final choices = _normalizeChoices(data['choices']);
    final question = _normalizeQuestion(data['question']?.toString());

    return GatewayClarifyRequest(
      requestId: requestId,
      question: question.isEmpty
          ? 'Hermes needs more information to continue.'
          : question,
      choices: choices,
      multiSelect: data['multi_select'] == true && choices.isNotEmpty,
    );
  }

  static List<String> _normalizeChoices(Object? rawChoices) {
    if (rawChoices is! List) return const <String>[];
    final strings = rawChoices.whereType<String>().toList(growable: false);
    final wantIndices = [
      for (var i = 0; i < strings.length; i++)
        if (strings[i].trim().isNotEmpty &&
            strings[i].length <= 200 &&
            !strings[i].contains('\n') &&
            !strings[i].contains('\r'))
          i,
    ];
    final want = [for (final i in wantIndices) strings[i]];
    if (strings.any(_gcLoneSurrogate)) return want;
    final plan = _gcPlan(
      () => rust_clarify.clarifyChoicesPlan(choices: strings),
    );
    if (plan.length == 1 && plan.first == -1) {
      if (!strings.any(_gcNonAscii)) {
        throw GatewayClarifyPlanError('choices decline w/o trigger');
      }
      return want;
    }
    if (plan.length != wantIndices.length ||
        !List.generate(
          plan.length,
          (i) => plan[i] == wantIndices[i],
        ).every((ok) => ok)) {
      throw GatewayClarifyPlanError('choices plan mismatch');
    }
    return want;
  }

  static String _normalizeQuestion(String? rawQuestion) =>
      rawQuestion?.trim() ?? '';

  /// Identity key for queue de-duplication: two prompts are the same prompt
  /// only when both the gateway request id and the per-question id agree.
  String get identityKey {
    final want = questionId == null ? requestId : '$requestId::$questionId';
    if (_gcLoneSurrogate(requestId) || _gcLoneSurrogate(questionId ?? '')) {
      return want;
    }
    final plan = _gcPlan(
      () => rust_clarify.clarifyIdentityKeyPlan(
        request: requestId,
        question: questionId ?? '',
        hasQuestion: questionId != null,
      ),
    );
    if (plan == null) {
      if (!_gcNonAscii(requestId) && !_gcNonAscii(questionId ?? '')) {
        throw GatewayClarifyPlanError('identity decline w/o trigger');
      }
      return want;
    }
    if (plan != want) {
      throw GatewayClarifyPlanError('identity plan mismatch');
    }
    return plan;
  }
}
