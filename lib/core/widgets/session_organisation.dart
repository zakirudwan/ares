import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../models/session.dart';
import '../l10n/service_strings.dart';
import '../../src/rust/api/session_sort.dart' as rust_sort;
import '../../src/rust/frb_generated.dart' show RustLib;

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
    try {
      num? value(Session r) => switch (this) {
        created => r.startedAt,
        status => r.isActive ? 1 : 0,
        tokens => r.totalTokens,
        cost => r.costUsd,
        recent => r.lastActive,
      };
      final plan = rust_sort.sessionSortPlan(
        sortCode: index,
        hasValue: [for (final r in rows) value(r) != null],
        values: [for (final r in rows) value(r)?.toDouble() ?? 0],
        lastActive: [for (final r in rows) r.lastActive],
      );
      if (plan.length == rows.length && (plan.isEmpty || plan.first >= 0)) {
        return [for (final i in plan) rows[i]];
      }
    } catch (_) {
      _noteRustSortFailure();
    }
    return _applyOriginal(rows);
  }

  List<Session> _applyOriginal(List<Session> rows) {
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

String _sessionDetailsOriginal(Session row, [AppLocalizations? strings]) => [
  if (row.model.isNotEmpty) row.model,
  if (row.totalTokens case final n?)
    (strings ?? serviceStrings).release_core_session_tokens(n),
  if (row.costUsd case final c?) '\$${c.toStringAsFixed(4)}',
].join(' · ');
Map<String, List<Session>> _labelledGroupsOriginal(
  Iterable<Session> rows,
  String Function(Session) label,
) {
  final groups = <String, List<Session>>{};
  for (final s in rows) {
    (groups[label(s)] ??= []).add(s);
  }
  return groups;
}

bool _rustSortInitStarted = false;

void _noteRustSortFailure() {
  if (!_rustSortInitStarted) {
    _rustSortInitStarted = true;
    RustLib.init().catchError((_) {});
  }
}

bool _sortEnabled(SessionSort s, SessionSort current, List<Session> rows) {
  final anyValue = switch (s) {
    SessionSort.tokens => rows.any((r) => r.totalTokens != null),
    SessionSort.cost => rows.any((r) => r.costUsd != null),
    _ => true,
  };
  try {
    return rust_sort.sessionSortEnabledCode(
          sortCode: s.index,
          isCurrent: s == current,
          anyValue: anyValue,
        ) ==
        1;
  } catch (_) {
    _noteRustSortFailure();
  }
  return s == current || anyValue;
}

String sessionDetails(Session row, [AppLocalizations? strings]) {
  try {
    final mask = rust_sort.sessionDetailsMask(
      hasModel: row.model.isNotEmpty,
      hasTokens: row.totalTokens != null,
      hasCost: row.costUsd != null,
    );
    return [
      if (mask & 1 != 0) row.model,
      if (mask & 2 != 0)
        (strings ?? serviceStrings).release_core_session_tokens(
          row.totalTokens!,
        ),
      if (mask & 4 != 0) '\$${row.costUsd!.toStringAsFixed(4)}',
    ].join(' · ');
  } catch (_) {
    _noteRustSortFailure();
  }
  return _sessionDetailsOriginal(row, strings);
}

Map<String, List<Session>> labelledGroups(
  Iterable<Session> rows,
  String Function(Session) label,
) {
  final list = rows.toList();
  try {
    final labels = [for (final r in list) label(r)];
    final plan = rust_sort.sessionGroupsPlan(labels: labels);
    var at = 1;
    final groups = <String, List<Session>>{};
    for (var g = 0; g < plan.first; g++) {
      final size = plan[at++];
      final members = [for (var k = 0; k < size; k++) list[plan[at++]]];
      groups[labels[plan[at - size]]] = members;
    }
    if (at == plan.length) return groups;
  } catch (_) {
    _noteRustSortFailure();
  }
  return _labelledGroupsOriginal(list, label);
}
