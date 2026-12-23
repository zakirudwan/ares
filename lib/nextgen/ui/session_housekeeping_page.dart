// WIRED (integrate6): opened from More > System (upstream Ares v5.5.2
// entry) with onSessionsMutated refreshing the session list; destination
// enum + palette entries remain deferred. Keep the guards added here over
// upstream v5.5.2, whose import had no confirm/preview/size cap:
//   * every destructive action and import confirms first; import confirms
//     only after a dry parse showing session/message counts, and
//     cancelling sends nothing;
//   * import caps abort whole (file <= 10 MiB before parse, <= 500
//     sessions, <= 20000 messages) with the generic invalid-file message;
//   * a synchronous busy lock is taken before any await, so a double-tap
//     cannot open two confirms or start two sinks;
//   * a profile/connection snapshot is fenced immediately before each
//     sink: if the gateway/profile changed while a dialog/sheet/picker
//     was open, the action aborts instead of deleting/importing on the
//     newly selected profile (upstream re-read the client after confirm);
//   * errors are generic localized text, never a raw server/exception
//     message (incl. the multiplexed-gateway destructive_profile 400);
//   * the chat list is capped at 100 rows; when the store total exceeds
//     that, a warning says only part is shown (bulk acts on shown rows).
//
// NextGen Session housekeeping page: store stats, delete empty chats, prune by
// age (dry-run preview + confirmation), multi-select bulk delete, JSON export
// and JSON import over the existing [DashboardClient].
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/l10n/l10n.dart';
import '../../core/services/connection_manager.dart';
import '../../core/services/session_housekeeping.dart';
import '../../core/widgets/a11y_controls.dart';
import '../nextgen_l10n.dart';
import '../theme/nextgen_theme.dart';
import 'nextgen_scope.dart';
import 'scheduled_page.dart' show ngWhen;
import 'sessions_sidebar.dart' show ngSessionTime, ngSessionTitle;
import 'widgets.dart';

class NgSessionHousekeepingPage extends StatefulWidget {
  const NgSessionHousekeepingPage({
    super.key,
    this.onSessionsMutated,
    this.saveExportFile = defaultSaveSessionExportFile,
    this.pickImportFile = defaultPickSessionImportFile,
  });

  /// Called after any mutation (bulk delete, empty sweep, prune, import) so
  /// the sidebar session list reads back too.
  final VoidCallback? onSessionsMutated;

  @visibleForTesting
  final SessionExportFileSaver saveExportFile;

  @visibleForTesting
  final SessionImportFilePicker pickImportFile;

  @override
  State<NgSessionHousekeepingPage> createState() =>
      _NgSessionHousekeepingPageState();
}

/// Identity snapshot taken when an action starts. The fence compares the
/// live scope against this immediately before a sink runs.
typedef _HkSnapshot = ({
  String connectionId,
  String? profile,
  Object gateway,
  DashboardClient dashboard,
});

class _NgSessionHousekeepingPageState extends State<NgSessionHousekeepingPage> {
  SessionStoreStats? _stats;
  int? _emptyCount;
  List<Session> _sessions = const [];
  final Set<String> _selected = {};
  bool _loading = true;
  bool _busy = false;

  /// Synchronous action lock: set before any await (unlike [_busy], which
  /// only mirrors it for painting), so a second tap in the same frame --
  /// before any rebuild disables the row -- cannot start a second action.
  bool _actionInFlight = false;
  Object? _lastGateway;
  bool _statsSupported = false;
  bool _emptySupported = false;
  bool _housekeepingUnavailable = false;
  String? _error;

  _HkSnapshot _snapshot() {
    final g = NgScope.of(context).gateway;
    return (
      connectionId: g.connection.id,
      profile: g.profile,
      gateway: g,
      dashboard: g.dashboard,
    );
  }

  bool _fenceOk(_HkSnapshot snap) {
    if (!mounted) return false;
    final g = NgScope.of(context).gateway;
    return identical(g, snap.gateway) &&
        identical(g.dashboard, snap.dashboard) &&
        g.connection.id == snap.connectionId &&
        g.profile == snap.profile;
  }

  SessionHousekeepingClient _clientFor(_HkSnapshot snap) =>
      SessionHousekeepingClient(snap.dashboard, profile: snap.profile);

  void _toastGeneric() {
    if (mounted) ngToast(context, ngL.ng_board_err_failed);
  }

  /// Runs one guarded action: takes the synchronous lock, snapshots the
  /// profile/connection, and always releases the lock. The body must
  /// re-check [_fenceOk] immediately before its sink.
  Future<void> _runAction(
    Future<void> Function(_HkSnapshot snap, SessionHousekeepingClient client)
    body,
  ) async {
    if (_actionInFlight) return;
    _actionInFlight = true;
    if (mounted) setState(() => _busy = true);
    final snap = _snapshot();
    try {
      await body(snap, _clientFor(snap));
    } finally {
      _actionInFlight = false;
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final gateway = NgScope.of(context).gateway;
    if (_lastGateway != null && !identical(gateway, _lastGateway)) {
      // Profile/connection switched under us: stale rows must not be
      // acted on. Reload for the new gateway; any in-flight action is
      // stopped by its fence before its sink.
      _selected.clear();
      WidgetsBinding.instance.addPostFrameCallback((_) => _load());
    }
    _lastGateway = gateway;
  }

  Future<void> _load() async {
    if (!mounted) return;
    final snap = _snapshot();
    final scope = NgScope.of(context);
    final client = _clientFor(snap);
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait<Object?>([
        client.getStats(),
        client.countEmptySessions(),
        scope.gateway.api.getSessionsPage(limit: 100),
      ]);
      if (!_fenceOk(snap)) return;
      final stats = results[0] as SessionStoreStats?;
      final emptyCount = results[1] as int?;
      final page = results[2] as SessionListPage;
      final validIds = {for (final s in page.sessions) s.id};
      setState(() {
        _stats = stats;
        _statsSupported = stats != null;
        _emptyCount = emptyCount;
        _emptySupported = emptyCount != null;
        _housekeepingUnavailable = stats == null && emptyCount == null;
        _sessions = page.sessions;
        _selected.removeWhere((id) => !validIds.contains(id));
        _loading = false;
      });
    } catch (_) {
      // Generic only: a raw exception/server message is never shown.
      if (!_fenceOk(snap)) return;
      setState(() {
        _error = ngL.ng_board_err_failed;
        _loading = false;
      });
    }
  }

  Future<void> _readBackAfterMutation() async {
    widget.onSessionsMutated?.call();
    await _load();
  }

  Future<void> _deleteEmpty() {
    final count = _emptyCount;
    if (count == null || count <= 0) return Future.value();
    return _runAction((snap, client) async {
      final ok = await ngConfirm(
        context,
        title: ngL.ng_h1se_hk_delete_empty_confirm_title(count),
        body: ngL.ng_h1se_hk_delete_empty_confirm_body(count),
        confirm: ngL.ng_delete,
      );
      if (!ok || !mounted) return;
      if (!_fenceOk(snap)) {
        _toastGeneric();
        return;
      }
      try {
        final result = await client.deleteEmptySessions();
        if (!mounted) return;
        ngToast(context, ngL.ng_h1se_hk_deleted_empty_result(result.deleted));
        await _readBackAfterMutation();
      } on SessionHousekeepingUnsupportedException {
        if (mounted) setState(() => _emptySupported = false);
      } catch (_) {
        _toastGeneric();
      }
    });
  }

  Future<void> _bulkDelete() {
    final ids = _selected.toList();
    if (ids.isEmpty) return Future.value();
    return _runAction((snap, client) async {
      final ok = await ngConfirm(
        context,
        title: ngL.ng_h1se_hk_bulk_confirm_title(ids.length),
        body: ngL.ng_h1se_hk_bulk_confirm_body(ids.length),
        confirm: ngL.ng_delete,
      );
      if (!ok || !mounted) return;
      if (!_fenceOk(snap)) {
        _toastGeneric();
        return;
      }
      try {
        final result = await client.bulkDeleteSessions(ids);
        if (!mounted) return;
        _selected.clear();
        final msg = result.skippedActive.isEmpty
            ? ngL.ng_h1se_hk_bulk_deleted(result.deleted)
            : ngL.ng_h1se_hk_bulk_deleted_with_skipped(
                result.deleted,
                result.skippedActive.length,
              );
        ngToast(context, msg);
        await _readBackAfterMutation();
      } catch (_) {
        _toastGeneric();
      }
    });
  }

  Future<void> _openPruneFlow() {
    return _runAction((snap, client) async {
      final config = await showNgSheet<({int days, bool includeArchived})>(
        context,
        builder: (_) => const _PruneConfigSheet(),
      );
      if (config == null || !mounted) return;
      try {
        if (!_fenceOk(snap)) {
          _toastGeneric();
          return;
        }
        final preview = await client.previewPrune(
          olderThanDays: config.days.toDouble(),
          includeArchived: config.includeArchived,
        );
        if (!mounted) return;
        if (preview.matched <= 0) {
          ngToast(context, ngL.ng_h1se_hk_prune_none_matched);
          return;
        }
        final body = preview.skippedOpen > 0
            ? '${ngL.ng_h1se_hk_prune_confirm_body(preview.matched, config.days)}\n'
                  '${ngL.ng_h1se_hk_prune_confirm_skipped(preview.skippedOpen)}'
            : ngL.ng_h1se_hk_prune_confirm_body(preview.matched, config.days);
        final ok = await ngConfirm(
          context,
          title: ngL.ng_h1se_hk_prune_confirm_title(preview.matched),
          body: body,
          confirm: ngL.ng_delete,
        );
        if (!ok || !mounted) return;
        if (!_fenceOk(snap)) {
          _toastGeneric();
          return;
        }
        final result = await client.pruneSessions(
          olderThanDays: config.days.toDouble(),
          includeArchived: config.includeArchived,
        );
        if (!mounted) return;
        ngToast(context, ngL.ng_h1se_hk_prune_done(result.removed));
        await _readBackAfterMutation();
      } catch (_) {
        _toastGeneric();
      }
    });
  }

  Future<void> _exportChat(Session session) {
    return _runAction((snap, client) async {
      try {
        final json = await client.exportSessionJson(session.id);
        if (!mounted) return;
        if (!_fenceOk(snap)) {
          _toastGeneric();
          return;
        }
        final safeId = session.id.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
        final saved = await widget.saveExportFile(
          title: ngL.ng_h1se_hk_export_chat,
          filename: 'session-$safeId.json',
          content: json,
        );
        if (saved && mounted) {
          ngToast(context, ngL.ng_h1se_hk_export_saved);
        }
      } catch (_) {
        _toastGeneric();
      }
    });
  }

  /// Import confirm preview, shown only after a dry parse: counts come
  /// from the parsed file, and cancelling sends nothing. Existing
  /// localized labels are composed; no new l10n key is invented here.
  Future<bool> _confirmImport(int sessionCount, int messageCount) async {
    final ok = await showDialog<bool>(
      context: context,
      useRootNavigator: false,
      builder: (context) => AlertDialog(
        title: Text(ngL.ng_h1se_hk_import),
        content: Text(
          '${ngL.ng_h1se_hk_import_subtitle}\n'
          '${ngL.ng_h1se_hk_chats_section}: $sessionCount\n'
          '${ngL.ng_h1se_hk_stat_messages}: $messageCount',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(ngL.ng_cancel),
          ),
          FilledButton(
            key: const ValueKey('ng-hk-import-confirm'),
            onPressed: () => Navigator.pop(context, true),
            child: Text(ngL.import_label),
          ),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _importChats() {
    return _runAction((snap, client) async {
      final List<Map<String, dynamic>> sessions;
      try {
        final raw = await widget.pickImportFile();
        if (raw == null || !mounted) return;
        // Cap before parse: an oversized file is never decoded/parsed.
        if (exceedsSessionImportFileCap(raw)) {
          throw const FormatException('Import file exceeds size cap');
        }
        sessions = parseSessionImportJson(raw);
      } on FormatException {
        // Invalid JSON and every cap breach share this generic message;
        // the import aborts whole, nothing is partially sent.
        if (mounted) ngToast(context, ngL.ng_h1se_hk_import_invalid);
        return;
      } catch (_) {
        _toastGeneric();
        return;
      }
      if (!mounted) return;
      final ok = await _confirmImport(
        sessions.length,
        sessionImportMessageCount(sessions),
      );
      if (!ok || !mounted) return;
      if (!_fenceOk(snap)) {
        _toastGeneric();
        return;
      }
      try {
        final result = await client.importSessions(sessions);
        if (!mounted) return;
        ngToast(
          context,
          ngL.ng_h1se_hk_import_done(result.imported, result.skipped),
        );
        await _readBackAfterMutation();
      } catch (_) {
        _toastGeneric();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = NgColors.of(context);
    return NgPage(
      title: ngL.ng_h1se_hk_title,
      actions: [
        IconButton(
          key: const ValueKey('ng-hk-refresh'),
          tooltip: ngL.retry,
          onPressed: _loading || _busy ? null : _load,
          icon: Icon(Icons.refresh, color: c.text2),
        ),
      ],
      body: SafeArea(top: false, child: _body(context, c)),
    );
  }

  Widget _body(BuildContext context, NgColors c) {
    if (_loading && _stats == null && _sessions.isEmpty) {
      return Center(
        child: CircularProgressIndicator(
          semanticsLabel: context.sharedL10n.loading,
        ),
      );
    }
    if (_error != null) {
      return Semantics(
        liveRegion: true,
        child: NgEmpty(
          icon: Icons.cloud_off,
          title: ngL.ng_h1se_hk_load_failed,
          body: _error,
          action: OutlinedButton(onPressed: _load, child: Text(ngL.retry)),
        ),
      );
    }
    if (_housekeepingUnavailable) {
      return Semantics(
        liveRegion: true,
        child: NgEmpty(
          key: const ValueKey('ng-hk-unavailable'),
          icon: Icons.cleaning_services_outlined,
          title: ngL.ng_h1se_hk_unavailable,
          body: ngL.ng_h1se_hk_unavailable_body,
        ),
      );
    }

    final stats = _stats;
    final emptyCount = _emptyCount ?? 0;

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 768),
        child: RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
            children: [
              if (_busy)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Semantics(
                    key: const ValueKey('ng-hk-busy-status'),
                    liveRegion: true,
                    label: ngL.loading,
                    child: LinearProgressIndicator(
                      color: c.accent,
                      semanticsLabel: context.sharedL10n.loading,
                    ),
                  ),
                ),
              if (_statsSupported && stats != null) ...[
                NgSectionLabel(ngL.ng_h1se_hk_stats_section),
                NgCard(
                  key: const ValueKey('ng-hk-stats-card'),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 12,
                        runSpacing: 10,
                        children: [
                          _StatTile(
                            label: ngL.ng_h1se_hk_stat_total,
                            value: '${stats.total}',
                          ),
                          _StatTile(
                            label: ngL.ng_h1se_hk_stat_active,
                            value: '${stats.activeStore}',
                          ),
                          _StatTile(
                            label: ngL.ng_h1se_hk_stat_archived,
                            value: '${stats.archived}',
                          ),
                          _StatTile(
                            label: ngL.ng_h1se_hk_stat_messages,
                            value: '${stats.messages}',
                          ),
                        ],
                      ),
                      if (stats.bySource.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final entry in stats.bySource.entries)
                              NgPill('${entry.key}: ${entry.value}'),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ],
              NgSectionLabel(ngL.ng_h1se_hk_actions_section),
              NgCard(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 4,
                ),
                child: Column(
                  children: [
                    if (_emptySupported)
                      NgRow(
                        key: const ValueKey('ng-hk-delete-empty'),
                        icon: Icons.delete_sweep_outlined,
                        title: emptyCount > 0
                            ? ngL.ng_h1se_hk_delete_empty(emptyCount)
                            : ngL.ng_h1se_hk_delete_empty_none,
                        danger: emptyCount > 0,
                        onTap: emptyCount > 0 && !_busy ? _deleteEmpty : null,
                      ),
                    NgRow(
                      key: const ValueKey('ng-hk-prune'),
                      icon: Icons.auto_delete_outlined,
                      title: ngL.ng_h1se_hk_prune,
                      subtitle: ngL.ng_h1se_hk_prune_subtitle,
                      onTap: _busy ? null : _openPruneFlow,
                    ),
                    NgRow(
                      key: const ValueKey('ng-hk-import'),
                      icon: Icons.upload_file_outlined,
                      title: ngL.ng_h1se_hk_import,
                      subtitle: ngL.ng_h1se_hk_import_subtitle,
                      onTap: _busy ? null : _importChats,
                    ),
                  ],
                ),
              ),
              NgSectionLabel(ngL.ng_h1se_hk_chats_section),
              if (stats != null &&
                  _sessions.length >= 100 &&
                  stats.total > _sessions.length)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      key: const ValueKey('ng-hk-list-truncated'),
                      ngL.history_import_preview_partial(
                        _sessions.length,
                        stats.total,
                      ),
                      style: NgType.caption.copyWith(color: c.text2),
                    ),
                  ),
                ),
              if (_sessions.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      OutlinedButton(
                        key: const ValueKey('ng-hk-select-all'),
                        onPressed: _busy
                            ? null
                            : () => setState(() {
                                if (_selected.length == _sessions.length) {
                                  _selected.clear();
                                } else {
                                  _selected
                                    ..clear()
                                    ..addAll(_sessions.map((s) => s.id));
                                }
                              }),
                        child: Text(
                          _selected.length == _sessions.length
                              ? ngL.ng_h1se_hk_clear_selection
                              : ngL.ng_h1se_hk_select_all,
                        ),
                      ),
                      if (_selected.isNotEmpty)
                        FilledButton.icon(
                          key: const ValueKey('ng-hk-bulk-delete'),
                          style: FilledButton.styleFrom(
                            backgroundColor: c.danger,
                            foregroundColor: c.onAccent,
                          ),
                          onPressed: _busy ? null : _bulkDelete,
                          icon: const Icon(Icons.delete_outline, size: 18),
                          label: Text(
                            ngL.ng_h1se_hk_delete_selected(_selected.length),
                          ),
                        ),
                    ],
                  ),
                ),
              if (_sessions.isEmpty)
                NgCard(
                  child: Text(
                    ngL.ng_no_chats_yet,
                    style: NgType.bodySmall.copyWith(color: c.text3),
                  ),
                )
              else
                NgCard(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  child: Column(
                    children: [
                      for (final session in _sessions)
                        _SessionHousekeepingRow(
                          session: session,
                          selected: _selected.contains(session.id),
                          busy: _busy,
                          onToggle: (checked) => setState(() {
                            if (checked) {
                              _selected.add(session.id);
                            } else {
                              _selected.remove(session.id);
                            }
                          }),
                          onExport: () => unawaited(_exportChat(session)),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final c = NgColors.of(context);
    return Semantics(
      label: '$label: $value',
      child: ExcludeSemantics(
        child: Container(
          constraints: const BoxConstraints(minWidth: 96),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: c.well,
            borderRadius: BorderRadius.circular(NgRadii.md),
            border: Border.all(color: c.stroke),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(value, style: NgType.heading.copyWith(color: c.text)),
              const SizedBox(height: 2),
              Text(label, style: NgType.caption.copyWith(color: c.text3)),
            ],
          ),
        ),
      ),
    );
  }
}

class _SessionHousekeepingRow extends StatelessWidget {
  const _SessionHousekeepingRow({
    required this.session,
    required this.selected,
    required this.busy,
    required this.onToggle,
    required this.onExport,
  });

  final Session session;
  final bool selected;
  final bool busy;
  final ValueChanged<bool> onToggle;
  final VoidCallback onExport;

  @override
  Widget build(BuildContext context) {
    final c = NgColors.of(context);
    final when = ngWhen(ngSessionTime(session));
    return InkWell(
      key: ValueKey('ng-hk-row-${session.id}'),
      borderRadius: BorderRadius.circular(NgRadii.md),
      onTap: busy ? null : () => onToggle(!selected),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
        child: Row(
          children: [
            Checkbox(
              key: ValueKey('ng-hk-check-${session.id}'),
              semanticLabel: ngSessionTitle(session),
              value: selected,
              onChanged: busy ? null : (v) => onToggle(v == true),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    ngSessionTitle(session),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: NgType.label.copyWith(color: c.text),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '$when · ${session.messageCount}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: NgType.caption.copyWith(color: c.text3),
                  ),
                ],
              ),
            ),
            IconButton(
              key: ValueKey('ng-hk-export-${session.id}'),
              tooltip: ngL.ng_h1se_hk_export_chat,
              icon: Icon(Icons.download_outlined, size: 18, color: c.text2),
              onPressed: busy ? null : onExport,
            ),
          ],
        ),
      ),
    );
  }
}

class _PruneConfigSheet extends StatefulWidget {
  const _PruneConfigSheet();

  @override
  State<_PruneConfigSheet> createState() => _PruneConfigSheetState();
}

class _PruneConfigSheetState extends State<_PruneConfigSheet> {
  final _days = TextEditingController(text: '30');
  bool _includeArchived = false;
  String? _validationError;

  @override
  void dispose() {
    _days.dispose();
    super.dispose();
  }

  void _submit() {
    final parsed = int.tryParse(_days.text.trim());
    if (parsed == null || parsed < 1) {
      setState(() => _validationError = ngL.ng_h1se_hk_prune_invalid_days);
      return;
    }
    Navigator.of(
      context,
    ).pop((days: parsed, includeArchived: _includeArchived));
  }

  @override
  Widget build(BuildContext context) {
    final c = NgColors.of(context);
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 16, 20, 20 + bottomInset),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              ngL.ng_h1se_hk_prune,
              style: NgType.heading.copyWith(color: c.text),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final preset in const [7, 30, 90])
                  ChoiceChip(
                    label: Text('$preset ${ngL.ng_bots_unit_days}'),
                    selected: _days.text.trim() == '$preset',
                    onSelected: (_) => setState(() {
                      _days.text = '$preset';
                      _validationError = null;
                    }),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('ng-hk-prune-days'),
              controller: _days,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              style: NgType.body.copyWith(color: c.text),
              decoration: InputDecoration(
                labelText: ngL.ng_h1se_hk_prune_days_label,
                errorText: _validationError,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(NgRadii.md),
                ),
              ),
              onChanged: (_) {
                if (_validationError != null) {
                  setState(() => _validationError = null);
                }
              },
            ),
            const SizedBox(height: 8),
            A11ySwitchTile(
              child: SwitchListTile.adaptive(
                key: const ValueKey('ng-hk-prune-archived'),
                contentPadding: EdgeInsets.zero,
                title: Text(
                  ngL.ng_h1se_hk_prune_include_archived,
                  style: NgType.bodySmall.copyWith(color: c.text),
                ),
                value: _includeArchived,
                onChanged: (v) => setState(() => _includeArchived = v),
              ),
            ),
            const SizedBox(height: 12),
            FilledButton(
              key: const ValueKey('ng-hk-prune-preview-btn'),
              onPressed: _submit,
              child: Text(ngL.ng_h1se_hk_prune_preview),
            ),
          ],
        ),
      ),
    );
  }
}
