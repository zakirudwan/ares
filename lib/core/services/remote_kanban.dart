part of 'remote_workspace.dart';

/// Record-default mask from Rust (bit0 primary default, bit1 secondary);
/// the fallback mask is the verbatim Dart presence logic at the call site.
int _rk2Defaults(int kind, bool aPresent, bool bPresent, int fallbackMask) =>
    _rwPlan(
      () => rust_kb.rk2RecordDefaults(
        kind: kind,
        aPresent: aPresent,
        bPresent: bPresent,
      ),
      () => fallbackMask,
      3,
    );

const List<String> kanbanWorkflowColumns = <String>[
  'triage',
  'todo',
  'scheduled',
  'ready',
  'running',
  'blocked',
  'review',
  'done',
];

const Set<String> kanbanLockedDragColumns = <String>{
  'scheduled',
  'running',
  'review',
};

const Map<String, String> kanbanColumnLabels = <String, String>{
  'triage': 'Triage',
  'todo': 'Todo',
  'scheduled': 'Scheduled',
  'ready': 'Ready',
  'running': 'Running',
  'blocked': 'Blocked',
  'review': 'Review',
  'done': 'Done',
};

/// Manual card transitions permitted by `hermes_cli/kanban_workflow.py`
/// (Rust port in `rust/src/api/kanban.rs`, Dart switch below is fallback).
List<String> kanbanAllowedManualTargets(String status) {
  try {
    return rust_kanban.kanbanAllowedManualTargets(status: status);
  } catch (_) {
    _rustWorkspaceFallbackInit();
  }
  return _kanbanAllowedManualTargetsDart(status);
}

List<String> _kanbanAllowedManualTargetsDart(String status) => switch (status) {
  'triage' => const ['todo', 'ready'],
  'todo' => const ['triage', 'scheduled', 'ready'],
  'scheduled' => const ['triage', 'todo', 'ready'],
  'ready' => const ['triage', 'todo', 'scheduled', 'blocked', 'review', 'done'],
  'running' => const [
    'triage',
    'todo',
    'scheduled',
    'ready',
    'blocked',
    'review',
    'done',
  ],
  'blocked' => const ['triage', 'todo', 'scheduled', 'ready', 'done'],
  'review' => const ['triage', 'todo', 'ready', 'done'],
  'done' => const ['triage', 'todo', 'ready'],
  'archived' => const ['triage', 'todo', 'ready'],
  _ => const ['triage', 'todo', 'ready'],
};

class KanbanBoardMeta {
  const KanbanBoardMeta({
    required this.slug,
    required this.name,
    this.description = '',
    this.icon,
    this.color,
    this.defaultWorkdir,
    this.projectId,
    this.projectName,
    this.isCurrent = false,
    this.counts = const {},
    this.total = 0,
    this.defaultWorkspaceKind = 'scratch',
    this.archived = false,
  });

  final String slug;
  final String name;
  final String description;
  final String? icon;
  final String? color;
  final String? defaultWorkdir;
  final String? projectId;
  final String? projectName;
  final bool isCurrent;
  final Map<String, int> counts;
  final int total;
  final String defaultWorkspaceKind;
  final bool archived;

  int get activeWorkCount =>
      _kbCount(
        () => rust_kb.rkActiveCount(
          running: counts['running'] ?? 0,
          ready: counts['ready'] ?? 0,
        ),
      ) ??
      (counts['running'] ?? 0) + (counts['ready'] ?? 0);

  factory KanbanBoardMeta.fromJson(Map raw) {
    final rawCounts = raw['counts'];
    final counts = <String, int>{
      if (rawCounts is Map)
        for (final entry in rawCounts.entries)
          if (_rwPlan(
                () => rust_kb.rk2CountsEntry(
                  countsIsMap: true,
                  keyIsString: entry.key is String,
                  valueIsNum: entry.value is num,
                ),
                () => entry.key is String && entry.value is num ? 1 : 0,
                1,
              ) ==
              1)
            entry.key as String: (entry.value as num).toInt(),
    };
    final rawSlug = raw['slug'] as String?;
    final rawName = raw['name'] as String?;
    final slugTrimmed = (rawSlug ?? 'default').trim();
    final nameTrimmed = (rawName ?? slugTrimmed).trim();
    final identity = _kbCode(
      () => rust_kb.rkBoardIdentityCode(
        hasSlug: rawSlug != null,
        slugTrimmedEmpty: rawSlug != null && slugTrimmed.isEmpty,
        hasName: rawName != null,
        nameTrimmedEmpty: nameTrimmed.isEmpty,
      ),
    );
    final String slug;
    final String name;
    if (identity != null && identity >= 0 && identity <= 3) {
      slug = identity ~/ 2 == 0 ? 'default' : slugTrimmed;
      name = identity % 2 == 1 ? slug : nameTrimmed;
    } else {
      slug = slugTrimmed.isEmpty ? 'default' : slugTrimmed;
      name = nameTrimmed.isEmpty
          ? (slugTrimmed.isEmpty ? 'default' : slugTrimmed)
          : nameTrimmed;
    }
    return KanbanBoardMeta(
      slug: slug,
      name: name,
      description: raw['description'] as String? ?? '',
      icon: raw['icon'] as String?,
      color: raw['color'] as String?,
      defaultWorkdir: raw['default_workdir'] as String?,
      projectId: raw['project_id'] as String?,
      projectName: raw['project_name'] as String?,
      isCurrent: raw['is_current'] == true,
      counts: Map.unmodifiable(counts),
      total: (raw['total'] as num?)?.toInt() ?? 0,
      defaultWorkspaceKind:
          raw['default_workspace_kind'] as String? ?? 'scratch',
      archived: raw['archived'] == true,
    );
  }
}

class KanbanBoardsList {
  const KanbanBoardsList({required this.boards, required this.current});
  final List<KanbanBoardMeta> boards;
  final String current;
}

class KanbanTaskCard {
  const KanbanTaskCard({
    required this.id,
    required this.title,
    required this.status,
    this.body = '',
    this.assignee,
    this.tenant,
    this.priority = 0,
    this.workspaceKind,
    this.workspacePath,
    this.projectId,
    this.skills = const [],
    this.goalMode = false,
    this.goalMaxTurns,
    this.modelOverride,
    this.providerOverride,
    this.reasoningEffort,
    this.result,
    this.blockReason,
    this.completionContract,
    this.lastFailureError,
    this.currentRunId,
    this.currentRunStartedAt,
    this.createdAt,
    this.startedAt,
    this.completedAt,
    this.archived = false,
    this.parentCount = 0,
    this.openParentCount = 0,
    this.childCount = 0,
    this.sessionId,
  });

  final String id;
  final String title;
  final String status;
  final String body;
  final String? assignee;
  final String? tenant;
  final int priority;
  final String? workspaceKind;
  final String? workspacePath;
  final String? projectId;
  final List<String> skills;
  final bool goalMode;
  final int? goalMaxTurns;
  final String? modelOverride;
  final String? providerOverride;
  final String? reasoningEffort;
  final String? result;
  final String? blockReason;
  final String? completionContract;
  final String? lastFailureError;
  final int? currentRunId;
  final int? currentRunStartedAt;
  final int? createdAt;
  final int? startedAt;
  final int? completedAt;
  final bool archived;
  final int parentCount;
  final int openParentCount;
  final int childCount;

  /// The session whose agent loop created the task (Hermes provenance,
  /// `kanban_db.Task.session_id`); null for a card made from the CLI or the
  /// dashboard. The chat dock matches it to the chat's own session.
  final String? sessionId;

  factory KanbanTaskCard.fromJson(Map raw) {
    final rawSkills = raw['skills'];
    final rawSkillStrings = <String>[
      if (rawSkills is List)
        for (final s in rawSkills)
          if (s is String) s,
    ];
    final skillsTrimmed = [for (final s in rawSkillStrings) s.trim()];
    final skillsPlan = _kbIndices(
      () => rust_kb.rkCleanListPlan(
        trimmedNonempty: [for (final t in skillsTrimmed) t.isNotEmpty],
      ),
    );
    final skills =
        skillsPlan != null && _kbIndicesValid(skillsPlan, skillsTrimmed.length)
        ? [for (final i in skillsPlan) skillsTrimmed[i]]
        : <String>[
            for (final s in rawSkillStrings)
              if (s.trim().isNotEmpty) s.trim(),
          ];
    final assigneeRaw = raw['assignee'] as String?;
    final assigneeTrimmed = assigneeRaw?.trim();
    final assigneeCode = _kbCode(
      () => rust_kb.rkCleanCode(
        hasValue: assigneeRaw != null,
        trimmedEmpty: assigneeTrimmed?.isEmpty ?? false,
      ),
    );
    final assignee = assigneeCode != null && assigneeCode >= 0
        ? (assigneeCode == 1 ? assigneeTrimmed : null)
        : () {
            final trimmed = (raw['assignee'] as String?)?.trim();
            return trimmed == null || trimmed.isEmpty ? null : trimmed;
          }();
    final session = raw['session_id'];
    final sessionTrimmed = session is String ? session.trim() : null;
    final sessionCode = _kbCode(
      () => rust_kb.rkCleanCode(
        hasValue: session is String,
        trimmedEmpty: sessionTrimmed?.isEmpty ?? false,
      ),
    );
    final archivedCode = _kbCode(
      () => rust_kb.rkArchivedCode(
        archived: raw['archived'] == true,
        statusIsArchived: raw['status'] == 'archived',
      ),
    );
    return KanbanTaskCard(
      id: raw['id']?.toString() ?? '',
      title: raw['title']?.toString() ?? '',
      status: raw['status']?.toString() ?? 'todo',
      body: raw['body']?.toString() ?? '',
      assignee: assignee,
      tenant: raw['tenant'] as String?,
      priority: (raw['priority'] as num?)?.toInt() ?? 0,
      workspaceKind: raw['workspace_kind'] as String?,
      workspacePath: raw['workspace_path'] as String?,
      projectId: raw['project_id'] as String?,
      skills: List.unmodifiable(skills),
      goalMode: raw['goal_mode'] == true,
      goalMaxTurns: (raw['goal_max_turns'] as num?)?.toInt(),
      modelOverride: raw['model_override'] as String?,
      providerOverride: raw['provider_override'] as String?,
      reasoningEffort: raw['reasoning_effort'] as String?,
      result: raw['result'] as String?,
      blockReason: raw['block_reason'] as String?,
      completionContract: raw['completion_contract'] as String?,
      lastFailureError: raw['last_failure_error'] as String?,
      currentRunId: (raw['current_run_id'] as num?)?.toInt(),
      currentRunStartedAt: (raw['current_run_started_at'] as num?)?.toInt(),
      createdAt: (raw['created_at'] as num?)?.toInt(),
      startedAt: (raw['started_at'] as num?)?.toInt(),
      completedAt: (raw['completed_at'] as num?)?.toInt(),
      archived: archivedCode != null && archivedCode >= 0
          ? archivedCode == 1
          : raw['archived'] == true || raw['status'] == 'archived',
      parentCount: (raw['parent_count'] as num?)?.toInt() ?? 0,
      openParentCount: (raw['open_parent_count'] as num?)?.toInt() ?? 0,
      childCount: (raw['child_count'] as num?)?.toInt() ?? 0,
      sessionId: sessionCode != null && sessionCode >= 0
          ? (sessionCode == 1 ? sessionTrimmed : null)
          : session is String && session.trim().isNotEmpty
          ? session.trim()
          : null,
    );
  }
}

class KanbanColumn {
  const KanbanColumn({required this.name, required this.tasks});
  final String name;
  final List<KanbanTaskCard> tasks;

  bool get isDragLocked {
    try {
      return rust_kanban.kanbanDragLocked(column: name);
    } catch (_) {
      _rustWorkspaceFallbackInit();
    }
    return kanbanLockedDragColumns.contains(name);
  }

  String get label {
    try {
      return rust_kanban.kanbanColumnLabel(column: name) ?? name;
    } catch (_) {
      _rustWorkspaceFallbackInit();
    }
    return kanbanColumnLabels[name] ?? name;
  }
}

class KanbanBoardSnapshot {
  const KanbanBoardSnapshot({
    required this.columns,
    required this.tenants,
    required this.assignees,
    required this.latestEventId,
    required this.now,
  });

  final List<KanbanColumn> columns;
  final List<String> tenants;
  final List<String> assignees;
  final int latestEventId;
  final int now;

  int get activeWorkCount {
    final rustCount = _kbCount(
      () => rust_kb.rkSnapshotActiveCount(
        isActive: [
          for (final column in columns)
            column.name == 'running' || column.name == 'ready',
        ],
        lengths: Int64List.fromList([
          for (final column in columns) column.tasks.length,
        ]),
      ),
    );
    if (rustCount != null && rustCount >= 0) return rustCount;
    var total = 0;
    for (final column in columns) {
      if (column.name == 'running' || column.name == 'ready') {
        total += column.tasks.length;
      }
    }
    return total;
  }

  List<KanbanTaskCard> get allTasks => [
    for (final col in columns) ...col.tasks,
  ];

  factory KanbanBoardSnapshot.fromJson(Map raw) {
    final rawCols = raw['columns'];
    final byName = <String, List<KanbanTaskCard>>{};
    final extraOrder = <String>[];
    final wireNames = <String>[];
    if (rawCols is List) {
      for (final entry in rawCols) {
        final rowMask = _rwPlan(
          () => rust_kb.rk2SnapshotColumnRow(
            columnsIsList: true,
            entryIsMap: entry is Map,
            nameIsString: entry is Map && entry['name'] is String,
            isWorkflow:
                entry is Map &&
                entry['name'] is String &&
                kanbanWorkflowColumns.contains(entry['name']),
            tasksIsList:
                entry is Map &&
                entry['name'] is String &&
                entry['tasks'] is List,
          ),
          () => entry is! Map || entry['name'] is! String
              ? 0
              : 1 |
                    (kanbanWorkflowColumns.contains(entry['name']) ? 0 : 2) |
                    (entry['tasks'] is List ? 4 : 0),
          7,
        );
        if (rowMask & 1 == 0) continue;
        final name = (entry as Map)['name'] as String;
        wireNames.add(name);
        final rawTasks = entry['tasks'];
        final tasks = <KanbanTaskCard>[
          if (rowMask & 4 != 0)
            for (final item in rawTasks as List)
              if (item is Map) KanbanTaskCard.fromJson(item),
        ];
        byName[name] = List.unmodifiable(tasks);
        if (rowMask & 2 != 0) {
          extraOrder.add(name);
        }
      }
    }
    final isWorkflow = [
      for (final name in wireNames) kanbanWorkflowColumns.contains(name),
    ];
    final orderPlan = _kbIndices(
      () => rust_kb.rkSnapshotOrderPlan(isWorkflow: isWorkflow),
    );
    final extraCount = isWorkflow.where((w) => !w).length;
    final orderValid =
        orderPlan != null &&
        orderPlan.length == 8 + extraCount &&
        orderPlan.sublist(0, 8).join(',') == '-8,-7,-6,-5,-4,-3,-2,-1' &&
        _kbIndicesValid(orderPlan.sublist(8), wireNames.length) &&
        orderPlan.sublist(8).every((i) => !isWorkflow[i]);
    final columns = orderValid
        ? <KanbanColumn>[
            for (final slot in orderPlan)
              KanbanColumn(
                name: slot < 0
                    ? kanbanWorkflowColumns[slot + 8]
                    : wireNames[slot],
                tasks:
                    byName[slot < 0
                        ? kanbanWorkflowColumns[slot + 8]
                        : wireNames[slot]] ??
                    const [],
              ),
          ]
        : <KanbanColumn>[
            for (final name in kanbanWorkflowColumns)
              KanbanColumn(name: name, tasks: byName[name] ?? const []),
            for (final name in extraOrder)
              KanbanColumn(name: name, tasks: byName[name] ?? const []),
          ];
    return KanbanBoardSnapshot(
      columns: List.unmodifiable(columns),
      tenants: List.unmodifiable([
        if (raw['tenants'] is List)
          for (final t in raw['tenants'] as List)
            if (t is String) t,
      ]),
      assignees: List.unmodifiable([
        if (raw['assignees'] is List)
          for (final a in raw['assignees'] as List)
            if (a is String) a,
      ]),
      latestEventId: (raw['latest_event_id'] as num?)?.toInt() ?? 0,
      now: (raw['now'] as num?)?.toInt() ?? 0,
    );
  }
}

class KanbanCommentRecord {
  const KanbanCommentRecord({
    required this.author,
    required this.body,
    required this.createdAt,
  });
  final String author;
  final String body;
  final int createdAt;

  factory KanbanCommentRecord.fromJson(Map raw) {
    final defaults = _rk2Defaults(
      0,
      raw['author'] != null,
      false,
      raw['author'] == null ? 1 : 0,
    );
    return KanbanCommentRecord(
      author: defaults & 1 != 0 ? 'unknown' : raw['author'].toString(),
      body: raw['body']?.toString() ?? '',
      createdAt: (raw['created_at'] as num?)?.toInt() ?? 0,
    );
  }
}

class KanbanRunRecord {
  const KanbanRunRecord({
    required this.id,
    required this.profile,
    required this.status,
    this.outcome,
    this.summary,
    this.error,
    this.startedAt,
    this.endedAt,
  });
  final int id;
  final String profile;
  final String status;
  final String? outcome;
  final String? summary;
  final String? error;
  final int? startedAt;
  final int? endedAt;

  factory KanbanRunRecord.fromJson(Map raw) {
    final defaults = _rk2Defaults(
      1,
      raw['profile'] != null,
      raw['status'] != null,
      (raw['profile'] == null ? 1 : 0) | (raw['status'] == null ? 2 : 0),
    );
    return KanbanRunRecord(
      id: (raw['id'] as num?)?.toInt() ?? 0,
      profile: defaults & 1 != 0 ? '' : raw['profile'].toString(),
      status: defaults & 2 != 0 ? '' : raw['status'].toString(),
      outcome: raw['outcome'] as String?,
      summary: raw['summary'] as String?,
      error: raw['error'] as String?,
      startedAt: (raw['started_at'] as num?)?.toInt(),
      endedAt: (raw['ended_at'] as num?)?.toInt(),
    );
  }
}

class KanbanEventRecord {
  const KanbanEventRecord({
    this.id,
    this.taskId,
    required this.kind,
    this.payload,
    required this.createdAt,
  });
  final int? id;
  final String? taskId;
  final String kind;
  final Object? payload;
  final int createdAt;

  factory KanbanEventRecord.fromJson(Map raw) {
    final defaults = _rk2Defaults(
      2,
      raw['kind'] != null,
      raw['task_id'] != null,
      (raw['kind'] == null ? 1 : 0) | (raw['task_id'] == null ? 2 : 0),
    );
    return KanbanEventRecord(
      id: (raw['id'] as num?)?.toInt(),
      taskId: defaults & 2 != 0 ? null : raw['task_id'].toString(),
      kind: defaults & 1 != 0 ? 'event' : raw['kind'].toString(),
      payload: raw['payload'],
      createdAt: (raw['created_at'] as num?)?.toInt() ?? 0,
    );
  }
}

class KanbanLinkedTask {
  const KanbanLinkedTask({
    required this.id,
    required this.title,
    required this.status,
  });
  final String id;
  final String title;
  final String status;

  factory KanbanLinkedTask.fromJson(Map raw) {
    final defaults = _rk2Defaults(
      3,
      raw['title'] != null,
      raw['status'] != null,
      (raw['title'] == null ? 1 : 0) | (raw['status'] == null ? 2 : 0),
    );
    return KanbanLinkedTask(
      id: raw['id']?.toString() ?? '',
      title: defaults & 1 != 0
          ? raw['id']?.toString() ?? ''
          : raw['title'].toString(),
      status: defaults & 2 != 0 ? 'todo' : raw['status'].toString(),
    );
  }
}

class KanbanAttachmentRecord {
  const KanbanAttachmentRecord({
    required this.id,
    required this.filename,
    required this.size,
    this.contentType,
    this.uploadedBy,
    this.storedPath,
  });
  final String id;
  final String filename;
  final int size;
  final String? contentType;
  final String? uploadedBy;
  final String? storedPath;

  factory KanbanAttachmentRecord.fromJson(Map raw) {
    final defaults = _rk2Defaults(
      4,
      raw['filename'] != null,
      raw['id'] != null,
      (raw['filename'] == null ? 1 : 0) | (raw['id'] == null ? 2 : 0),
    );
    return KanbanAttachmentRecord(
      id: defaults & 2 != 0 ? '' : raw['id'].toString(),
      filename: defaults & 1 != 0 ? '' : raw['filename'].toString(),
      size: (raw['size'] as num?)?.toInt() ?? 0,
      contentType: raw['content_type'] as String?,
      uploadedBy: raw['uploaded_by'] as String?,
      storedPath: raw['stored_path'] as String?,
    );
  }
}

class KanbanDiagnosticRecord {
  const KanbanDiagnosticRecord({
    required this.kind,
    required this.severity,
    required this.title,
    required this.detail,
  });
  final String kind;
  final String severity;
  final String title;
  final String detail;

  factory KanbanDiagnosticRecord.fromJson(Map raw) {
    final defaults = _rk2Defaults(
      5,
      raw['kind'] != null,
      raw['severity'] != null,
      (raw['kind'] == null ? 1 : 0) | (raw['severity'] == null ? 2 : 0),
    );
    return KanbanDiagnosticRecord(
      kind: defaults & 1 != 0 ? 'diagnostic' : raw['kind'].toString(),
      severity: defaults & 2 != 0 ? 'warning' : raw['severity'].toString(),
      title: raw['title']?.toString() ?? '',
      detail: raw['detail']?.toString() ?? '',
    );
  }
}

class KanbanTaskDetail {
  const KanbanTaskDetail({
    required this.task,
    required this.comments,
    required this.runs,
    required this.events,
    required this.parents,
    required this.children,
    required this.linkedTasks,
    required this.attachments,
    required this.diagnostics,
    required this.warnings,
  });

  final KanbanTaskCard task;
  final List<KanbanCommentRecord> comments;
  final List<KanbanRunRecord> runs;
  final List<KanbanEventRecord> events;
  final List<String> parents;
  final List<String> children;
  final Map<String, KanbanLinkedTask> linkedTasks;
  final List<KanbanAttachmentRecord> attachments;
  final List<KanbanDiagnosticRecord> diagnostics;
  final List<String> warnings;

  factory KanbanTaskDetail.fromJson(Map raw) {
    final rawTask = raw['task'];
    final rawLinks = raw['links'];
    final detailGate = _rwPlan(
      () => rust_kb.rk2DetailGate(
        taskIsMap: rawTask is Map,
        linksIsMap: rawLinks is Map,
        parentsIsList: rawLinks is Map && rawLinks['parents'] is List,
        childrenIsList: rawLinks is Map && rawLinks['children'] is List,
      ),
      () => rawTask is! Map
          ? 0
          : 1 |
                (rawLinks is Map && rawLinks['parents'] is List ? 2 : 0) |
                (rawLinks is Map && rawLinks['children'] is List ? 4 : 0),
      7,
    );
    if (detailGate & 1 == 0) _fail(WorkspaceFailure.invalid);
    final parents = <String>[
      if (detailGate & 2 != 0)
        for (final p in (rawLinks as Map)['parents'] as List)
          if (p is String) p,
    ];
    final children = <String>[
      if (detailGate & 4 != 0)
        for (final c in (rawLinks as Map)['children'] as List)
          if (c is String) c,
    ];
    final linked = <String, KanbanLinkedTask>{};
    if (raw['link_tasks'] is List) {
      for (final item in raw['link_tasks'] as List) {
        final parsed = item is Map ? KanbanLinkedTask.fromJson(item) : null;
        final keep = _rwPlan(
          () => rust_kb.rk2LinkedKeep(
            listIsList: true,
            itemIsMap: item is Map,
            idNonempty: parsed != null && parsed.id.isNotEmpty,
          ),
          () => item is Map && parsed!.id.isNotEmpty ? 1 : 0,
          1,
        );
        if (keep == 1) {
          linked[parsed!.id] = parsed;
        }
      }
    }
    bool detailItem(int kind, Object? list, Object? item) =>
        _rwPlan(
              () => rust_kb.rk2DetailListMask(
                kind: kind,
                listIsList: list is List,
                itemIsMap: list is List && item is Map,
              ),
              () =>
                  (list is List ? 1 : 0) |
                  (list is List && item is Map ? 2 : 0),
              3,
            ) &
            2 !=
        0;
    return KanbanTaskDetail(
      task: KanbanTaskCard.fromJson(rawTask as Map),
      comments: List.unmodifiable([
        if (raw['comments'] is List)
          for (final item in raw['comments'] as List)
            if (detailItem(0, raw['comments'], item))
              KanbanCommentRecord.fromJson(item as Map),
      ]),
      runs: List.unmodifiable([
        if (raw['runs'] is List)
          for (final item in raw['runs'] as List)
            if (detailItem(1, raw['runs'], item))
              KanbanRunRecord.fromJson(item as Map),
      ]),
      events: List.unmodifiable([
        if (raw['events'] is List)
          for (final item in raw['events'] as List)
            if (detailItem(2, raw['events'], item))
              KanbanEventRecord.fromJson(item as Map),
      ]),
      parents: List.unmodifiable(parents),
      children: List.unmodifiable(children),
      linkedTasks: Map.unmodifiable(linked),
      attachments: List.unmodifiable([
        if (raw['attachments'] is List)
          for (final item in raw['attachments'] as List)
            if (detailItem(3, raw['attachments'], item))
              KanbanAttachmentRecord.fromJson(item as Map),
      ]),
      diagnostics: List.unmodifiable([
        if (raw['diagnostics'] is List)
          for (final item in raw['diagnostics'] as List)
            if (detailItem(4, raw['diagnostics'], item))
              KanbanDiagnosticRecord.fromJson(item as Map),
      ]),
      warnings: List.unmodifiable(_kanbanCleanWarnings(raw['warnings'])),
    );
  }
}

List<String> _kanbanCleanWarnings(Object? raw) {
  final strings = <String>[
    if (raw is List)
      for (final item in raw)
        if (item is String) item,
  ];
  final trimmed = [for (final item in strings) item.trim()];
  final plan = _kbIndices(
    () => rust_kb.rkCleanListPlan(
      trimmedNonempty: [for (final t in trimmed) t.isNotEmpty],
    ),
  );
  if (plan != null && _kbIndicesValid(plan, trimmed.length)) {
    return [for (final i in plan) trimmed[i]];
  }
  return [
    for (final item in strings)
      if (item.trim().isNotEmpty) item.trim(),
  ];
}

class KanbanWorkerLog {
  const KanbanWorkerLog({
    required this.taskId,
    required this.exists,
    required this.sizeBytes,
    required this.content,
    required this.truncated,
  });
  final String taskId;
  final bool exists;
  final int sizeBytes;
  final String content;
  final bool truncated;

  factory KanbanWorkerLog.fromJson(Map raw) {
    final defaults = _rk2Defaults(
      6,
      raw['task_id'] != null,
      false,
      raw['task_id'] == null ? 1 : 0,
    );
    return KanbanWorkerLog(
      taskId: defaults & 1 != 0 ? '' : raw['task_id'].toString(),
      exists: raw['exists'] == true,
      sizeBytes: (raw['size_bytes'] as num?)?.toInt() ?? 0,
      content: raw['content']?.toString() ?? '',
      truncated: raw['truncated'] == true,
    );
  }
}

class KanbanProfileEntry {
  const KanbanProfileEntry({
    required this.name,
    this.isDefault = false,
    this.model,
    this.provider,
    this.description = '',
    this.descriptionAuto = false,
    this.skillCount = 0,
  });
  final String name;
  final bool isDefault;
  final String? model;
  final String? provider;
  final String description;
  final bool descriptionAuto;
  final int skillCount;

  factory KanbanProfileEntry.fromJson(Map raw) {
    final defaults = _rk2Defaults(
      7,
      raw['name'] != null,
      raw['description'] != null,
      (raw['name'] == null ? 1 : 0) | (raw['description'] == null ? 2 : 0),
    );
    return KanbanProfileEntry(
      name: defaults & 1 != 0 ? 'default' : raw['name'].toString(),
      isDefault: raw['is_default'] == true,
      model: raw['model'] as String?,
      provider: raw['provider'] as String?,
      description: defaults & 2 != 0 ? '' : raw['description'].toString(),
      descriptionAuto: raw['description_auto'] == true,
      skillCount: (raw['skill_count'] as num?)?.toInt() ?? 0,
    );
  }
}

class KanbanProjectEntry {
  const KanbanProjectEntry({
    required this.id,
    required this.slug,
    required this.name,
    this.primaryPath,
  });
  final String id;
  final String slug;
  final String name;
  final String? primaryPath;

  factory KanbanProjectEntry.fromJson(Map raw) => KanbanProjectEntry(
    id: raw['id']?.toString() ?? '',
    slug: raw['slug']?.toString() ?? '',
    name: raw['name']?.toString() ?? '',
    primaryPath: raw['primary_path'] as String?,
  );
}

class KanbanOrchestration {
  const KanbanOrchestration({
    this.orchestratorProfile,
    this.defaultAssignee,
    this.autoDecompose = false,
    this.autoPromoteChildren = false,
    this.resolvedOrchestratorProfile,
    this.resolvedDefaultAssignee,
    this.activeProfile,
  });

  final String? orchestratorProfile;
  final String? defaultAssignee;
  final bool autoDecompose;
  final bool autoPromoteChildren;
  final String? resolvedOrchestratorProfile;
  final String? resolvedDefaultAssignee;
  final String? activeProfile;

  factory KanbanOrchestration.fromJson(Map raw) {
    String? clean(Object? v) {
      final trimmed = v is String ? v.trim() : null;
      final code = _kbCode(
        () => rust_kb.rkCleanCode(
          hasValue: v is String,
          trimmedEmpty: trimmed?.isEmpty ?? false,
        ),
      );
      if (code != null && code >= 0) {
        return code == 1 ? trimmed : null;
      }
      final s = v is String ? v.trim() : null;
      return s == null || s.isEmpty ? null : s;
    }

    return KanbanOrchestration(
      orchestratorProfile: clean(raw['orchestrator_profile']),
      defaultAssignee: clean(raw['default_assignee']),
      autoDecompose: raw['auto_decompose'] == true,
      autoPromoteChildren: raw['auto_promote_children'] == true,
      resolvedOrchestratorProfile: clean(raw['resolved_orchestrator_profile']),
      resolvedDefaultAssignee: clean(raw['resolved_default_assignee']),
      activeProfile: clean(raw['active_profile']),
    );
  }
}

class KanbanTaskEstimate {
  const KanbanTaskEstimate({
    required this.ok,
    this.estTokens,
    this.complexity,
    this.rationale,
    this.model,
    this.reason,
  });
  final bool ok;
  final int? estTokens;
  final String? complexity;
  final String? rationale;
  final String? model;
  final String? reason;

  factory KanbanTaskEstimate.fromJson(Map raw) => KanbanTaskEstimate(
    ok: raw['ok'] == true,
    estTokens: (raw['est_tokens'] as num?)?.toInt(),
    complexity: raw['complexity'] as String?,
    rationale: raw['rationale'] as String?,
    model: raw['model'] as String?,
    reason: raw['reason'] as String?,
  );
}

class KanbanDispatchReceipt {
  const KanbanDispatchReceipt({
    required this.spawnedCount,
    required this.promoted,
    required this.reclaimed,
  });
  final int spawnedCount;
  final int promoted;
  final int reclaimed;

  factory KanbanDispatchReceipt.fromJson(Map raw) => KanbanDispatchReceipt(
    spawnedCount:
        _kbCount(
          () => rust_kb.rkSpawnedCount(
            isList: raw['spawned'] is List,
            len: raw['spawned'] is List ? (raw['spawned'] as List).length : 0,
          ),
        ) ??
        (raw['spawned'] is List ? (raw['spawned'] as List).length : 0),
    promoted: (raw['promoted'] as num?)?.toInt() ?? 0,
    reclaimed: (raw['reclaimed'] as num?)?.toInt() ?? 0,
  );
}

/// The reply of `POST /tasks/{id}/decompose` (plugins/kanban/dashboard/
/// plugin_api.py): a refusal is `ok: false` with a [reason], never an HTTP
/// error, and a task the decomposer keeps whole is `ok` without [fanout].
class KanbanDecomposeOutcome {
  const KanbanDecomposeOutcome({
    required this.ok,
    required this.fanout,
    required this.childIds,
    this.reason,
    this.newTitle,
  });

  final bool ok;
  final bool fanout;
  final List<String> childIds;
  final String? reason;
  final String? newTitle;

  factory KanbanDecomposeOutcome.fromJson(Map<String, dynamic> raw) {
    final ids = raw['child_ids'];
    String? text(Object? value) {
      final trimmed = value is String ? value.trim() : null;
      final code = _kbCode(
        () => rust_kb.rkCleanCode(
          hasValue: value is String,
          trimmedEmpty: trimmed?.isEmpty ?? false,
        ),
      );
      if (code != null && code >= 0) {
        return code == 1 ? trimmed : null;
      }
      return value is String && value.trim().isNotEmpty ? value.trim() : null;
    }

    final idStrings = <String>[
      if (ids is List)
        for (final id in ids)
          if (id is String) id,
    ];
    final childPlan = _kbIndices(
      () => rust_kb.rkChildIdsPlan(
        nonempty: [for (final id in idStrings) id.isNotEmpty],
      ),
    );
    return KanbanDecomposeOutcome(
      ok: raw['ok'] == true,
      fanout: raw['fanout'] == true,
      childIds: List.unmodifiable(
        childPlan != null && _kbIndicesValid(childPlan, idStrings.length)
            ? [for (final i in childPlan) idStrings[i]]
            : [
                for (final id in idStrings)
                  if (id.isNotEmpty) id,
              ],
      ),
      reason: text(raw['reason']),
      newTitle: text(raw['new_title']),
    );
  }
}

class KanbanBulkResult {
  const KanbanBulkResult({required this.id, required this.ok, this.error});
  final String id;
  final bool ok;
  final String? error;
}

class KanbanEventsFrame {
  const KanbanEventsFrame({required this.events, required this.cursor});
  final List<KanbanEventRecord> events;
  final int cursor;
}

/// Connection- and profile-scoped local board preferences, matching Desktop's
/// `$boardSlug`, `$pinnedBoards`, `$lanesByProfile` and `$collapsedLanes`
/// without mutating the gateway's CLI-shared `current` pointer.
String _kanbanPrefsScope(String connectionId, String? profile) {
  final pick = _rwPlan(
    () => rust_kb.rk2PrefsScopePick(
      hasProfile: profile != null,
      trimEmpty: profile != null && profile.trim().isEmpty,
    ),
    () => profile == null || profile.trim().isEmpty ? 0 : 1,
    1,
  );
  return 'kanban.v1.$connectionId.${pick == 0 ? 'default' : profile!.trim()}';
}

class KanbanBoardPreferences {
  KanbanBoardPreferences(
    this._prefs, {
    required String connectionId,
    required String? profile,
  }) : _scope = _kanbanPrefsScope(connectionId, profile);

  final SharedPreferences _prefs;
  final String _scope;

  String get selectedBoard => _prefs.getString('$_scope.boardSlug') ?? '';

  Future<void> setSelectedBoard(String slug) =>
      _prefs.setString('$_scope.boardSlug', slug);

  List<String> get pinnedBoards => List.unmodifiable(
    _prefs.getStringList('$_scope.pinnedBoards') ?? const <String>[],
  );

  Future<void> setBoardPinned(String slug, bool pinned) {
    final current = List<String>.from(pinnedBoards);
    final slugIndex = current.indexOf(slug);
    final code = _kbCode(
      () => rust_kb.rkPinnedCode(
        pinned: pinned,
        slugIndex: slugIndex,
        currentLen: current.length,
      ),
    );
    if (code != null && code >= 0 && code <= 2) {
      if (code == 1) current.add(slug);
      if (code == 2) current.removeAt(slugIndex);
      return _prefs.setStringList('$_scope.pinnedBoards', current);
    }
    if (pinned && !current.contains(slug)) {
      current.add(slug);
    } else if (!pinned) {
      current.remove(slug);
    }
    return _prefs.setStringList('$_scope.pinnedBoards', current);
  }

  Future<void> movePinnedBoard(String slug, String target) {
    final current = List<String>.from(pinnedBoards);
    final fromIndex = current.indexOf(slug);
    final toIndex = current.indexOf(target);
    final code = _kbCode(
      () => rust_kb.rkMovePinnedCode(
        fromIndex: fromIndex,
        toIndex: toIndex,
        currentLen: current.length,
      ),
    );
    if (code != null && code >= 0) {
      if (code == 0) return Future.value();
      current.removeAt(fromIndex);
      current.insert(toIndex, slug);
      return _prefs.setStringList('$_scope.pinnedBoards', current);
    }
    final next = List<String>.from(pinnedBoards);
    final from = next.indexOf(slug);
    final to = next.indexOf(target);
    if (from < 0 || to < 0 || from == to) return Future.value();
    next.removeAt(from);
    next.insert(to, slug);
    return _prefs.setStringList('$_scope.pinnedBoards', next);
  }

  bool get lanesByProfile => _prefs.getBool('$_scope.lanesByProfile') ?? false;

  Future<void> setLanesByProfile(bool value) =>
      _prefs.setBool('$_scope.lanesByProfile', value);

  Map<String, bool> get collapsedLanes {
    final raw = _prefs.getString('$_scope.collapsedLanes');
    final rawGate = _rwPlan(
      () => rust_kb.rk2CollapsedParse(
        phase: 0,
        rawPresent: raw != null,
        rawEmpty: raw != null && raw.isEmpty,
        decodedIsMap: false,
        keyIsString: false,
        valueIsBool: false,
      ),
      () => raw == null || raw.isEmpty ? 0 : 1,
      1,
    );
    if (rawGate == 0) return const {};
    try {
      final decoded = jsonDecode(raw!);
      final decodedGate = _rwPlan(
        () => rust_kb.rk2CollapsedParse(
          phase: 2,
          rawPresent: false,
          rawEmpty: false,
          decodedIsMap: decoded is Map,
          keyIsString: false,
          valueIsBool: false,
        ),
        () => decoded is Map ? 1 : 0,
        1,
      );
      if (decodedGate == 1) {
        return {
          for (final e in (decoded as Map).entries)
            if (_rwPlan(
                  () => rust_kb.rk2CollapsedParse(
                    phase: 1,
                    rawPresent: false,
                    rawEmpty: false,
                    decodedIsMap: false,
                    keyIsString: e.key is String,
                    valueIsBool: e.value is bool,
                  ),
                  () => e.key is String && e.value is bool ? 1 : 0,
                  1,
                ) ==
                1)
              e.key as String: e.value as bool,
        };
      }
    } catch (_) {}
    return const {};
  }

  Future<void> setLaneCollapsed(String lane, bool? collapsed) {
    final next = Map<String, bool>.from(collapsedLanes);
    final laneGate = _rwPlan(
      () => rust_kb.rk2LaneCollapsed(collapsedNull: collapsed == null),
      () => collapsed == null ? 0 : 1,
      1,
    );
    if (laneGate == 0) {
      next.remove(lane);
    } else {
      next[lane] = collapsed!;
    }
    return _prefs.setString('$_scope.collapsedLanes', jsonEncode(next));
  }
}

extension WorkspaceKanban on WorkspaceTarget {
  Future<Map<String, dynamic>> _kanbanMap(KanbanDashboardRequest request) =>
      _withOwner(() async {
        final raw = await _owner._dashboard.kanbanExchange(
          request,
          check: checkCurrent,
        );
        if (raw is! Map) _fail(WorkspaceFailure.invalid);
        return Map<String, dynamic>.from(raw);
      });

  /// Debounced 400 ms fire-and-forget dispatch nudge matching Desktop `api.ts`.
  static final Expando<Timer> _nudgeTimers = Expando<Timer>();

  static void _cancelNudge(RemoteWorkspaceOwner owner) {
    _nudgeTimers[owner]?.cancel();
    _nudgeTimers[owner] = null;
  }

  void _scheduleKanbanDispatchNudge(String? board) {
    _nudgeTimers[_owner]?.cancel();
    _nudgeTimers[_owner] = Timer(const Duration(milliseconds: 400), () async {
      if (!isCurrent) return;
      try {
        await _owner._dashboard.kanbanExchange(
          KanbanDispatchNudge(board: board),
          check: checkCurrent,
        );
      } catch (_) {
        // Best-effort nudge; the gateway dispatcher has its own periodic tick.
      }
    });
  }

  Future<KanbanBoardsList> kanbanBoards({bool includeArchived = false}) async {
    final raw = await _kanbanMap(
      KanbanBoardsRead(includeArchived: includeArchived),
    );
    final list = raw['boards'];
    final listGate = _rwPlan(
      () => rust_kb.rk2BoardsList(
        phase: 0,
        listIsList: list is List,
        itemIsMap: false,
      ),
      () => list is! List ? 0 : 1,
      1,
    );
    if (listGate == 0) _fail(WorkspaceFailure.invalid);
    return KanbanBoardsList(
      boards: List.unmodifiable([
        for (final item in list as List)
          if (_rwPlan(
                    () => rust_kb.rk2BoardsList(
                      phase: 1,
                      listIsList: false,
                      itemIsMap: item is Map,
                    ),
                    () => item is Map ? 2 : 0,
                    2,
                  ) &
                  2 !=
              0)
            KanbanBoardMeta.fromJson(item as Map),
      ]),
      current: (raw['current'] as String? ?? 'default').trim(),
    );
  }

  Future<KanbanBoardMeta> kanbanCreateBoard({
    required String slug,
    required String name,
    String? projectId,
    String? defaultWorkdir,
  }) async {
    final raw = await _kanbanMap(
      KanbanBoardCreate(
        slug: slug,
        name: name,
        projectId: projectId,
        defaultWorkdir: defaultWorkdir,
      ),
    );
    final board =
        _rwPlan(
              () => rust_kb.rk2BoardUnwrap(
                kind: 0,
                nestedIsMap: raw['board'] is Map,
              ),
              () => raw['board'] is Map ? 1 : 0,
              1,
            ) ==
            1
        ? raw['board'] as Map
        : raw;
    return KanbanBoardMeta.fromJson(board);
  }

  Future<KanbanBoardMeta> kanbanPatchBoard({
    required String slug,
    String? name,
    String? description,
    String? icon,
    String? color,
    String? defaultWorkdir,
    String? projectId,
  }) async {
    final raw = await _kanbanMap(
      KanbanBoardPatch(
        slug: slug,
        name: name,
        description: description,
        icon: icon,
        color: color,
        defaultWorkdir: defaultWorkdir,
        projectId: projectId,
      ),
    );
    final board =
        _rwPlan(
              () => rust_kb.rk2BoardUnwrap(
                kind: 0,
                nestedIsMap: raw['board'] is Map,
              ),
              () => raw['board'] is Map ? 1 : 0,
              1,
            ) ==
            1
        ? raw['board'] as Map
        : raw;
    return KanbanBoardMeta.fromJson(board);
  }

  Future<String?> kanbanArchiveBoard(String slug) async {
    final raw = await _kanbanMap(KanbanBoardArchive(slug));
    final result = raw['result'];
    final gate = _rwPlan(
      () => rust_kb.rk2ArchiveResult(resultIsMap: result is Map),
      () => result is Map ? 1 : 0,
      1,
    );
    return gate == 1 ? (result as Map)['new_path'] as String? : null;
  }

  Future<({String board, String archive, int size})> kanbanExportBoard({
    required String slug,
    String? output,
    bool attachments = true,
    bool logs = false,
  }) async {
    final raw = await _kanbanMap(
      KanbanBoardExport(
        slug: slug,
        output: output,
        attachments: attachments,
        logs: logs,
      ),
    );
    final archive = raw['archive'];
    final exportGate = _rwPlan(
      () => rust_kb.rk2ExportGate(
        archiveIsString: archive is String,
        archiveEmpty: archive is String && archive.isEmpty,
      ),
      () => archive is! String || archive.isEmpty ? 0 : 1,
      1,
    );
    if (exportGate == 0) {
      _fail(WorkspaceFailure.invalid);
    }
    return (
      board: raw['board']?.toString() ?? slug,
      archive: archive as String,
      size: (raw['size'] as num?)?.toInt() ?? 0,
    );
  }

  Future<({String board, String name, bool renamed, List<String> warnings})>
  kanbanImportBoard({required String archive, String? slug}) async {
    final raw = await _kanbanMap(
      KanbanBoardImport(archive: archive, slug: slug),
    );
    final board = raw['board'];
    final importGate = _rwPlan(
      () => rust_kb.rk2ImportGate(
        boardIsString: board is String,
        boardEmpty: board is String && board.isEmpty,
      ),
      () => board is! String || board.isEmpty ? 0 : 1,
      1,
    );
    if (importGate == 0) {
      _fail(WorkspaceFailure.invalid);
    }
    return (
      board: board as String,
      name: raw['name']?.toString() ?? board,
      renamed: raw['renamed'] == true,
      warnings: List<String>.unmodifiable(
        _kanbanCleanWarnings(raw['warnings']),
      ),
    );
  }

  Future<KanbanBoardSnapshot> kanbanBoardSnapshot({
    String? board,
    bool includeArchived = false,
  }) async {
    final raw = await _kanbanMap(
      KanbanBoardSnapshotRead(board: board, includeArchived: includeArchived),
    );
    return KanbanBoardSnapshot.fromJson(raw);
  }

  Future<List<KanbanProfileEntry>> kanbanProfiles() async {
    final raw = await _kanbanMap(const KanbanProfilesRead());
    final list = raw['profiles'];
    final listGate = _rwPlan(
      () => rust_kb.rk2ListOrEmpty(kind: 0, listIsList: list is List),
      () => list is! List ? 0 : 2,
      2,
    );
    if (listGate == 0) _fail(WorkspaceFailure.invalid);
    return List.unmodifiable([
      for (final item in list as List)
        if (item is Map) KanbanProfileEntry.fromJson(item),
    ]);
  }

  Future<String> kanbanSaveProfileDescription({
    required String name,
    required String description,
  }) async {
    final raw = await _kanbanMap(
      KanbanProfilePatch(name: name, description: description),
    );
    return raw['description']?.toString() ?? description;
  }

  Future<({bool ok, String description, String? reason})>
  kanbanDescribeProfileAuto(String name) async {
    final raw = await _kanbanMap(KanbanProfileDescribeAuto(name));
    return (
      ok: raw['ok'] == true,
      description: raw['description']?.toString() ?? '',
      reason: raw['reason'] as String?,
    );
  }

  Future<List<KanbanProjectEntry>> kanbanProjects() async {
    final raw = await _kanbanMap(const KanbanProjectsRead());
    final list = raw['projects'];
    final listGate = _rwPlan(
      () => rust_kb.rk2ListOrEmpty(kind: 1, listIsList: list is List),
      () => list is! List ? 1 : 2,
      2,
    );
    if (listGate == 1) return const [];
    return List.unmodifiable([
      for (final item in list as List)
        if (item is Map) KanbanProjectEntry.fromJson(item),
    ]);
  }

  Future<KanbanOrchestration> kanbanOrchestration() async {
    final raw = await _kanbanMap(const KanbanOrchestrationRead());
    return KanbanOrchestration.fromJson(raw);
  }

  Future<KanbanOrchestration> kanbanSaveOrchestration({
    String? orchestratorProfile,
    String? defaultAssignee,
    bool? autoDecompose,
  }) async {
    final raw = await _kanbanMap(
      KanbanOrchestrationSave(
        orchestratorProfile: orchestratorProfile,
        defaultAssignee: defaultAssignee,
        autoDecompose: autoDecompose,
      ),
    );
    return KanbanOrchestration.fromJson(raw);
  }

  Future<KanbanDispatchReceipt> kanbanDispatchNow({String? board}) async {
    final raw = await _kanbanMap(KanbanDispatchNudge(board: board));
    return KanbanDispatchReceipt.fromJson(raw);
  }

  Future<KanbanTaskDetail> kanbanTaskDetail({
    required String taskId,
    String? board,
  }) async {
    final raw = await _kanbanMap(KanbanTaskRead(taskId: taskId, board: board));
    return KanbanTaskDetail.fromJson(raw);
  }

  Future<KanbanWorkerLog> kanbanTaskLog({
    required String taskId,
    String? board,
    int tail = 16384,
  }) async {
    final raw = await _kanbanMap(
      KanbanTaskLogRead(taskId: taskId, board: board, tail: tail),
    );
    return KanbanWorkerLog.fromJson(raw);
  }

  Future<({KanbanTaskCard task, String? warning})> kanbanCreateTask({
    String? board,
    required String title,
    String? body,
    String? assignee,
    String? tenant,
    int? priority,
    String? workspaceKind,
    String? workspacePath,
    List<String>? parents,
    bool triage = false,
    List<String>? skills,
    bool goalMode = false,
    int? goalMaxTurns,
    String? modelOverride,
    String? providerOverride,
    String? reasoningEffort,
    String? projectId,
  }) async {
    final raw = await _kanbanMap(
      KanbanTaskCreate(
        board: board,
        title: title,
        body: body,
        assignee: assignee,
        tenant: tenant,
        priority: priority,
        workspaceKind: workspaceKind,
        workspacePath: workspacePath,
        parents: parents,
        triage: triage,
        skills: skills,
        goalMode: goalMode,
        goalMaxTurns: goalMaxTurns,
        modelOverride: modelOverride,
        providerOverride: providerOverride,
        reasoningEffort: reasoningEffort,
        projectId: projectId,
      ),
    );
    final taskRaw =
        _rwPlan(
              () => rust_kb.rk2BoardUnwrap(
                kind: 1,
                nestedIsMap: raw['task'] is Map,
              ),
              () => raw['task'] is Map ? 1 : 0,
              1,
            ) ==
            1
        ? raw['task'] as Map
        : raw;
    final created = KanbanTaskCard.fromJson(taskRaw);
    _scheduleKanbanDispatchNudge(board);
    return (task: created, warning: raw['warning'] as String?);
  }

  Future<KanbanTaskCard> kanbanPatchTask({
    required String taskId,
    String? board,
    String? status,
    String? assignee,
    int? priority,
    String? title,
    String? body,
    String? result,
    String? blockReason,
    String? summary,
    String? modelOverride,
    String? providerOverride,
    bool clearModelOverride = false,
    String? reasoningEffort,
    bool clearReasoningEffort = false,
  }) async {
    final raw = await _kanbanMap(
      KanbanTaskPatch(
        taskId: taskId,
        board: board,
        status: status,
        assignee: assignee,
        priority: priority,
        title: title,
        body: body,
        result: result,
        blockReason: blockReason,
        summary: summary,
        modelOverride: modelOverride,
        providerOverride: providerOverride,
        clearModelOverride: clearModelOverride,
        reasoningEffort: reasoningEffort,
        clearReasoningEffort: clearReasoningEffort,
      ),
    );
    final taskRaw =
        _rwPlan(
              () => rust_kb.rk2BoardUnwrap(
                kind: 1,
                nestedIsMap: raw['task'] is Map,
              ),
              () => raw['task'] is Map ? 1 : 0,
              1,
            ) ==
            1
        ? raw['task'] as Map
        : raw;
    final updated = KanbanTaskCard.fromJson(taskRaw);
    _scheduleKanbanDispatchNudge(board);
    return updated;
  }

  Future<void> kanbanDeleteTask({required String taskId, String? board}) async {
    await _kanbanMap(KanbanTaskDelete(taskId: taskId, board: board));
    _scheduleKanbanDispatchNudge(board);
  }

  Future<List<KanbanBulkResult>> kanbanBulkUpdate({
    String? board,
    required List<String> ids,
    String? status,
    String? assignee,
    int? priority,
    bool? archive,
    bool? reclaimFirst,
  }) async {
    final raw = await _kanbanMap(
      KanbanTasksBulk(
        board: board,
        ids: ids,
        status: status,
        assignee: assignee,
        priority: priority,
        archive: archive,
        reclaimFirst: reclaimFirst,
      ),
    );
    _scheduleKanbanDispatchNudge(board);
    final results = raw['results'];
    final listGate = _rwPlan(
      () => rust_kb.rk2ListOrEmpty(kind: 2, listIsList: results is List),
      () => results is! List ? 1 : 2,
      2,
    );
    if (listGate == 1) return const [];
    return List.unmodifiable([
      for (final item in results as List)
        if (_rwPlan(
              () => rust_kb.rk2BulkResults(
                resultsIsList: true,
                itemIsMap: item is Map,
                idIsString: item is Map && item['id'] is String,
              ),
              () => item is Map && item['id'] is String ? 1 : 0,
              1,
            ) ==
            1)
          KanbanBulkResult(
            id: (item as Map)['id'] as String,
            ok: item['ok'] == true,
            error: item['error'] as String?,
          ),
    ]);
  }

  Future<void> kanbanAddComment({
    required String taskId,
    String? board,
    required String body,
  }) async {
    await _kanbanMap(
      KanbanTaskComment(taskId: taskId, board: board, body: body),
    );
  }

  Future<void> kanbanReassignTask({
    required String taskId,
    String? board,
    required String profile,
    bool reclaimFirst = true,
    String? reason,
  }) async {
    await _kanbanMap(
      KanbanTaskReassign(
        taskId: taskId,
        board: board,
        profile: profile,
        reclaimFirst: reclaimFirst,
        reason: reason,
      ),
    );
    _scheduleKanbanDispatchNudge(board);
  }

  Future<void> kanbanReclaimTask({
    required String taskId,
    String? board,
  }) async {
    await _kanbanMap(KanbanTaskReclaim(taskId: taskId, board: board));
    _scheduleKanbanDispatchNudge(board);
  }

  Future<KanbanTaskEstimate> kanbanEstimateTask({
    required String taskId,
    String? board,
  }) async {
    final raw = await _kanbanMap(
      KanbanTaskEstimateRequest(taskId: taskId, board: board),
    );
    return KanbanTaskEstimate.fromJson(raw);
  }

  Future<KanbanTaskEstimate> kanbanEstimateDraft({
    required String title,
    String? body,
  }) async {
    final raw = await _kanbanMap(KanbanDraftEstimate(title: title, body: body));
    return KanbanTaskEstimate.fromJson(raw);
  }

  Future<KanbanDecomposeOutcome> kanbanDecomposeTask({
    required String taskId,
    String? board,
  }) async {
    final raw = await _kanbanMap(
      KanbanTaskDecompose(taskId: taskId, board: board),
    );
    final outcome = KanbanDecomposeOutcome.fromJson(raw);
    // Nothing changed on a refusal, so there is nothing to dispatch.
    final nudgeGate = _rwPlan(
      () => rust_kb.rk2NudgeGate(isDecompose: true, ok: outcome.ok),
      () => outcome.ok ? 1 : 0,
      1,
    );
    if (nudgeGate == 1) _scheduleKanbanDispatchNudge(board);
    return outcome;
  }

  Future<bool> kanbanAddLink({
    String? board,
    required String parentId,
    required String childId,
  }) async {
    final raw = await _kanbanMap(
      KanbanLinkAdd(board: board, parentId: parentId, childId: childId),
    );
    _scheduleKanbanDispatchNudge(board);
    return raw['gated'] == true;
  }

  Future<bool> kanbanRemoveLink({
    String? board,
    required String parentId,
    required String childId,
  }) async {
    final raw = await _kanbanMap(
      KanbanLinkRemove(board: board, parentId: parentId, childId: childId),
    );
    _scheduleKanbanDispatchNudge(board);
    return raw['ok'] == true;
  }

  Future<KanbanAttachmentRecord> kanbanUploadAttachment({
    required String taskId,
    String? board,
    required String filename,
    required Uint8List bytes,
  }) => _withOwner(() async {
    final raw = await _owner._dashboard.uploadKanbanAttachment(
      taskId: taskId,
      board: board,
      filename: filename,
      bytes: bytes,
      check: checkCurrent,
    );
    final att =
        _rwPlan(
              () => rust_kb.rk2BoardUnwrap(
                kind: 2,
                nestedIsMap: raw['attachment'] is Map,
              ),
              () => raw['attachment'] is Map ? 1 : 0,
              1,
            ) ==
            1
        ? raw['attachment'] as Map
        : raw;
    return KanbanAttachmentRecord.fromJson(att);
  });

  /// Opens a fenced live `/api/plugins/kanban/events` stream for [board] from
  /// [since]. Returns null when the host refuses WebSocket upgrades or in
  /// widget tests without real sockets so callers keep their polling loop.
  ///
  /// This is the reusable public subscription the chat dock reuses in place of
  /// the board's private `_bindRealtime` path: callers keep their own cursor
  /// and cancel via the returned subscription's `cancel()`. The returned
  /// subscription is not bound to any widget lifetime.
  Future<StreamSubscription<KanbanEventsFrame>?> watchKanbanEvents({
    String? board,
    required int since,
    required void Function(KanbanEventsFrame frame) onFrame,
    void Function()? onClosed,
  }) async {
    final entryGate = _rwPlan(
      () => rust_kb.rk2WatchEntry(
        phase: 0,
        isCurrent: isCurrent,
        socketOpened: false,
      ),
      () => !isCurrent ? 0 : 1,
      1,
    );
    if (entryGate == 0) return null;
    try {
      final socket = await _owner._dashboard.openKanbanEventsSocket(
        board: board,
        since: since,
        check: checkCurrent,
      );
      late StreamSubscription<dynamic> inner;
      inner = socket.listen(
        (data) {
          final current = isCurrent;
          if (!current) {
            final frameGate = _rwPlan(
              () => rust_kb.rk2WatchFrame(
                isCurrent: false,
                dataIsString: false,
                decodedIsMap: false,
                gateOk: false,
              ),
              () => 1,
              2,
            );
            if (frameGate == 1) {
              unawaited(socket.close(WebSocketStatus.normalClosure));
            }
            return;
          }
          if (data is! String) return;
          try {
            final decoded = jsonDecode(data);
            if (decoded is! Map) return;
            final cursor = (decoded['cursor'] as num?)?.toInt();
            final rawEvents = decoded['events'];
            final gate = _kbCode(
              () => rust_kb.rkEventsGateCode(
                hasCursor: cursor != null,
                eventsIsList: rawEvents is List,
              ),
            );
            final gateOk = gate != null && gate >= 0
                ? gate != 0
                : cursor != null && rawEvents is List;
            final frameGate = _rwPlan(
              () => rust_kb.rk2WatchFrame(
                isCurrent: true,
                dataIsString: true,
                decodedIsMap: true,
                gateOk: gateOk,
              ),
              () => gateOk ? 2 : 0,
              2,
            );
            if (frameGate != 2) {
              return;
            }
            onFrame(
              KanbanEventsFrame(
                events: List.unmodifiable([
                  for (final item in rawEvents)
                    if (item is Map) KanbanEventRecord.fromJson(item),
                ]),
                cursor: cursor!,
              ),
            );
          } catch (_) {}
        },
        onDone: () => onClosed?.call(),
        onError: (_) => onClosed?.call(),
        cancelOnError: true,
      );
      return _KanbanSocketSubscription(socket, inner);
    } catch (_) {
      final refusedGate = _rwPlan(
        () => rust_kb.rk2WatchEntry(
          phase: 1,
          isCurrent: isCurrent,
          socketOpened: false,
        ),
        () => 0,
        1,
      );
      if (refusedGate == 0) return null;
      return null;
    }
  }
}

class _KanbanSocketSubscription
    implements StreamSubscription<KanbanEventsFrame> {
  _KanbanSocketSubscription(this._socket, this._inner);
  final WebSocket _socket;
  final StreamSubscription<dynamic> _inner;

  @override
  Future<void> cancel() async {
    await _inner.cancel();
    try {
      await _socket.close(WebSocketStatus.normalClosure);
    } catch (_) {}
  }

  @override
  bool get isPaused => _inner.isPaused;
  @override
  void onData(void Function(KanbanEventsFrame data)? handleData) {}
  @override
  void onDone(void Function()? handleDone) => _inner.onDone(handleDone);
  @override
  void onError(Function? handleError) => _inner.onError(handleError);
  @override
  void pause([Future<void>? resumeSignal]) => _inner.pause(resumeSignal);
  @override
  void resume() => _inner.resume();
  @override
  Future<E> asFuture<E>([E? futureValue]) => _inner.asFuture<E>(futureValue);
}
