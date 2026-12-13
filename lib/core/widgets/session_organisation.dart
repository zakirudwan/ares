import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../models/session.dart';
import '../l10n/service_strings.dart';
import '../../src/rust/api/session_sort.dart' as rust_sort;

/// Rust-only plan failure: native throw or malformed plan. Fail-loud;
/// Dart keeps only the documented sort decline (ragged, non-finite or
/// fully tied input, where Dart sort order is the authority).
final class SessionOrganisationPlanError extends StateError {
  SessionOrganisationPlanError(super.message);
}

T _sortPlan<T>(T Function() call) {
  try {
    return call();
  } on SessionOrganisationPlanError {
    rethrow;
  } catch (err) {
    throw SessionOrganisationPlanError(
      'session organisation plan failed: $err',
    );
  }
}

enum SessionSort {
  recent,
  created,
  status,
  tokens,
  cost;

  String label(AppLocalizations l10n) => switch (this) {
    recent => l10n.release_core_session_sort_recent,
    created => l10n.release_core_session_sort_created,
    status => l10n.release_core_session_sort_status,
    tokens => l10n.release_core_session_sort_tokens,
    cost => l10n.release_core_session_sort_cost,
  };
  List<Session> apply(List<Session> rows) {
    if (this == recent) return rows;
    num? value(Session r) => switch (this) {
      created => r.startedAt,
      status => r.isActive ? 1 : 0,
      tokens => r.totalTokens,
      cost => r.costUsd,
      recent => r.lastActive,
    };
    final plan = _sortPlan(
      () => rust_sort.sessionSortPlan(
        sortCode: index,
        hasValue: [for (final r in rows) value(r) != null],
        values: [for (final r in rows) value(r)?.toDouble() ?? 0],
        lastActive: [for (final r in rows) r.lastActive],
      ),
    );
    if (plan.length == 1 && plan.first == -1) {
      // Decline: ragged, non-finite or fully tied; Dart sort decides.
      return _applyDecline(rows);
    }
    if (plan.length != rows.length) {
      throw SessionOrganisationPlanError(
        'session sort plan malformed: $plan for ${rows.length}',
      );
    }
    final seen = <int>{};
    for (final i in plan) {
      if (i < 0 || i >= rows.length || !seen.add(i)) {
        throw SessionOrganisationPlanError(
          'session sort plan not a permutation: $plan',
        );
      }
    }
    return [for (final i in plan) rows[i]];
  }

  List<Session> _applyDecline(List<Session> rows) {
    if (this == recent) {
      return rows; // Keep the browser's native recent/rank order.
    }
    num? value(Session s) => switch (this) {
      created => s.startedAt,
      status => s.isActive ? 1 : 0,
      tokens => s.totalTokens,
      cost => s.costUsd,
      recent => s.lastActive,
    };
    return [...rows]..sort((a, b) {
      final x = value(a), y = value(b);
      final result = x == null
          ? (y == null ? 0 : 1)
          : y == null
          ? -1
          : y.compareTo(x);
      return result != 0 ? result : b.lastActive.compareTo(a.lastActive);
    });
  }
}

enum SessionGroup {
  standard,
  status,
  project;

  String label(AppLocalizations l10n) => switch (this) {
    standard => l10n.release_core_session_group_standard,
    status => l10n.release_core_session_group_status,
    project => l10n.release_core_session_group_project,
  };
}

class SessionOrganisationMenu extends StatelessWidget {
  const SessionOrganisationMenu({
    required this.sort,
    required this.group,
    required this.rows,
    required this.details,
    required this.onSort,
    required this.onGroup,
    required this.onDetails,
    this.projects = false,
    super.key,
  });
  final SessionSort sort;
  final SessionGroup group;
  final bool details, projects;
  final List<Session> rows;
  final ValueChanged<SessionSort> onSort;
  final ValueChanged<SessionGroup> onGroup;
  final VoidCallback onDetails;
  @override
  Widget build(BuildContext context) => PopupMenuButton<Object>(
    tooltip:
        context.sharedL10n.release_core_session_organisation_organise_chats,
    icon: const Icon(Icons.tune),
    onSelected: (choice) {
      switch (choice) {
        case SessionSort s:
          onSort(s);
        case SessionGroup g:
          onGroup(g);
        default:
          onDetails();
      }
    },
    itemBuilder: (context) => [
      for (final s in SessionSort.values)
        CheckedPopupMenuItem(
          value: s,
          checked: sort == s,
          enabled: _sortEnabled(s, sort, rows),
          child: Text(s.label(context.sharedL10n)),
        ),
      const PopupMenuDivider(),
      for (final g in SessionGroup.values)
        if (g != SessionGroup.project || projects)
          CheckedPopupMenuItem(
            value: g,
            checked: group == g,
            child: Text(g.label(context.sharedL10n)),
          ),
      const PopupMenuDivider(),
      CheckedPopupMenuItem(
        value: 'details',
        checked: details,
        child: Text(
          context
              .sharedL10n
              .release_core_session_organisation_show_model_and_usage,
        ),
      ),
    ],
  );
}

bool _sortEnabled(SessionSort s, SessionSort current, List<Session> rows) {
  final anyValue = switch (s) {
    SessionSort.tokens => rows.any((r) => r.totalTokens != null),
    SessionSort.cost => rows.any((r) => r.costUsd != null),
    _ => true,
  };
  final code = _sortPlan(
    () => rust_sort.sessionSortEnabledCode(
      sortCode: s.index,
      isCurrent: s == current,
      anyValue: anyValue,
    ),
  );
  if (code != 0 && code != 1) {
    throw SessionOrganisationPlanError(
      'session sort enabled code invalid: $code',
    );
  }
  return code == 1;
}

String sessionDetails(Session row, [AppLocalizations? strings]) {
  final mask = _sortPlan(
    () => rust_sort.sessionDetailsMask(
      hasModel: row.model.isNotEmpty,
      hasTokens: row.totalTokens != null,
      hasCost: row.costUsd != null,
    ),
  );
  final expected =
      (row.model.isNotEmpty ? 1 : 0) |
      (row.totalTokens != null ? 2 : 0) |
      (row.costUsd != null ? 4 : 0);
  if (mask != expected) {
    throw SessionOrganisationPlanError('session details mask invalid: $mask');
  }
  return [
    if (mask & 1 != 0) row.model,
    if (mask & 2 != 0)
      (strings ?? serviceStrings).release_core_session_tokens(row.totalTokens!),
    if (mask & 4 != 0) '\$${row.costUsd!.toStringAsFixed(4)}',
  ].join(' · ');
}

Map<String, List<Session>> labelledGroups(
  Iterable<Session> rows,
  String Function(Session) label,
) {
  final list = rows.toList();
  final labels = [for (final r in list) label(r)];
  final plan = _sortPlan(() => rust_sort.sessionGroupsPlan(labels: labels));
  if (plan.isEmpty || plan.first < 0 || plan.first > list.length) {
    throw SessionOrganisationPlanError('session groups plan malformed: $plan');
  }
  var at = 1;
  final seen = <int>{};
  final groups = <String, List<Session>>{};
  for (var g = 0; g < plan.first; g++) {
    if (at >= plan.length) {
      throw SessionOrganisationPlanError(
        'session groups plan truncated: $plan',
      );
    }
    final size = plan[at++];
    if (size <= 0 || at + size > plan.length) {
      throw SessionOrganisationPlanError('session groups size invalid: $plan');
    }
    final indices = plan.sublist(at, at + size);
    at += size;
    for (final i in indices) {
      if (i < 0 || i >= list.length || !seen.add(i)) {
        throw SessionOrganisationPlanError(
          'session groups plan not a permutation: $plan',
        );
      }
      if (labels[i] != labels[indices.first]) {
        throw SessionOrganisationPlanError(
          'session groups label mismatch: $plan',
        );
      }
    }
    if (groups.containsKey(labels[indices.first])) {
      throw SessionOrganisationPlanError(
        'session groups duplicate label: $plan',
      );
    }
    groups[labels[indices.first]] = [for (final i in indices) list[i]];
  }
  if (at != plan.length || seen.length != list.length) {
    throw SessionOrganisationPlanError('session groups plan incomplete: $plan');
  }
  return groups;
}
