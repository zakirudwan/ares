part of 'remote_workspace.dart';

/// Tier 6 (integrate20): wrong-type wire fields degrade to
/// null/default instead of throwing and killing the whole
/// board/room snapshot (one malformed card/member).
String? _rwStr(Object? v) => v is String ? v : null;

/// Tier 9 (integrate23): also cap at the exact-integer range
/// (2^53-1); an absurd revision/seq/cursor is no authority, so it
/// degrades to the caller's default like a non-finite value.
/// Tier 17 (integrate31 F1): ids/cursors/counts are non-negative exact
/// integers. Fractional or negative numbers decline (null) instead of
/// truncating or travelling backwards. Integral JSON doubles (20.0) are
/// accepted as their exact integer value (20), matching JSON's one number
/// type while rejecting 20.5.
int? _rwInt(Object? v) {
  if (v is! num || !v.isFinite || v < 0 || v > 9007199254740991) {
    return null;
  }
  if (v is int) return v;
  if (v != v.truncateToDouble()) return null;
  return v.toInt();
}

/// Tier 7 (integrate21): identity fields never stringify a map/list/
/// bool into a fabricated id; a String id is capped at 1024 (overlong
/// degrades to the caller's default), a finite number keeps its
/// historic string form.
String? _rwId(Object? v) => switch (v) {
  String s when s.length <= 1024 => s,
  num n when n.isFinite => n.toString(),
  _ => null,
};

/// Record-default mask from Rust (bit0 primary default, bit1 secondary);
/// the fallback mask is the verbatim Dart presence logic at the call site.
int _rk2Defaults(int kind, bool aPresent, bool bPresent, int fallbackMask) =>
    _rwPlan(
      () => rust_kb.rk2RecordDefaults(
        kind: kind,
        aPresent: aPresent,
        bPresent: bPresent,
      ),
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

/// Manual card transitions permitted by `hermes_cli/kanban_workflow.py`.
/// Rust-only (`rust/src/api/kanban.rs`); the Dart switch twin was
/// deleted with the fallback. Targets validated against the workflow
/// columns plus archived-done set before any caller side effect.
List<String> kanbanAllowedManualTargets(String status) {
  if (_rwUnpairedSurrogate(status)) {
    // Status ber-surrogate tak berpasangan = status tak dikenal.
    return const ['triage', 'todo', 'ready'];
  }
  final targets = _rwPlanCall(
    () => rust_kanban.kanbanAllowedManualTargets(status: status),
  );
  const allowed = {
    'triage',
    'todo',
    'scheduled',
    'ready',
    'running',
    'blocked',
    'review',
    'done',
  };
  if (targets.isEmpty ||
      targets.length > 7 ||
      targets.any((t) => !allowed.contains(t)) ||
      targets.toSet().length != targets.length) {
    throw _RwPlanError('kanbanAllowedManualTargets payload');
  }
  return targets;
}

/// Drag-locked workflow columns, Rust-only; Dart set twin deleted.
bool kanbanDragLocked(String column) {
  if (_rwUnpairedSurrogate(column)) return false;
  return _rwPlanCall(() => rust_kanban.kanbanDragLocked(column: column));
}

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

  int get activeWorkCount => _kbCount(
    () => rust_kb.rkActiveCount(
      running: counts['running'] ?? 0,
      ready: counts['ready'] ?? 0,
    ),
    (counts['running'] ?? 0) + (counts['ready'] ?? 0),
    (counts['running'] ?? 0) + (counts['ready'] ?? 0),
  );

  factory KanbanBoardMeta.fromJson(Map raw) {
    final rawCounts = raw['counts'];
    // Integrate40: counts are cardinalities; fractional/negative/absurd
    // entries drop per-entry via _rwInt instead of truncating.
    final counts = <String, int>{};
    if (rawCounts is Map) {
      for (final entry in rawCounts.entries) {
        final n = _rwInt(entry.value);
        if (_rwPlan(
                  () => rust_kb.rk2CountsEntry(
                    countsIsMap: true,
                    keyIsString: entry.key is String,
                    valueIsNum: n != null,
                  ),
                  1,
                ) ==
                1 &&
            n != null) {
          counts[entry.key as String] = n;
        }
      }
    }
    final rawSlug = _rwStr(raw['slug']);
    final rawName = _rwStr(raw['name']);
    final slugTrimmed = (rawSlug ?? 'default').trim();
    final nameTrimmed = (rawName ?? slugTrimmed).trim();
    final identity = _kbCode(
      () => rust_kb.rkBoardIdentityCode(
        hasSlug: rawSlug != null,
        slugTrimmedEmpty: rawSlug != null && slugTrimmed.isEmpty,
        hasName: rawName != null,
        nameTrimmedEmpty: nameTrimmed.isEmpty,
      ),
      3,
    );
    final slug = identity ~/ 2 == 0 ? 'default' : slugTrimmed;
    final name = identity % 2 == 1 ? slug : nameTrimmed;
    return KanbanBoardMeta(
      slug: slug,
      name: name,
      description: _rwStr(raw['description']) ?? '',
      icon: _rwStr(raw['icon']),
      color: _rwStr(raw['color']),
      defaultWorkdir: _rwStr(raw['default_workdir']),
      projectId: _rwStr(raw['project_id']),
      projectName: _rwStr(raw['project_name']),
      isCurrent: raw['is_current'] == true,
      counts: Map.unmodifiable(counts),
      total: _rwInt(raw['total']) ?? 0,
      defaultWorkspaceKind: _rwStr(raw['default_workspace_kind']) ?? 'scratch',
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
      skillsTrimmed.length,
    );
    final skills = [for (final i in skillsPlan) skillsTrimmed[i]];
    final assigneeRaw = _rwStr(raw['assignee']);
    final assigneeTrimmed = assigneeRaw?.trim();
    final assigneeCode = _kbCode(
      () => rust_kb.rkCleanCode(
        hasValue: assigneeRaw != null,
        trimmedEmpty: assigneeTrimmed?.isEmpty ?? false,
      ),
      1,
    );
    final assignee = assigneeCode == 1 ? assigneeTrimmed : null;
    final session = raw['session_id'];
    final sessionTrimmed = session is String ? session.trim() : null;
    final sessionCode = _kbCode(
      () => rust_kb.rkCleanCode(
        hasValue: session is String,
        trimmedEmpty: sessionTrimmed?.isEmpty ?? false,
      ),
      1,
    );
    final archivedCode = _kbCode(
      () => rust_kb.rkArchivedCode(
        archived: raw['archived'] == true,
        statusIsArchived: raw['status'] == 'archived',
      ),
      1,
    );
    return KanbanTaskCard(
      id: _rwId(raw['id']) ?? '',
      title: _rwStr(raw['title']) ?? '',
      status: _rwStr(raw['status']) ?? 'todo',
      body: _rwStr(raw['body']) ?? '',
      assignee: assignee,
      tenant: _rwStr(raw['tenant']),
      priority: _rwInt(raw['priority']) ?? 0,
      workspaceKind: _rwStr(raw['workspace_kind']),
      workspacePath: _rwStr(raw['workspace_path']),
      projectId: _rwStr(raw['project_id']),
      skills: List.unmodifiable(skills),
      goalMode: raw['goal_mode'] == true,
      goalMaxTurns: _rwInt(raw['goal_max_turns']),
      modelOverride: _rwStr(raw['model_override']),
      providerOverride: _rwStr(raw['provider_override']),
      reasoningEffort: _rwStr(raw['reasoning_effort']),
      result: _rwStr(raw['result']),
      blockReason: _rwStr(raw['block_reason']),
      completionContract: _rwStr(raw['completion_contract']),
      lastFailureError: _rwStr(raw['last_failure_error']),
      currentRunId: _rwInt(raw['current_run_id']),
      currentRunStartedAt: _rwInt(raw['current_run_started_at']),
      createdAt: _rwInt(raw['created_at']),
      startedAt: _rwInt(raw['started_at']),
      completedAt: _rwInt(raw['completed_at']),
      archived: archivedCode == 1,
      parentCount: _rwInt(raw['parent_count']) ?? 0,
      openParentCount: _rwInt(raw['open_parent_count']) ?? 0,
      childCount: _rwInt(raw['child_count']) ?? 0,
      sessionId: sessionCode == 1 ? sessionTrimmed : null,
    );
  }
}

class KanbanColumn {
  const KanbanColumn({required this.name, required this.tasks});
  final String name;
  final List<KanbanTaskCard> tasks;

  bool get isDragLocked => kanbanDragLocked(name);

  String get label {
    if (_rwUnpairedSurrogate(name)) return name;
    final label = _rwPlanCall(
      () => rust_kanban.kanbanColumnLabel(column: name),
    );
    if (label == null) return name;
    // Label sah: kapitalisasi kolom workflow; selain itu payload rusak.
    const labels = {
      'Triage',
      'Todo',
      'Scheduled',
      'Ready',
      'Running',
      'Blocked',
      'Review',
      'Done',
    };
    if (!labels.contains(label)) {
      throw _RwPlanError('kanbanColumnLabel payload');
    }
    return label;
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
    var expected = 0;
    for (final column in columns) {
      if (column.name == 'running' || column.name == 'ready') {
        expected += column.tasks.length;
      }
    }
    return _kbCount(
      () => rust_kb.rkSnapshotActiveCount(
        isActive: [
          for (final column in columns)
            column.name == 'running' || column.name == 'ready',
        ],
        lengths: Int64List.fromList([
          for (final column in columns) column.tasks.length,
        ]),
      ),
      expected,
      expected,
    );
  }

  List<KanbanTaskCard> get allTasks => [
    for (final col in columns) ...col.tasks,
  ];

  factory KanbanBoardSnapshot.fromJson(Map raw) {
    final rawCols = raw['columns'];
    final byName = <String, List<KanbanTaskCard>>{};
    final wireNames = <String>[];
    final seenNames = <String>{};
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
          7,
        );
        if (rowMask & 1 == 0) continue;
        final name = (entry as Map)['name'] as String;
        // Integrate31 F3: a duplicate column name declines the whole
        // snapshot instead of silently overwriting the first column's
        // tasks. Other malformed siblings still drop per Tier 6.
        if (!seenNames.add(name)) {
          throw KbPlanError('kanban snapshot duplicate column: $name');
        }
        wireNames.add(name);
        final rawTasks = entry['tasks'];
        final tasks = <KanbanTaskCard>[
          if (rowMask & 4 != 0)
            for (final item in rawTasks as List)
              if (item is Map) KanbanTaskCard.fromJson(item),
        ];
        byName[name] = List.unmodifiable(tasks);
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
        orderPlan.length == 8 + extraCount &&
        orderPlan.sublist(0, 8).join(',') == '-8,-7,-6,-5,-4,-3,-2,-1' &&
        _kbIndicesValid(orderPlan.sublist(8), wireNames.length) &&
        orderPlan.sublist(8).every((i) => !isWorkflow[i]);
    if (!orderValid) {
      throw KbPlanError('kanban snapshot order plan malformed: $orderPlan');
    }
    final columns = <KanbanColumn>[
      for (final slot in orderPlan)
        KanbanColumn(
          name: slot < 0 ? kanbanWorkflowColumns[slot + 8] : wireNames[slot],
          tasks:
              byName[slot < 0
                  ? kanbanWorkflowColumns[slot + 8]
                  : wireNames[slot]] ??
              const [],
        ),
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
      latestEventId: _rwInt(raw['latest_event_id']) ?? 0,
      now: _rwInt(raw['now']) ?? 0,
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
      author: defaults & 1 != 0
          ? 'unknown'
          : _rwStr(raw['author']) ?? 'unknown',
      body: _rwStr(raw['body']) ?? '',
      createdAt: _rwInt(raw['created_at']) ?? 0,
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
      id: _rwInt(raw['id']) ?? 0,
      profile: defaults & 1 != 0 ? '' : _rwStr(raw['profile']) ?? '',
      status: defaults & 2 != 0 ? '' : _rwStr(raw['status']) ?? '',
      outcome: _rwStr(raw['outcome']),
      summary: _rwStr(raw['summary']),
      error: _rwStr(raw['error']),
      startedAt: _rwInt(raw['started_at']),
      endedAt: _rwInt(raw['ended_at']),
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
      id: _rwInt(raw['id']),
      taskId: defaults & 2 != 0 ? null : _rwId(raw['task_id']),
      kind: defaults & 1 != 0 ? 'event' : _rwStr(raw['kind']) ?? 'event',
      payload: raw['payload'],
      createdAt: _rwInt(raw['created_at']) ?? 0,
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
      id: _rwId(raw['id']) ?? '',
      title: defaults & 1 != 0
          ? _rwId(raw['id']) ?? ''
          : _rwStr(raw['title']) ?? '',
      status: defaults & 2 != 0 ? 'todo' : _rwStr(raw['status']) ?? 'todo',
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
      id: defaults & 2 != 0 ? '' : _rwId(raw['id']) ?? '',
      filename: defaults & 1 != 0 ? '' : _rwStr(raw['filename']) ?? '',
      size: _rwInt(raw['size']) ?? 0,
      contentType: _rwStr(raw['content_type']),
      uploadedBy: _rwStr(raw['uploaded_by']),
      storedPath: _rwStr(raw['stored_path']),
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
      kind: defaults & 1 != 0
          ? 'diagnostic'
          : _rwStr(raw['kind']) ?? 'diagnostic',
      severity: defaults & 2 != 0
          ? 'warning'
          : _rwStr(raw['severity']) ?? 'warning',
      title: _rwStr(raw['title']) ?? '',
      detail: _rwStr(raw['detail']) ?? '',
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
    trimmed.length,
  );
  return [for (final i in plan) trimmed[i]];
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
      taskId: defaults & 1 != 0 ? '' : _rwId(raw['task_id']) ?? '',
      exists: raw['exists'] == true,
      sizeBytes: _rwInt(raw['size_bytes']) ?? 0,
      content: _rwStr(raw['content']) ?? '',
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
      name: defaults & 1 != 0 ? 'default' : _rwStr(raw['name']) ?? 'default',
      isDefault: raw['is_default'] == true,
      model: _rwStr(raw['model']),
      provider: _rwStr(raw['provider']),
      description: defaults & 2 != 0 ? '' : _rwStr(raw['description']) ?? '',
      descriptionAuto: raw['description_auto'] == true,
      skillCount: _rwInt(raw['skill_count']) ?? 0,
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
    id: _rwId(raw['id']) ?? '',
    slug: _rwId(raw['slug']) ?? '',
    name: _rwStr(raw['name']) ?? '',
    primaryPath: _rwStr(raw['primary_path']),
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
        1,
      );
      return code == 1 ? trimmed : null;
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
    estTokens: _rwInt(raw['est_tokens']),
    complexity: _rwStr(raw['complexity']),
    rationale: _rwStr(raw['rationale']),
    model: _rwStr(raw['model']),
    reason: _rwStr(raw['reason']),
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
    spawnedCount: _kbCount(
      () => rust_kb.rkSpawnedCount(
        isList: raw['spawned'] is List,
        len: raw['spawned'] is List ? (raw['spawned'] as List).length : 0,
      ),
      raw['spawned'] is List ? (raw['spawned'] as List).length : 0,
      raw['spawned'] is List ? (raw['spawned'] as List).length : 0,
    ),
    promoted: _rwInt(raw['promoted']) ?? 0,
    reclaimed: _rwInt(raw['reclaimed']) ?? 0,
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
        1,
      );
      return code == 1 ? trimmed : null;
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
      idStrings.length,
    );
    return KanbanDecomposeOutcome(
      ok: raw['ok'] == true,
      fanout: raw['fanout'] == true,
      childIds: List.unmodifiable([for (final i in childPlan) idStrings[i]]),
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
      2,
    );
    if (code == 1) current.add(slug);
    if (code == 2) current.removeAt(slugIndex);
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
      1,
    );
    if (code == 0) return Future.value();
    current.removeAt(fromIndex);
    current.insert(toIndex, slug);
    return _prefs.setStringList('$_scope.pinnedBoards', current);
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
                    2,
                  ) &
                  2 !=
              0)
            KanbanBoardMeta.fromJson(item as Map),
      ]),
      current: (_rwStr(raw['current']) ?? 'default').trim(),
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
      1,
    );
    return gate == 1 ? _rwStr((result as Map)['new_path']) : null;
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
      1,
    );
    if (exportGate == 0) {
      _fail(WorkspaceFailure.invalid);
    }
    return (
      board: _rwId(raw['board']) ?? slug,
      archive: archive as String,
      size: _rwInt(raw['size']) ?? 0,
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
      1,
    );
    if (importGate == 0) {
      _fail(WorkspaceFailure.invalid);
    }
    return (
      board: board as String,
      name: _rwStr(raw['name']) ?? board,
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
    return _rwStr(raw['description']) ?? description;
  }

  Future<({bool ok, String description, String? reason})>
  kanbanDescribeProfileAuto(String name) async {
    final raw = await _kanbanMap(KanbanProfileDescribeAuto(name));
    return (
      ok: raw['ok'] == true,
      description: _rwStr(raw['description']) ?? '',
      reason: _rwStr(raw['reason']),
    );
  }

  Future<List<KanbanProjectEntry>> kanbanProjects() async {
    final raw = await _kanbanMap(const KanbanProjectsRead());
    final list = raw['projects'];
    final listGate = _rwPlan(
      () => rust_kb.rk2ListOrEmpty(kind: 1, listIsList: list is List),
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
              1,
            ) ==
            1
        ? raw['task'] as Map
        : raw;
    final created = KanbanTaskCard.fromJson(taskRaw);
    _scheduleKanbanDispatchNudge(board);
    return (task: created, warning: _rwStr(raw['warning']));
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
              1,
            ) ==
            1)
          KanbanBulkResult(
            id: (item as Map)['id'] as String,
            ok: item['ok'] == true,
            error: _rwStr(item['error']),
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
            final cursor = _rwInt(decoded['cursor']);
            final rawEvents = decoded['events'];
            final gate = _kbCode(
              () => rust_kb.rkEventsGateCode(
                hasCursor: cursor != null,
                eventsIsList: rawEvents is List,
              ),
              1,
            );
            final gateOk = gate != 0;
            final frameGate = _rwPlan(
              () => rust_kb.rk2WatchFrame(
                isCurrent: true,
                dataIsString: true,
                decodedIsMap: true,
                gateOk: gateOk,
              ),
              2,
            );
            if (frameGate != 2) {
              return;
            }
            // Strict whole-frame gate (integrate31 F1): every sibling must
            // be a Map, and any present id must be an exact non-negative
            // integer no greater than the frame cursor. One malformed
            // sibling declines the whole frame before onFrame, so the
            // caller's cursor cannot advance and no partial batch is
            // written. An absent id stays a valid id-less event.
            final frameCursor = cursor!;
            final events = <KanbanEventRecord>[];
            final eventIds = <int>{};
            for (final item in rawEvents as List) {
              if (item is! Map) return;
              if (item.containsKey('id')) {
                final eventId = _rwInt(item['id']);
                if (eventId == null ||
                    eventId > frameCursor ||
                    !eventIds.add(eventId)) {
                  return;
                }
              }
              events.add(KanbanEventRecord.fromJson(item));
            }
            onFrame(
              KanbanEventsFrame(
                events: List.unmodifiable(events),
                cursor: frameCursor,
              ),
            );
          } on KbPlanError {
            rethrow;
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
