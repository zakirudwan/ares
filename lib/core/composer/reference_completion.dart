import '../../l10n/app_localizations.dart';
import '../../src/rust/api/reference_completion.dart' as rust_ref;
import '../l10n/service_strings.dart';

const kReferenceKinds = ['file', 'folder', 'url', 'image', 'tool', 'git'];
const kSimpleReferences = ['diff', 'staged'];

Map<String, String> _referenceMeta(AppLocalizations l) => {
  'file': l.rel_svc_misc_attach_file_reference,
  'folder': l.rel_svc_misc_attach_folder_reference,
  'url': l.rel_svc_misc_attach_url_reference,
  'image': l.rel_svc_misc_attach_image_reference,
  'tool': l.rel_svc_misc_attach_tool_reference,
  'git': l.rel_svc_misc_attach_git_context,
  'diff': l.rel_svc_misc_attach_unstaged_diff,
  'staged': l.rel_svc_misc_attach_staged_diff,
};

/// Localized descriptions for callers that previously read the starter map.
Map<String, String> get kReferenceMeta => _referenceMeta(serviceStrings);

class ReferenceSuggestion {
  const ReferenceSuggestion({
    required this.insert,
    required this.label,
    this.meta = '',
    required this.kind,
  });

  final String insert;
  final String label;
  final String meta;
  final String kind;
}

class ReferenceChip {
  const ReferenceChip({
    required this.start,
    required this.end,
    required this.raw,
    required this.kind,
    required this.value,
  });

  final int start;
  final int end;
  final String raw;
  final String kind;
  final String value;
}

/// Local starter rows. A gateway listing replaces these once it arrives;
/// an empty or failed listing does not invent paths.
List<ReferenceSuggestion> _starterSuggestionsOriginal(
  String query, {
  AppLocalizations? strings,
}) {
  final referenceMeta = _referenceMeta(strings ?? serviceStrings);
  final needle = query.toLowerCase();
  if (needle.contains(':')) return const [];
  final rows = <ReferenceSuggestion>[];
  for (final kind in kReferenceKinds) {
    if (needle.isEmpty || kind.startsWith(needle)) {
      rows.add(
        ReferenceSuggestion(
          insert: '@$kind:',
          label: '@$kind:',
          meta: referenceMeta[kind] ?? '',
          kind: kind,
        ),
      );
    }
  }
  for (final kind in kSimpleReferences) {
    if (needle.isEmpty || kind.startsWith(needle)) {
      rows.add(
        ReferenceSuggestion(
          insert: '@$kind',
          label: '@$kind',
          meta: referenceMeta[kind] ?? '',
          kind: kind,
        ),
      );
    }
  }
  return rows;
}

List<ReferenceSuggestion> parseReferenceCompletions(Object? result) {
  if (result is! Map) return const [];
  final items = result['items'];
  if (items is! List) return const [];
  final rows = <ReferenceSuggestion>[];
  for (final item in items) {
    if (item is! Map) continue;
    final text = item['text'];
    if (text is! String || text.trim().isEmpty) continue;
    final display = item['display'];
    final meta = item['meta'];
    final classified = _classifyWired(text.trim());
    rows.add(
      ReferenceSuggestion(
        insert: text.trim(),
        label: display is String && display.isNotEmpty
            ? display
            : classified.label,
        meta: meta is String ? meta : '',
        kind: classified.kind,
      ),
    );
  }
  return rows;
}

ReferenceSuggestion _classify(String text) {
  final match = RegExp(
    r'^@(file|folder|url|image|tool|git):(.*)$',
  ).firstMatch(text);
  if (match != null) {
    final kind = match.group(1)!;
    final rest = match.group(2)!;
    return ReferenceSuggestion(
      insert: text,
      label: rest.isEmpty ? '@$kind:' : _leaf(rest),
      kind: kind,
    );
  }
  return ReferenceSuggestion(insert: text, label: text, kind: 'simple');
}

String _leaf(String value) {
  final trimmed = _unquote(value);
  final parts = trimmed
      .split(RegExp(r'[\\/]'))
      .where((part) => part.isNotEmpty);
  if (parts.isEmpty) return trimmed;
  return parts.last;
}

List<ReferenceChip> _referenceChipsOriginal(String text) {
  final chips = <ReferenceChip>[];
  var index = 0;
  while (index < text.length) {
    final at = text.indexOf('@', index);
    if (at < 0) break;
    final chip = _chipAt(text, at);
    if (chip == null) {
      index = at + 1;
      continue;
    }
    chips.add(chip);
    index = chip.end;
  }
  return chips;
}

ReferenceChip? _chipAt(String text, int at) {
  final rest = text.substring(at + 1);
  for (final simple in kSimpleReferences) {
    if (!rest.startsWith(simple)) continue;
    final end = at + 1 + simple.length;
    if (end < text.length && _isTokenChar(text[end])) continue;
    return ReferenceChip(
      start: at,
      end: end,
      raw: text.substring(at, end),
      kind: simple,
      value: simple,
    );
  }
  for (final kind in kReferenceKinds) {
    final prefix = '$kind:';
    if (!rest.startsWith(prefix)) continue;
    final valueStart = at + 1 + prefix.length;
    final valueEnd = _valueEnd(text, valueStart);
    return ReferenceChip(
      start: at,
      end: valueEnd,
      raw: text.substring(at, valueEnd),
      kind: kind,
      value: _unquote(text.substring(valueStart, valueEnd)),
    );
  }
  return null;
}

bool _isTokenChar(String character) {
  final code = character.codeUnitAt(0);
  return (code >= 48 && code <= 57) ||
      (code >= 65 && code <= 90) ||
      (code >= 97 && code <= 122) ||
      character == '_';
}

int _valueEnd(String text, int start) {
  if (start >= text.length) return start;
  final quote = text[start];
  if (quote == '"' || quote == "'" || quote == '`') {
    final close = text.indexOf(quote, start + 1);
    return close < 0 ? text.length : close + 1;
  }
  var index = start;
  while (index < text.length) {
    final character = text[index];
    if (character == ' ' || character == '\n' || character == '\t') break;
    index++;
  }
  return index;
}

String _unquote(String value) {
  if (value.length >= 2) {
    final quote = value[0];
    if ((quote == '"' || quote == "'" || quote == '`') &&
        value.endsWith(quote)) {
      return value.substring(1, value.length - 1);
    }
  }
  return value;
}

String _removeChipOriginal(String text, ReferenceChip chip) {
  final next = text.replaceRange(chip.start, chip.end, '');
  return next
      .replaceAll(RegExp(r'[ \t]{2,}'), ' ')
      .replaceAll('\n\n\n', '\n\n');
}

final class ReferencePlanError extends StateError {
  ReferencePlanError(super.message);
}

T _refPlan<T>(T Function() call) {
  try {
    return call();
  } on ReferencePlanError {
    rethrow;
  } catch (e) {
    throw ReferencePlanError('reference plan native failure: $e');
  }
}

List<ReferenceSuggestion> starterSuggestions(
  String query, {
  AppLocalizations? strings,
}) {
  final plan = _refPlan(() => rust_ref.referenceStarterPlan(query: query));
  if (!(plan.length == 1 && plan.first == -1)) {
    if (plan.any((index) => index < 0 || index >= 8) ||
        plan.toSet().length != plan.length) {
      throw ReferencePlanError('reference starter plan malformed: $plan');
    }
    {
      final referenceMeta = _referenceMeta(strings ?? serviceStrings);
      const all = [...kReferenceKinds, ...kSimpleReferences];
      return [
        for (final index in plan)
          ReferenceSuggestion(
            insert: index < kReferenceKinds.length
                ? '@${all[index]}:'
                : '@${all[index]}',
            label: index < kReferenceKinds.length
                ? '@${all[index]}:'
                : '@${all[index]}',
            meta: referenceMeta[all[index]] ?? '',
            kind: all[index],
          ),
      ];
    }
  }
  return _starterSuggestionsOriginal(query, strings: strings);
}

String pathCompletionWord(String query) {
  return _refPlan(() => rust_ref.referencePathWord(query: query));
}

Map<String, dynamic> pathCompletionParams({
  required String query,
  String? sessionId,
  String? cwd,
}) {
  final plan = _refPlan(
    () => rust_ref.referenceParamsPlan(
      sessionId: sessionId ?? '',
      cwd: cwd ?? '',
    ),
  );
  if (plan.length != 2 || plan.any((flag) => flag != 0 && flag != 1)) {
    throw ReferencePlanError('reference params plan malformed: $plan');
  }
  return {
    'word': pathCompletionWord(query),
    if (plan[0] == 1) 'session_id': sessionId,
    if (plan[1] == 1) 'cwd': cwd,
  };
}

ReferenceSuggestion _classifyWired(String text) {
  final plan = _refPlan(() => rust_ref.referenceClassifyPlan(text: text));
  if (plan.length == 2) {
    return ReferenceSuggestion(insert: text, label: plan[1], kind: plan[0]);
  }
  if (!(plan.length == 1 && plan.first.isEmpty)) {
    throw ReferencePlanError('reference classify plan malformed: $plan');
  }
  return _classify(text);
}

List<ReferenceChip> referenceChips(String text) {
  final plan = _refPlan(() => rust_ref.referenceChipsPlan(text: text));
  if (!(plan.length == 1 && plan.first == -1)) {
    if (plan.length % 3 != 0) {
      throw ReferencePlanError('reference chips plan malformed: $plan');
    }
    {
      const all = [...kReferenceKinds, ...kSimpleReferences];
      final chips = <ReferenceChip>[];
      for (var i = 0; i + 2 < plan.length; i += 3) {
        final start = plan[i];
        final end = plan[i + 1];
        if (start < 0 ||
            end < start ||
            end > text.length ||
            plan[i + 2] < 0 ||
            plan[i + 2] >= all.length) {
          throw ReferencePlanError('reference chips plan malformed: $plan');
        }
        final kind = all[plan[i + 2]];
        if (plan[i + 2] < kReferenceKinds.length &&
            start + kind.length + 2 > end) {
          throw ReferencePlanError('reference chips plan malformed: $plan');
        }
        final value = plan[i + 2] >= kReferenceKinds.length
            ? kind
            : _unquote(text.substring(start + kind.length + 2, end));
        chips.add(
          ReferenceChip(
            start: start,
            end: end,
            raw: text.substring(start, end),
            kind: kind,
            value: value,
          ),
        );
      }
      return chips;
    }
  }
  return _referenceChipsOriginal(text);
}

String removeChip(String text, ReferenceChip chip) {
  final plan = _refPlan(
    () => rust_ref.referenceRemoveChipPlan(
      text: text,
      start: chip.start,
      end: chip.end,
    ),
  );
  if (plan.length == 1 && plan.first.isNotEmpty) return plan.first;
  if (plan.length == 1 && text.length == chip.end - chip.start) {
    return plan.first;
  }
  if (!(plan.length == 1 && plan.first.isEmpty)) {
    throw ReferencePlanError('reference remove chip plan malformed: $plan');
  }
  return _removeChipOriginal(text, chip);
}
