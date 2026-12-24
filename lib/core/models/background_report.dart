import 'dart:math' as math;

import '../../src/rust/api/background_report.dart' as rust_report;
import 'cron_task_prompt.dart';

import 'legacy_background_message.dart';
import 'legacy_lcm_summary.dart';

/// Rust-only plan failure: native throw or malformed plan. Fail-loud;
/// Dart keeps only documented declines (non-ASCII preview, counts too
/// large for exact f64) and the legacy heuristics.
final class BackgroundReportPlanError extends StateError {
  BackgroundReportPlanError(super.message);
}

T _reportPlan<T>(T Function() call) {
  try {
    return call();
  } on BackgroundReportPlanError {
    rethrow;
  } catch (err) {
    throw BackgroundReportPlanError('background report plan failed: $err');
  }
}

bool _reportBool(int code) {
  if (code != 0 && code != 1) {
    throw BackgroundReportPlanError('background report code invalid: $code');
  }
  return code == 1;
}

enum BackgroundReportKind { task, process }

typedef _TaskListCandidate = ({
  String status,
  bool hasActiveTask,
  int contentLength,
});

/// Display-only background report, never a change to the model/request history.
/// Prefer server annotations; old standalone runtime notices and todo snapshots
/// need conservative compatibility matching because they lack durable metadata.
/// Quoted headers and mixed human messages are not classified by prefix alone.
class BackgroundReport {
  const BackgroundReport._({
    required this.kind,
    required this.body,
    required this.summary,
    required this.hasIssues,
  });

  final BackgroundReportKind kind;
  final String body;
  final String? summary;
  final bool hasIssues;

  /// Fail-closed privacy gate for every display surface: a row is
  /// hidden when `model_only` is true OR present non-bool non-null
  /// (malformed, e.g. the string 'true'), and likewise when
  /// `display_metadata` itself is present non-null non-Map: no
  /// legitimate row carries that shape (fixtures/producers only
  /// ever send null or a Map), so it cannot prove the row public.
  /// Absent/null metadata and absent/null/false `model_only` keep
  /// the old visible contract. Surfaces must skip such rows
  /// entirely, not merely decline to classify them as reports.
  static bool isModelOnlyHidden(Map<dynamic, dynamic> message) {
    if (!message.containsKey('display_metadata')) return false;
    final metadata = message['display_metadata'];
    if (metadata == null) return false;
    if (metadata is! Map) return true;
    final modelOnly = metadata['model_only'];
    return modelOnly == true || (modelOnly != null && modelOnly is! bool);
  }

  /// Tier 14 (integrate28) display-row gate: [isModelOnlyHidden]
  /// plus `display_kind` itself — exactly `'hidden'`, or present
  /// non-null non-String (a malformed kind cannot prove the row
  /// public, so it fails closed like malformed `model_only`).
  /// Other kinds (`compaction`, summaries, `steer`, absent/null)
  /// keep their old contract on each surface; this helper does
  /// not widen [isModelOnlyHidden] itself.
  static bool isHiddenDisplayRow(Map<dynamic, dynamic> message) {
    final kind = message['display_kind'];
    if (kind == 'hidden' || (kind != null && kind is! String)) return true;
    return isModelOnlyHidden(message);
  }

  static BackgroundReport? fromMessage(Map<String, dynamic> message) {
    final metadata = message['display_metadata'];
    final fields = metadata is Map ? metadata : const {};
    // Tier 13: malformed model_only fails closed (see
    // isModelOnlyHidden). has_issues below untouched (pinned).
    if (isModelOnlyHidden(message)) return null;
    final hidden = _reportBool(
      _reportPlan(
        () => rust_report.reportHiddenCode(
          modelOnly: fields['model_only'] == true,
          displayKind: message['display_kind'] is String
              ? message['display_kind'] as String
              : '',
        ),
      ),
    );
    if (hidden) return null;
    final kindCode = _reportPlan(
      () => rust_report.reportKindCode(
        displayKind: message['display_kind'] is String
            ? message['display_kind'] as String
            : '',
        role: message['role'] is String ? message['role'] as String : '',
      ),
    );
    var kind = switch (kindCode) {
      0 => null,
      1 => BackgroundReportKind.task,
      2 => BackgroundReportKind.process,
      _ => throw BackgroundReportPlanError(
        'background report kind code invalid: $kindCode',
      ),
    };
    // A public replacement (including null/empty) must not expose the private
    // carrier. Keep the raw row untouched and classify its public text only.
    final hasProjection = message.containsKey('display_content');
    final body = hasProjection
        ? message['display_content']
        : message['content'];
    if (body is! String || body.isEmpty) return null;
    if (kind == null) {
      // Explicit unknown/human kinds and public projections outrank heuristics.
      // A backend user-row merge can deliberately drop a notice's kind. Its
      // absorbed identity/prefix means the body is no longer standalone: an
      // open result envelope must not consume the appended human request.
      if (hasProjection ||
          _isMergedMessage(message) ||
          (message['display_kind'] != null && message['display_kind'] != '')) {
        return null;
      }
      final role = message['role'];
      // LCM alternates its synthetic summary role around the leading context
      // anchor. Neither assistant nor user means this is a conversation turn.
      if ((role == 'assistant' || role == 'agent' || role == 'user') &&
          LegacyLcmSummary.matches(body)) {
        kind = BackgroundReportKind.task;
      } else if (role != 'user') {
        return null;
      } else if (CronTaskPrompt.matches(
            body,
            sessionId: message['session_id'],
          ) ||
          _isPreservedTaskList(body) ||
          LegacyBackgroundMessage.isTask(body)) {
        kind = BackgroundReportKind.task;
      } else if (LegacyBackgroundMessage.isProcess(body)) {
        kind = BackgroundReportKind.process;
      } else {
        return null;
      }
    }

    final displayText = fields['display_text'];
    // Bound only the preview, never the original body (including whitespace,
    // literal escapes and tool-looking markup).
    final String preview;
    if (displayText is String) {
      final plan = _reportPlan(
        () => rust_report.reportPreviewPlan(displayText: displayText),
      );
      if (plan.isEmpty) {
        // Decline: non-ASCII, Dart rune/Unicode trim stays exact.
        preview = String.fromCharCodes(displayText.runes.take(240)).trim();
      } else if (plan.length == 1 &&
          plan.first ==
              String.fromCharCodes(displayText.runes.take(240)).trim()) {
        preview = plan.first;
      } else {
        throw BackgroundReportPlanError(
          'background report preview plan malformed: $plan',
        );
      }
    } else {
      preview = '';
    }
    final failed = fields['failed_count'];
    final total = fields['task_count'];
    final completed = fields['completed_count'];
    return BackgroundReport._(
      kind: kind,
      body: body,
      summary: preview.isEmpty ? null : preview,
      hasIssues: _hasIssues(fields, failed, total, completed),
    );
  }

  static bool _hasIssues(
    Map<dynamic, dynamic> fields,
    Object? failed,
    Object? total,
    Object? completed,
  ) {
    // Pre-decline on the exact ints: converting >2^53 to double first
    // would round the boundary away before Rust could decline.
    bool huge(Object? v) => v is int && v.abs() > 9007199254740992;
    if (huge(failed) || huge(total) || huge(completed)) {
      return fields['has_issues'] == true ||
          (failed is int && failed > 0) ||
          (total is int &&
              total > 0 &&
              completed is int &&
              completed >= 0 &&
              completed < total);
    }
    final code = _reportPlan(
      () => rust_report.reportHasIssuesCode(
        hasIssues: fields['has_issues'] == true,
        failed: failed is int ? failed.toDouble() : 0,
        hasFailed: failed is int,
        total: total is int ? total.toDouble() : 0,
        hasTotal: total is int,
        completed: completed is int ? completed.toDouble() : 0,
        hasCompleted: completed is int,
      ),
    );
    if (code == -1) {
      // Decline: counts too large for exact f64, Dart decides plainly.
      return fields['has_issues'] == true ||
          (failed is int && failed > 0) ||
          (total is int &&
              total > 0 &&
              completed is int &&
              completed >= 0 &&
              completed < total);
    }
    return _reportBool(code);
  }

  static bool _isMergedMessage(Map<String, dynamic> message) {
    final prefix = message['_merged_turn_prefix'];
    final first = message['absorbed_message_uids'];
    final second = message['_absorbed_message_uids'];
    return _reportBool(
      _reportPlan(
        () => rust_report.reportMergedCode(
          prefix: prefix is String ? prefix : '',
          firstListNonempty: first is List && first.isNotEmpty,
          firstString: first is String ? first : '',
          secondListNonempty: second is List && second.isNotEmpty,
          secondString: second is String ? second : '',
        ),
      ),
    );
  }

  static const _taskListHeader =
      '[Your active task list was preserved across context compression]';
  static const _skillReloadHeader =
      '[Skills pruned during compression — reload before acting on these tasks]';
  static final _taskPrefix = RegExp(
    r'^(?:  )*- \[([ >x~])\] [^\r\n]+?\. (?=\S)',
  );
  static final _skillReloadNotice = RegExp(
    '^${RegExp.escape(_skillReloadHeader)}\n'
    r'The task list above crossed the compression boundary verbatim, but '
    r'the skill instructions that governed it were pruned\. Before '
    r'executing any preserved task that depends on these skills, reload '
    r"them first: skill_view\(name='[^'\r\n]+'\)"
    r"(?:; skill_view\(name='[^'\r\n]+'\))*\. After reloading, re-check that each pending "
    r'task is still justified — findings recorded before the boundary may have invalidated it\.$',
  );

  static bool _isPreservedTaskList(String body) {
    if (!body.startsWith('$_taskListHeader\n') &&
        !body.startsWith('$_taskListHeader\r\n')) {
      return false;
    }
    // Parse a copy only. The complete original body stays available on expansion.
    final lines = body.replaceAll('\r\n', '\n').split('\n');
    final noticeIndex = lines.lastIndexOf(_skillReloadHeader);
    if (noticeIndex >= 3 &&
        lines[noticeIndex - 1].isEmpty &&
        _skillReloadNotice.hasMatch(lines.skip(noticeIndex).join('\n'))) {
      lines.removeRange(noticeIndex - 1, lines.length);
    }
    var candidates = <_TaskListCandidate>{};
    var lastLine = '';
    bool completeItem(_TaskListCandidate candidate) {
      final suffix = ' (${candidate.status})';
      return lastLine.endsWith(suffix) &&
          candidate.contentLength > suffix.length;
    }

    for (var index = 1; index < lines.length; index++) {
      final line = lines[index];
      final completed = candidates.where(completeItem).toList();
      // A checkbox-shaped line may be description text, even after a status-like
      // suffix. Keep both readings until the entire snapshot validates. Lengths
      // saturate just beyond each suffix, bounding the candidate set.
      candidates = {
        for (final candidate in candidates)
          (
            status: candidate.status,
            hasActiveTask: candidate.hasActiveTask,
            contentLength: math.min(
              candidate.contentLength + line.length + 1,
              ' (${candidate.status})'.length + 1,
            ),
          ),
      };
      final prefix = _taskPrefix.firstMatch(line);
      if (prefix != null && (index == 1 || completed.isNotEmpty)) {
        final status = switch (prefix.group(1)) {
          '>' => 'in_progress',
          ' ' => 'pending',
          'x' => 'completed',
          _ => 'cancelled',
        };
        candidates.add((
          status: status,
          hasActiveTask:
              status == 'pending' ||
              status == 'in_progress' ||
              completed.any((candidate) => candidate.hasActiveTask),
          contentLength: math.min(
            line.length - prefix.end,
            ' ($status)'.length + 1,
          ),
        ));
      }
      lastLine = line;
    }
    return candidates.any(
      (candidate) => candidate.hasActiveTask && completeItem(candidate),
    );
  }
}
