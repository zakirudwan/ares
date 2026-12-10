import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';

import '../controllers/delegated_task_controller.dart';
import '../services/delegated_task_history.dart';
import '../l10n/l10n.dart';
import '../render/rich_transcript.dart';
import 'markdown_code_block.dart';
import 'background_report_card.dart';
import 'delegated_task_labels.dart';
import 'markdown_link_handler.dart';

import '../../src/rust/api/delegated_task_timeline.dart' as rust_dtt;
import '../../src/rust/frb_generated.dart' show RustLib;

bool _dttBool(bool Function() c, bool Function() f) {
  try {
    return c();
  } catch (_) {
    _noteDtt();
    return f();
  }
}

int _dttInt(int Function() c, int Function() f) {
  try {
    return c();
  } catch (_) {
    _noteDtt();
    return f();
  }
}

bool _dttInit = false;
void _noteDtt() {
  if (!_dttInit) {
    _dttInit = true;
    RustLib.init().catchError((_) {});
  }
}

/// A modal route keeps the parent chat, composer and scroll controller mounted.
Future<void> showDelegatedTaskTimeline(
  BuildContext context,
  DelegatedTaskController controller,
) {
  if (_dttInt(
        () => rust_dtt.dttRouteCode(
          widthGe700: MediaQuery.sizeOf(context).width >= 700,
        ),
        () => MediaQuery.sizeOf(context).width >= 700 ? 0 : 1,
      ) ==
      0) {
    return showDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog(
        child: SizedBox(
          width: 840,
          height: MediaQuery.sizeOf(dialogContext).height * .9,
          child: DelegatedTaskTimeline(controller: controller),
        ),
      ),
    );
  }
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (sheetContext) => SizedBox(
      height: MediaQuery.sizeOf(sheetContext).height * .9,
      child: DelegatedTaskTimeline(controller: controller),
    ),
  );
}

class DelegatedTaskTimeline extends StatefulWidget {
  const DelegatedTaskTimeline({required this.controller, super.key});
  final DelegatedTaskController controller;
  @override
  State<DelegatedTaskTimeline> createState() => _DelegatedTaskTimelineState();
}

class _DelegatedTaskTimelineState extends State<DelegatedTaskTimeline>
    with WidgetsBindingObserver {
  DelegatedTaskController get controller => widget.controller;
  final _scrollController = ScrollController();
  final _backgroundReportExpansions = <int, bool>{};
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    controller.addListener(_changed);
    controller.setForeground(
      _dttBool(
        () => rust_dtt.dttForegroundInitial(
          lifecycleNull: WidgetsBinding.instance.lifecycleState == null,
          resumed:
              WidgetsBinding.instance.lifecycleState ==
              AppLifecycleState.resumed,
        ),
        () =>
            WidgetsBinding.instance.lifecycleState == null ||
            WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed,
      ),
    );
    controller.start();
  }

  void _changed() {
    if (_dttBool(
      () => rust_dtt.dttChangedApply(mounted: mounted),
      () => mounted,
    )) {
      setState(() {});
    }
  }

  @override
  void didUpdateWidget(covariant DelegatedTaskTimeline oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_dttBool(
      () => rust_dtt.dttControllerSwapped(
        identical: identical(oldWidget.controller, controller),
      ),
      () => !identical(oldWidget.controller, controller),
    )) {
      return;
    }
    oldWidget.controller.removeListener(_changed);
    oldWidget.controller.dispose();
    _backgroundReportExpansions.clear();
    controller.addListener(_changed);
    controller.setForeground(
      _dttBool(
        () => rust_dtt.dttForegroundInitial(
          lifecycleNull: WidgetsBinding.instance.lifecycleState == null,
          resumed:
              WidgetsBinding.instance.lifecycleState ==
              AppLifecycleState.resumed,
        ),
        () =>
            WidgetsBinding.instance.lifecycleState == null ||
            WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed,
      ),
    );
    controller.start();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) =>
      controller.setForeground(
        _dttBool(
          () => rust_dtt.dttForegroundLifecycle(
            resumed: state == AppLifecycleState.resumed,
          ),
          () => state == AppLifecycleState.resumed,
        ),
      );
  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    controller.removeListener(_changed);
    controller.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final task = controller.task;
    final transcript = parseTaskTranscript(controller.rows);
    return SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 8, 4),
            child: Row(
              children: [
                const Icon(Icons.account_tree_outlined),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    context.l10n.task_timeline,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                IconButton(
                  tooltip: context.l10n.task_refresh_history,
                  onPressed:
                      _dttBool(
                        () => rust_dtt.dttRefreshEnabled(
                          loading: controller.loading,
                          loadingOlder: controller.loadingOlder,
                          childPresent: task.childSessionId != null,
                        ),
                        () =>
                            !controller.loading &&
                            !controller.loadingOlder &&
                            task.childSessionId != null,
                      )
                      ? () => unawaited(controller.refresh())
                      : null,
                  icon: const Icon(Icons.refresh),
                ),
                TextButton.icon(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close),
                  label: Text(context.l10n.close),
                ),
              ],
            ),
          ),

          if (_dttBool(
            () => rust_dtt.dttProgressShown(
              loading: controller.loading,
              loadingOlder: controller.loadingOlder,
            ),
            () => controller.loading || controller.loadingOlder,
          ))
            const LinearProgressIndicator(),
          const Divider(height: 1),
          Expanded(
            child: ListView(
              controller: _scrollController,
              key: PageStorageKey(('task-timeline-scroll', controller)),
              padding: const EdgeInsets.all(12),
              children: [
                _identity(context),
                if (_dttBool(
                  () => rust_dtt.dttPreviewShown(
                    present: task.livePreview != null,
                  ),
                  () => task.livePreview != null,
                ))
                  Card(
                    child: ExpansionTile(
                      key: PageStorageKey('task-preview-${task.id}'),
                      title: Text(context.l10n.task_live_preview),
                      subtitle: Text(context.l10n.task_preview_explanation),
                      children: [
                        Padding(
                          padding: const EdgeInsets.all(12),
                          child: SelectableText(
                            '${_dttBool(() => rust_dtt.dttPreviewKindFallback(present: task.previewKind != null), () => task.previewKind == null) ? context.l10n.task_preview : task.previewKind}\n${task.livePreview}',
                            key: PageStorageKey('task-preview-text-${task.id}'),
                          ),
                        ),
                      ],
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: Text(context.l10n.task_recorded_history),
                ),
                if (_dttBool(
                  () => rust_dtt.dttLimitationShown(
                    present: controller.limitation != null,
                  ),
                  () => controller.limitation != null,
                ))
                  _notice(
                    taskHistoryProblemLabel(
                      context.l10n,
                      controller.limitation!,
                    ),
                  ),
                if (_dttBool(
                  () => rust_dtt.dttUnavailableShown(
                    present: controller.unavailable != null,
                  ),
                  () => controller.unavailable != null,
                ))
                  _notice(
                    taskHistoryProblemLabel(
                      context.l10n,
                      controller.unavailable!,
                    ),
                  ),
                if (_dttBool(
                  () =>
                      rust_dtt.dttErrorShown(present: controller.error != null),
                  () => controller.error != null,
                ))
                  _notice(
                    taskHistoryProblemLabel(context.l10n, controller.error!),
                  ),
                if (_dttBool(
                  () => rust_dtt.dttRetryShown(
                    unavailable: controller.unavailable != null,
                    error: controller.error != null,
                  ),
                  () =>
                      controller.unavailable != null ||
                      controller.error != null,
                ))
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      onPressed:
                          _dttBool(
                            () => rust_dtt.dttRetryEnabled(
                              loading: controller.loading,
                            ),
                            () => !controller.loading,
                          )
                          ? () => unawaited(controller.refresh())
                          : null,
                      child: Text(context.l10n.retry),
                    ),
                  ),
                if (_dttBool(
                  () => rust_dtt.dttLoadingHistoryShown(
                    hasRead: controller.hasRead,
                    loading: controller.loading,
                  ),
                  () => !controller.hasRead && controller.loading,
                ))
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(context.l10n.task_loading_history),
                  ),
                if (_dttBool(
                  () => rust_dtt.dttEmptyHistoryShown(
                    hasRead: controller.hasRead,
                    transcriptCount: transcript.length,
                    limitationPresent: controller.limitation != null,
                  ),
                  () =>
                      controller.hasRead &&
                      transcript.isEmpty &&
                      controller.limitation == null,
                ))
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(context.l10n.task_empty_history),
                  ),
                if (_dttBool(
                  () =>
                      rust_dtt.dttLoadOlderShown(hasOlder: controller.hasOlder),
                  () => controller.hasOlder,
                ))
                  Align(
                    alignment: Alignment.centerLeft,
                    child: OutlinedButton(
                      onPressed:
                          _dttBool(
                            () => rust_dtt.dttLoadOlderEnabled(
                              loading: controller.loading,
                              loadingOlder: controller.loadingOlder,
                            ),
                            () =>
                                !controller.loading && !controller.loadingOlder,
                          )
                          ? () => unawaited(controller.loadOlder())
                          : null,
                      child: Text(context.l10n.task_load_older),
                    ),
                  ),
                for (final row in transcript)
                  if (_dttInt(
                        () => rust_dtt.dttRowBranchCode(
                          reportPresent: row.backgroundReport != null,
                        ),
                        () => row.backgroundReport != null ? 0 : 1,
                      ) ==
                      0)
                    BackgroundReportCard(
                      // Expansion's bool must not share the list's double
                      // scroll-offset PageStorage entry during lazy eviction.
                      key: PageStorageKey('task-background-${row.id}'),
                      report: row.backgroundReport!,
                      initiallyExpanded: _dttBool(
                        () => rust_dtt.dttExpansionInitial(
                          present: _backgroundReportExpansions[row.id] != null,
                          value: _backgroundReportExpansions[row.id] ?? false,
                        ),
                        () => _backgroundReportExpansions[row.id] ?? false,
                      ),
                      onExpansionChanged: (expanded) {
                        _backgroundReportExpansions.remove(row.id);
                        _backgroundReportExpansions[row.id] = expanded;
                        if (_dttBool(
                          () => rust_dtt.dttExpansionEvict(
                            countAfterInsert:
                                _backgroundReportExpansions.length,
                          ),
                          () => _backgroundReportExpansions.length > 128,
                        )) {
                          _backgroundReportExpansions.remove(
                            _backgroundReportExpansions.keys.first,
                          );
                        }
                      },
                    )
                  else
                    _TranscriptRow(
                      key: ValueKey('task-row-${row.id}'),
                      row: row,
                    ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _notice(String text) =>
      Padding(padding: const EdgeInsets.all(12), child: SelectableText(text));

  // Keep unabridged opaque identities inside the scrollable, not in a fixed
  // header that can overflow a small phone or a large accessibility text size.
  Widget _identity(BuildContext context) {
    final task = controller.task;
    return Padding(
      padding: const EdgeInsets.all(4),
      child: SelectionArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              delegatedTaskGoal(context.l10n, task),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            Text(
              context.l10n.task_status(delegatedTaskStatus(context.l10n, task)),
            ),
            if (_dttBool(
              () => rust_dtt.dttModelShown(present: task.model != null),
              () => task.model != null,
            ))
              Text(task.model!),
            if (_dttBool(
              () => rust_dtt.dttDetailShown(
                present: task.detail != null,
                eqLivePreview: task.detail == task.livePreview,
              ),
              () => task.detail != null && task.detail != task.livePreview,
            ))
              Text(task.detail!),
            Text(context.l10n.task_identity(task.id)),
            if (_dttBool(
              () => rust_dtt.dttChildSessionShown(
                present: task.childSessionId != null,
              ),
              () => task.childSessionId != null,
            ))
              Text(
                context.l10n.task_stored_session(
                  _dttBool(
                        () => rust_dtt.dttCanonicalFallback(
                          present: controller.canonicalSessionId != null,
                        ),
                        () => controller.canonicalSessionId == null,
                      )
                      ? task.childSessionId!
                      : controller.canonicalSessionId!,
                ),
              ),
            if (_dttBool(
              () => rust_dtt.dttDelegationShown(
                present: task.delegationId != null,
              ),
              () => task.delegationId != null,
            ))
              Text(context.l10n.task_delegation(task.delegationId!)),
            Text(context.l10n.task_read_only_notice),
          ],
        ),
      ),
    );
  }
}

class _TranscriptRow extends StatelessWidget {
  const _TranscriptRow({required this.row, super.key});
  final TaskTranscriptRow row;
  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              context.l10n.task_row_label(
                row.id,
                taskTranscriptRole(context.l10n, row.role),
              ),
              style: Theme.of(context).textTheme.labelMedium,
            ),
            for (var i = 0; i < row.reasoning.length; i++)
              _detail(
                'reasoning:${row.id}:${row.reasoningKeys[i]}',
                context.l10n.reasoning,
                row.reasoning[i],
              ),
            if (_dttBool(
              () => rust_dtt.dttRowTextShown(
                eqTool: row.role == 'tool',
                trimmedEmpty: row.text.trim().isEmpty,
              ),
              () => row.role != 'tool' && row.text.trim().isNotEmpty,
            ))
              // Preserve non-table selection geometry and lazy-row storage.
              // Only table-bearing rows need the horizontal grid/SelectionArea.
              if (_dttInt(
                    () => rust_dtt.dttRowTextBranchCode(
                      hasTable: splitMarkdownCodeBlocks(
                        row.text,
                      ).whereType<String>().any(richProseContainsTable),
                    ),
                    () =>
                        splitMarkdownCodeBlocks(
                          row.text,
                        ).whereType<String>().any(richProseContainsTable)
                        ? 1
                        : 0,
                  ) ==
                  0)
                MarkdownBody(
                  data: row.text,
                  selectable: true,
                  onTapLink: (_, href, _) =>
                      unawaited(openMarkdownWebLink(context, href)),
                  sizedImageBuilder: (config) => Text(
                    _dttBool(
                          () => rust_dtt.dttImageAltFallback(
                            present: config.alt != null,
                          ),
                          () => config.alt == null,
                        )
                        ? context.l10n.task_image_placeholder
                        : config.alt!,
                  ),
                )
              else
                SelectionArea(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final block in splitMarkdownCodeBlocks(
                        row.text,
                        selectable: false,
                      ))
                        if (block is MarkdownCodeBlock)
                          block
                        else
                          ...richProseWidgets(
                            text: block as String,
                            tablesOnly: true,
                            markdown: (text) => MarkdownBody(
                              data: text,
                              selectable: false,
                              onTapLink: (_, href, _) =>
                                  unawaited(openMarkdownWebLink(context, href)),
                              sizedImageBuilder: (config) => Text(
                                _dttBool(
                                      () => rust_dtt.dttImageAltFallback(
                                        present: config.alt != null,
                                      ),
                                      () => config.alt == null,
                                    )
                                    ? context.l10n.task_image_placeholder
                                    : config.alt!,
                              ),
                            ),
                          ),
                    ],
                  ),
                ),
            for (var i = 0; i < row.calls.length; i++)
              _detail(
                'call:${row.id}:${_dttBool(() => rust_dtt.dttCallIdFallback(present: row.calls[i].id != null), () => row.calls[i].id == null) ? i : row.calls[i].id}',
                context.l10n.task_tool_call(row.calls[i].name),
                context.l10n.task_call_details(
                  _dttBool(
                        () => rust_dtt.dttCallIdFallback(
                          present: row.calls[i].id != null,
                        ),
                        () => row.calls[i].id == null,
                      )
                      ? context.l10n.task_not_supplied
                      : row.calls[i].id!,
                  _dttBool(
                        () => rust_dtt.dttCallArgumentsFallback(
                          present: row.calls[i].arguments != null,
                        ),
                        () => row.calls[i].arguments == null,
                      )
                      ? context.l10n.task_missing_arguments
                      : row.calls[i].arguments!,
                ),
              ),
            if (_dttBool(
              () => rust_dtt.dttToolResultShown(eqTool: row.role == 'tool'),
              () => row.role == 'tool',
            ))
              _detail(
                'result:${row.id}',
                context.l10n.task_tool_result(
                  _dttBool(
                        () => rust_dtt.dttToolNameFallback(
                          present: row.toolName != null,
                        ),
                        () => row.toolName == null,
                      )
                      ? context.l10n.task_role_tool
                      : row.toolName!,
                ),
                context.l10n.task_result_details(
                  _dttBool(
                        () => rust_dtt.dttToolIdFallback(
                          present: row.toolId != null,
                        ),
                        () => row.toolId == null,
                      )
                      ? context.l10n.task_not_supplied
                      : row.toolId!,
                  row.text,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _detail(String identity, String title, String text) => ExpansionTile(
    key: PageStorageKey(identity),
    maintainState: true,
    title: Text(title),
    children: [
      Padding(
        padding: const EdgeInsets.all(12),
        child: Align(
          alignment: Alignment.centerLeft,
          child: SelectableText(text, key: PageStorageKey('$identity-text')),
        ),
      ),
    ],
  );
}
