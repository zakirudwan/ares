/// Files a settled turn actually edited, derived from tool calls the way the
/// desktop changed-files card does. A running or failed call did not land.
library;

import 'dart:convert';

import '../../src/rust/api/changed_files.dart' as rust_changed;
import 'background_report.dart';

/// Rust plan disagreed with the exact Dart twin or native call failed.
final class TurnChangedFilesPlanError extends StateError {
  TurnChangedFilesPlanError(super.message);
}

bool _tcfLoneSurrogate(String value) {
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

T _tcfPlan<T>(T Function() call) {
  try {
    return call();
  } on TurnChangedFilesPlanError {
    rethrow;
  } catch (_) {
    throw TurnChangedFilesPlanError('changed files plan failed');
  }
}

bool _isEditTool(String name) {
  if (_tcfLoneSurrogate(name)) return turnFileEditTools.contains(name);
  final code = _tcfPlan(() => rust_changed.changedFileEditToolCode(name: name));
  final want = turnFileEditTools.contains(name) ? 1 : 0;
  if (code != want) {
    throw TurnChangedFilesPlanError('edit tool code mismatch');
  }
  return code == 1;
}

const turnFileEditTools = {'edit_file', 'patch', 'write_file'};

final class TurnChangedFile {
  const TurnChangedFile({
    required this.path,
    required this.name,
    required this.added,
    required this.removed,
  });

  final String path;
  final String name;
  final int added;
  final int removed;
}

List<TurnChangedFile> changedFilesFromToolParts(
  Iterable<
    ({String name, Object? args, Object? result, bool failed, bool running})
  >
  parts,
) {
  final byPath = <String, TurnChangedFile>{};
  for (final part in parts) {
    if (part.running || part.failed || !_isEditTool(part.name)) {
      continue;
    }
    final result = _asMap(part.result);
    final diff = _inlineDiff(result);
    if (diff == null) continue;
    final path = _editPath(_asMap(part.args), result);
    if (path == null) continue;
    final stats = _diffStats(diff);
    final existing = byPath[path];
    if (existing == null) {
      byPath[path] = TurnChangedFile(
        path: path,
        name: _basename(path),
        added: stats.$1,
        removed: stats.$2,
      );
    } else {
      byPath[path] = TurnChangedFile(
        path: path,
        name: existing.name,
        added: existing.added + stats.$1,
        removed: existing.removed + stats.$2,
      );
    }
  }
  return List.unmodifiable(byPath.values);
}

/// The latest user turn in a stored transcript, using assistant `tool_calls`
/// and the following tool-result rows.
List<TurnChangedFile> changedFilesInLatestTurn(
  List<Map<String, dynamic>> messages,
) {
  var start = -1;
  for (var i = messages.length - 1; i >= 0; i--) {
    // A model_only (true or malformed) row is not a visible turn
    // boundary, call, or result on this display surface.
    if (messages[i]['role'] == 'user' &&
        !BackgroundReport.isHiddenDisplayRow(messages[i])) {
      start = i;
      break;
    }
  }
  if (start < 0) return const [];
  final results = <String, String>{};
  for (final message in messages.skip(start + 1)) {
    if (message['role'] != 'tool' ||
        BackgroundReport.isHiddenDisplayRow(message)) {
      continue;
    }
    final id = message['tool_call_id'] ?? message['toolCallId'];
    // A present display projection is the only result
    // source, and only as a String; null/non-String is
    // skipped, never the private carrier in `content`.
    final content = message.containsKey('display_content')
        ? message['display_content']
        : message['content'];
    if (id is String && id.isNotEmpty && content is String) {
      results[id] = content;
    }
  }
  final parts =
      <
        ({String name, Object? args, Object? result, bool failed, bool running})
      >[];
  for (final message in messages.skip(start + 1)) {
    if (message['role'] != 'assistant' ||
        BackgroundReport.isHiddenDisplayRow(message)) {
      continue;
    }
    final calls = message['tool_calls'];
    if (calls is! List) {
      continue;
    }
    for (final call in calls) {
      if (call is! Map) continue;
      final function = call['function'];
      final rawName = function is Map ? function['name'] : call['name'];
      final name = rawName is String ? rawName : null;
      final args = function is Map ? function['arguments'] : call['arguments'];
      final rawId = call['id'];
      // Tier 16: only a non-empty String call id joins a result. Missing,
      // empty or non-String ids are skipped (no stringify/name fallback), so
      // a malformed id can never activate the changed-files card.
      if (rawId is! String || rawId.isEmpty) continue;
      final id = rawId;
      final output = results[id];
      final parsed = output == null ? null : _decode(output);
      final failed =
          parsed is Map &&
          (parsed['success'] == false || parsed['error'] != null);
      if (name == null) continue;
      parts.add((
        name: name,
        args: args,
        result: parsed ?? output,
        failed: failed,
        running: false,
      ));
    }
  }
  return changedFilesFromToolParts(parts);
}

Object? _decode(String text) {
  final trimmed = text.trim();
  if (!trimmed.startsWith('{') && !trimmed.startsWith('[')) return text;
  try {
    return jsonDecode(trimmed);
  } catch (_) {
    return text;
  }
}

Map<String, Object?> _asMap(Object? value) {
  if (value is Map) {
    return value.map((key, item) => MapEntry(key.toString(), item));
  }
  if (value is String) {
    final parsed = _decode(value);
    if (parsed is Map) {
      return parsed.map((key, item) => MapEntry(key.toString(), item));
    }
  }
  return const {};
}

String? _inlineDiff(Map<String, Object?> result) {
  for (final key in ['inline_diff', 'diff']) {
    final value = result[key];
    if (value is String && value.trim().isNotEmpty) return value.trim();
  }
  return null;
}

String? _editPath(Map<String, Object?> args, Map<String, Object?> result) {
  for (final source in [args, result]) {
    for (final key in ['path', 'file', 'filepath', 'resolved_path']) {
      final value = source[key];
      if (value is String &&
          value.trim().isNotEmpty &&
          !value.contains('\u0000')) {
        return value.trim();
      }
    }
  }
  return null;
}

(int, int) _diffStats(String diff) {
  var added = 0;
  var removed = 0;
  for (final line in diff.split('\n')) {
    if (line.startsWith('+') && !line.startsWith('+++')) {
      added += 1;
    } else if (line.startsWith('-') && !line.startsWith('---')) {
      removed += 1;
    }
  }
  if (_tcfLoneSurrogate(diff)) return (added, removed);
  final plan = _tcfPlan(() => rust_changed.changedFileDiffStats(diff: diff));
  if (plan.length != 2 || plan[0] != added || plan[1] != removed) {
    throw TurnChangedFilesPlanError('diff stats plan mismatch');
  }
  return (added, removed);
}

String _basename(String path) {
  final normalized = path.replaceAll(r'\', '/').trim();
  final parts = normalized.split('/').where((part) => part.isNotEmpty);
  final want = parts.isEmpty ? normalized : parts.last;
  if (_tcfLoneSurrogate(path)) return want;
  final plan = _tcfPlan(() => rust_changed.changedFileBasenamePlan(path: path));
  if (plan == null) {
    // Decline is only legitimate for non-ASCII paths (Unicode trim).
    if (path.codeUnits.every((unit) => unit < 128)) {
      throw TurnChangedFilesPlanError('basename decline without trigger');
    }
    return want;
  }
  if (plan != want) {
    throw TurnChangedFilesPlanError('basename plan mismatch');
  }
  return plan;
}
