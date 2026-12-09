import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import 'package:flutter/services.dart';

import '../composer/composer_drag.dart';
import '../services/connection_mutation_barrier.dart';
import '../services/remote_workspace.dart';
import 'git_review_pane.dart';
import 'markdown_file_preview.dart';
import 'media_artifact_card.dart';
import '../services/remote_files_client.dart';
import '../utils/attachment_types.dart';
import '../utils/media_tags.dart';
import '../../src/rust/api/session_files.dart' as rust_sf;
import '../../src/rust/frb_generated.dart' show RustLib;

bool _sfBool(bool Function() call, bool Function() fallback) {
  try {
    return call();
  } catch (_) {
    RustLib.init().catchError((Object _) {});
    return fallback();
  }
}

int _sfCode(int Function() call, int Function() fallback) {
  try {
    return call();
  } catch (_) {
    RustLib.init().catchError((Object _) {});
    return fallback();
  }
}

/// Same tree beside either chat; on a phone it takes the body while the live
/// transcript stays mounted. No second session or local filesystem is opened.
class SessionFilesLayout extends StatelessWidget {
  const SessionFilesLayout({super.key, required this.child, this.files});
  final Widget child;
  final SessionFilesView? files;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final wide = box.maxWidth >= 850;
      final mode = _sfCode(
        () => rust_sf.sfLayoutMode(hasFiles: files != null, wide: wide).toInt(),
        () => files == null ? 0 : (wide ? 1 : 2),
      );
      return Stack(
        children: [
          Positioned.fill(
            right: mode == 1 ? 360 : 0,
            child: TickerMode(
              enabled: mode != 2,
              child: Offstage(offstage: mode == 2, child: child),
            ),
          ),
          if (files != null)
            Positioned(
              top: 0,
              bottom: 0,
              right: 0,
              width: mode == 1 ? 360 : box.maxWidth,
              child: files!,
            ),
        ],
      );
    },
  );
}

void appendWorkspaceReference(TextEditingController input, String reference) {
  final prefix = _sfCode(
    () => rust_sf.sfAppendPrefix(textEmpty: input.text.isEmpty).toInt(),
    () => input.text.isEmpty ? 0 : 1,
  );
  final text = prefix == 0 ? '$reference ' : '${input.text}\n$reference ';
  input.value = TextEditingValue(
    text: text,
    selection: TextSelection.collapsed(offset: text.length),
  );
}

bool _referenceNeedsQuoting(String value) {
  const marks = '()[]{}<>`"\'';
  var ws = 0;
  for (final unit in value.codeUnits) {
    if (unit == 9 ||
        unit == 10 ||
        unit == 11 ||
        unit == 12 ||
        unit == 13 ||
        unit == 32) {
      ws++;
    }
  }
  final markCount = value.split('').where(marks.contains).length;
  return _sfBool(
    () => rust_sf.sfNeedsQuoting(wsCount: ws, markCount: markCount),
    () => ws > 0 || markCount > 0,
  );
}

/// Quote like the gateway's format_reference_value so REFERENCE_PATTERN reads
/// the whole path. A line range stays outside the quotes.
String formatGatewayReferenceValue(String value) {
  final needs = _referenceNeedsQuoting(value);
  final code = _sfCode(
    () => rust_sf
        .sfQuoteCode(
          needs: needs,
          hasBacktick: value.contains('`'),
          hasDquote: value.contains('"'),
          hasSquote: value.contains("'"),
        )
        .toInt(),
    () => !needs
        ? 0
        : !value.contains('`')
        ? 1
        : !value.contains('"')
        ? 2
        : !value.contains("'")
        ? 3
        : 0,
  );
  return switch (code) {
    1 => '`$value`',
    2 => '"$value"',
    3 => "'$value'",
    _ => value,
  };
}

String gatewayContextReference({
  required bool folder,
  required String path,
  int? lineStart,
  int? lineEnd,
}) {
  final value = formatGatewayReferenceValue(path);
  final rangeCode = _sfCode(
    () => rust_sf
        .sfRangeCode(
          hasStart: lineStart != null,
          hasEnd: lineEnd != null,
          endEqStart: lineEnd == lineStart,
        )
        .toInt(),
    () => lineStart == null
        ? 0
        : (lineEnd == null || lineEnd == lineStart)
        ? 1
        : 2,
  );
  final range = switch (rangeCode) {
    1 => ':$lineStart',
    2 => ':$lineStart-$lineEnd',
    _ => '',
  };
  return '@${folder ? 'folder' : 'file'}:$value$range';
}

class SessionFilesView extends StatefulWidget {
  const SessionFilesView({
    super.key,
    required this.owner,
    required this.route,
    required this.onReference,
    required this.onClose,
    this.onHandOff,
    this.onGitClosed,
    this.startOnGit = false,
    this.focusGitFile,
    this.turnBaseline,
    this.audioFilesClient,
  });
  final RemoteWorkspaceOwner owner;
  final WorkspaceRoute route;
  final ValueChanged<String> onReference;
  final VoidCallback onClose;
  final ValueChanged<String>? onHandOff;
  final VoidCallback? onGitClosed;
  final bool startOnGit;
  final String? focusGitFile;
  final String? turnBaseline;
  final RemoteFilesDataSource Function()? audioFilesClient;
  @override
  State<SessionFilesView> createState() => _FilesState();
}

class _FilesState extends State<SessionFilesView> {
  late WorkspacePane _pane;
  Object? _account;
  WorkspaceTarget? _target;
  ValueNotifier<bool> _audioValidity = ValueNotifier(true);
  void Function()? _detachAudioTarget;
  final _rows = <String, List<WorkspaceEntry>>{};
  final _expanded = <String>{};
  Set<String> _changed = {};
  WorkspaceDocument? _file;
  final _source = TextEditingController();
  int _epoch = 0;
  bool _busy = false;
  bool _showIgnored = false;
  bool _editing = false;
  bool _showSource = false;
  bool _review = false;
  bool _git = false;
  String Function(AppLocalizations)? _message;
  String? _saveNote;
  bool get _dirty => _sfBool(
    () => rust_sf.sfDirty(
      editing: _editing,
      hasFile: _file != null,
      textEq: _file != null && _source.text == _file!.text,
    ),
    () => _editing && _file != null && _source.text != _file!.text,
  );
  bool _owns(int e) => _sfBool(
    () => rust_sf.sfOwns(mounted: mounted, epochEq: e == _epoch),
    () => mounted && e == _epoch,
  );

  @override
  void initState() {
    super.initState();
    ConnectionMutationBarrier.addListener(_revoked);
    _git = widget.startOnGit;
    _bind();
  }

  @override
  void didUpdateWidget(SessionFilesView old) {
    super.didUpdateWidget(old);
    if (_sfBool(
      () => rust_sf.sfRebind(
        routeEq: old.route == widget.route,
        ownerEq: old.owner == widget.owner,
      ),
      () => old.route != widget.route || old.owner != widget.owner,
    )) {
      _pane.close();
      _bind();
    }
    _git = _sfBool(
      () => rust_sf.sfGitNext(
        current: _git,
        newStart: widget.startOnGit,
        oldStart: old.startOnGit,
      ),
      () => _git || (widget.startOnGit && !old.startOnGit),
    );
  }

  void _bind() {
    _pane = widget.owner.pane();
    _account = ConnectionMutationBarrier.capture(widget.route.connectionId);
    _clear();
    _reload();
  }

  void _clear() {
    _audioValidity.value = false;
    _detachAudioTarget?.call();
    _detachAudioTarget = null;
    _epoch++;
    _rows.clear();
    _expanded.clear();
    _changed = {};
    _file = null;
    _source.clear();
    _editing = false;
    _review = false;
    _saveNote = null;
    _target = null;
    _busy = false;
  }

  void _revoked() {
    if (!ConnectionMutationBarrier.isCurrent(
      widget.route.connectionId,
      _account,
    )) {
      _pane.invalidate();
      setState(() {
        _clear();
        _message = (l10n) => l10n
            .release_core_session_files_view_connection_changed_reopen_files_on_the_new_connection;
      });
    }
  }

  @override
  void dispose() {
    ConnectionMutationBarrier.removeListener(_revoked);
    _pane.close();
    _audioValidity.value = false;
    _detachAudioTarget?.call();
    _audioValidity.dispose();
    _epoch++;
    _source.dispose();
    super.dispose();
  }

  String Function(AppLocalizations) _failure(Object e) {
    final code = _sfCode(
      () => rust_sf
          .sfFailureCode(
            isWorkspace: e is WorkspaceException,
            reason: e is WorkspaceException ? e.reason.index : 0,
          )
          .toInt(),
      () => e is WorkspaceException ? e.reason.index : 9,
    );
    return (l10n) => switch (code) {
      0 =>
        l10n.release_core_session_files_view_the_connection_or_session_changed_reopen_this_pane,
      2 =>
        l10n.release_core_session_files_view_no_verified_host_working_directory_for_this_session,
      4 =>
        l10n.release_core_session_files_view_the_gateway_denied_this_operation,
      5 => l10n.release_core_guarded_save_refused,
      3 =>
        l10n.release_core_session_files_view_this_gateway_does_not_support_this_operation,
      1 =>
        l10n.release_core_session_files_view_the_file_owner_or_working_directory_changed_reload,
      7 =>
        l10n.release_core_session_files_view_the_gateway_returned_an_unsafe_path_or_invalid,
      8 =>
        l10n.release_core_session_files_view_workspace_access_requires_a_secure_gateway_connection,
      6 =>
        l10n.release_core_session_files_view_gateway_unavailable_refresh_to_check_the_current_state,
      _ =>
        l10n.release_core_session_files_view_gateway_operation_could_not_be_confirmed,
    };
  }

  Future<void> _reload() async {
    _audioValidity.value = false;
    _detachAudioTarget?.call();
    _detachAudioTarget = null;
    final previous = {..._expanded};
    final e = ++_epoch;
    setState(() {
      _target = null;
      _rows.clear();
      _expanded.clear();
      _changed = {};
      _message = null;
      _busy = true;
    });
    try {
      final t = await _pane.bind(widget.route);
      final root = t.fileRoot;
      final listing = await t.listSessionFiles();
      final fresh = {root: listing};
      final expanded = <String>{};
      // Re-expand only folders freshly re-issued beneath the new root.
      final queue = [...listing];
      for (var i = 0; i < queue.length; i++) {
        if (!_owns(e)) return;
        final n = queue[i];
        if (_sfBool(
          () => rust_sf.sfReexpand(
            directory: n.directory,
            wasExpanded: previous.contains(n.path),
          ),
          () => n.directory && previous.contains(n.path),
        )) {
          final kids = await t.listSessionFiles(n);
          fresh[n.path] = kids;
          expanded.add(n.path);
          queue.addAll(kids);
        }
      }
      Set<String> changed = {};
      String Function(AppLocalizations)? statusMessage;
      try {
        changed = await t.changedPaths();
      } on WorkspaceException catch (err) {
        if (_sfCode(
              () => rust_sf.sfChangedError(reason: err.reason.index).toInt(),
              () =>
                  err.reason == WorkspaceFailure.stale ||
                      err.reason == WorkspaceFailure.mismatch
                  ? 0
                  : 1,
            ) ==
            0) {
          rethrow;
        }
        statusMessage = (l10n) =>
            l10n.release_core_session_files_view_git_status_unavailable;
      }
      if (!_owns(e)) return;
      t.checkCurrent();
      _audioValidity.dispose();
      final validity = _audioValidity = ValueNotifier(true);
      _detachAudioTarget = t.observeInvalidation(() {
        validity.value = false;
        if (mounted) {
          setState(
            () => _message = _failure(
              const WorkspaceException(WorkspaceFailure.stale),
            ),
          );
        }
      });
      setState(() {
        _target = t;
        _rows.addAll(fresh);
        _expanded.addAll(expanded);
        _changed = changed;
        _message = statusMessage;
      });
    } catch (err) {
      if (_owns(e)) setState(() => _message = _failure(err));
    } finally {
      if (_owns(e)) setState(() => _busy = false);
    }
  }

  Future<void> _act(Future<void> Function(WorkspaceTarget t, int e) f) async {
    final t = _target;
    if (!_sfBool(
      () => rust_sf.sfActGate(hasTarget: t != null, busy: _busy),
      () => t != null && !_busy,
    )) {
      return;
    }
    final target = t!;
    final e = ++_epoch;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      target.checkCurrent();
      await f(target, e);
    } catch (err) {
      if (_owns(e)) setState(() => _message = _failure(err));
    } finally {
      if (_owns(e)) setState(() => _busy = false);
    }
  }

  Future<void> _open(WorkspaceEntry node) => _act((t, e) async {
    final action = _sfCode(
      () => rust_sf
          .sfOpenAction(
            directory: node.directory,
            expanded: _expanded.contains(node.path),
          )
          .toInt(),
      () => node.directory ? (_expanded.contains(node.path) ? 0 : 1) : 2,
    );
    if (action == 0) {
      setState(() => _expanded.remove(node.path));
      return;
    }
    if (action == 1) {
      final list = await t.listSessionFiles(node);
      if (!_owns(e)) return;
      t.checkCurrent();
      setState(() {
        _rows[node.path] = list;
        _expanded.add(node.path);
      });
      return;
    }
    final file = await t.readDocument(node);
    if (!_owns(e)) return;
    final present = await t.guardedSavePresent();
    if (!_owns(e)) return;
    final note =
        _sfCode(
              () => rust_sf.sfSaveNoteSource(present: present).toInt(),
              () => present ? 1 : 0,
            ) ==
            1
        ? t.saveRefusal(file.entry)
        : guardedSaveUnavailable;
    t.checkCurrent();
    setState(() {
      _display(file);
      _saveNote = note;
    });
  });
  void _display(WorkspaceDocument file) {
    _file = file;
    _source.text = file.text;
    _editing = false;
    _review = false;
    _showSource = _sfBool(
      () =>
          rust_sf.sfShowSource(isMarkdown: isMarkdownFilename(file.entry.name)),
      () => !isMarkdownFilename(file.entry.name),
    );
  }

  Future<void> _reference(
    WorkspaceEntry n, {
    bool lines = false,
    bool relative = false,
    bool copy = false,
  }) => _act((t, e) async {
    final selection = _source.selection;
    await t.verifySession();
    if (!_owns(e)) return;
    t.checkCurrent();
    int? lineStart;
    int? lineEnd;
    final linesGate = _sfCode(
      () => rust_sf
          .sfLinesGate(
            lines: lines,
            valid: selection.isValid,
            collapsed: selection.isCollapsed,
            editing: _editing,
            entryMatches: _file?.entry == n,
          )
          .toInt(),
      () => !lines
          ? 0
          : (!selection.isValid ||
                selection.isCollapsed ||
                _editing ||
                _file?.entry != n)
          ? 2
          : 1,
    );
    if (linesGate == 2) return;
    if (linesGate == 1) {
      int lineAt(int offset) =>
          '\n'.allMatches(_source.text.substring(0, offset)).length + 1;
      lineStart = lineAt(selection.start);
      final last = lineAt(selection.end - 1);
      lineEnd =
          _sfBool(
            () => rust_sf.sfLineEndKept(startEqLast: lineStart == last),
            () => lineStart != last,
          )
          ? last
          : null;
    }
    final dispatch = _sfCode(
      () => rust_sf.sfDispatch(copy: copy, relative: relative).toInt(),
      () => !copy ? 0 : (relative ? 1 : 2),
    );
    if (dispatch != 0) {
      await Clipboard.setData(
        ClipboardData(text: dispatch == 1 ? n.relative : n.path),
      );
    } else {
      widget.onReference(
        gatewayContextReference(
          folder: n.directory,
          path: n.path,
          lineStart: lineStart,
          lineEnd: lineEnd,
        ),
      );
    }
  });

  Future<void> _move() => _act((t, e) async {
    final fences = await t.cwdFences();
    if (!mounted || !_owns(e)) return;
    var draft = t.fileRoot;
    final path = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          ctx
              .sharedL10n
              .release_core_session_files_view_change_this_chat_s_working_directory,
        ),
        content: TextFormField(
          initialValue: draft,
          onChanged: (v) => draft = v,
          decoration: InputDecoration(
            labelText: ctx
                .sharedL10n
                .release_core_session_files_view_absolute_gateway_directory,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(ctx.sharedL10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, draft),
            child: Text(
              ctx.sharedL10n.release_core_session_files_view_change_directory,
            ),
          ),
        ],
      ),
    );
    if (!_sfBool(
      () => rust_sf.sfDialogProceed(resultOk: path != null, owns: _owns(e)),
      () => path != null && _owns(e),
    )) {
      return;
    }
    await t.changeCwd(path!, fences);
    if (!_owns(e)) return;
    _expanded.clear();
    await _reload();
  });

  Future<void> _save() => _act((t, e) async {
    final file = _file!, draft = _source.text;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          context
              .sharedL10n
              .release_core_session_files_view_replace_gateway_file,
        ),
        content: Text(
          context.sharedL10n
              .release_core_session_files_view_only_if_the_file_still_matches_the_version(
                (file.entry.path).toString(),
              ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(context.sharedL10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(
              context.sharedL10n.release_core_session_files_view_save_changes,
            ),
          ),
        ],
      ),
    );
    if (!_sfBool(
      () => rust_sf.sfDialogProceed(resultOk: ok == true, owns: _owns(e)),
      () => ok == true && _owns(e),
    )) {
      return;
    }
    try {
      final saved = await t.replaceDocument(file, draft);
      if (!_owns(e)) return;
      t.checkCurrent();
      setState(() {
        _display(saved);
        _message = (l10n) => l10n
            .release_core_session_files_view_saved_and_verified_on_the_gateway;
      });
    } on WorkspaceException catch (err) {
      if (!_owns(e)) return;
      setState(() {
        _review = true;
        final saveCode = _sfCode(
          () => rust_sf.sfSaveError(reason: err.reason.index).toInt(),
          () => err.reason == WorkspaceFailure.unsupported
              ? 0
              : err.reason == WorkspaceFailure.ineligible
              ? 1
              : 2,
        );
        _message = (l10n) => switch (saveCode) {
          0 =>
            l10n.release_core_session_files_view_guarded_saving_is_unavailable_on_this_gateway_your,
          1 => l10n.release_core_guarded_save_refused,
          _ =>
            l10n.release_core_session_files_view_save_was_not_confirmed_your_draft_is_still(
              _failure(err)(l10n),
            ),
        };
      });
    }
  });

  Future<void> _reviewLatest() => _act((t, e) async {
    final original = _file!;
    final current = await t.readDocument(original.entry);
    if (!mounted || !_owns(e)) return;
    final choice = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          ctx
              .sharedL10n
              .release_core_session_files_view_review_current_gateway_version,
        ),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(child: SelectableText(current.text)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(ctx.sharedL10n.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(
              ctx
                  .sharedL10n
                  .release_core_session_files_view_discard_draft_and_reload,
            ),
          ),
          if (current.editable)
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(
                ctx
                    .sharedL10n
                    .release_core_session_files_view_keep_draft_against_this_version,
              ),
            ),
        ],
      ),
    );
    final reviewAction = _sfCode(
      () => rust_sf
          .sfReviewChoice(
            choice: choice == null ? 0 : (choice ? 2 : 1),
            owns: _owns(e),
          )
          .toInt(),
      () => choice == null || !_owns(e) ? 0 : (choice ? 2 : 1),
    );
    if (reviewAction == 0) return;
    t.checkCurrent();
    setState(() {
      if (reviewAction == 2) {
        _file = current;
        _review = false;
      } else {
        _display(current);
      }
    });
  });

  Future<void> _back() async {
    final dirty = _dirty;
    final precheck = _sfCode(
      () => rust_sf.sfBackPrecheck(busy: _busy, dirty: dirty).toInt(),
      () => _busy ? 0 : (dirty ? 1 : 2),
    );
    if (precheck == 0) return;
    final e = _epoch;
    var dialogTrue = false;
    if (precheck == 1) {
      dialogTrue =
          await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: Text(
                context
                    .sharedL10n
                    .release_core_session_files_view_discard_unsaved_edits,
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: Text(
                    context
                        .sharedL10n
                        .release_core_session_files_view_keep_editing,
                  ),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: Text(
                    context
                        .sharedL10n
                        .release_core_session_files_view_discard_edits,
                  ),
                ),
              ],
            ),
          ) ==
          true;
    }
    final resolution = _sfCode(
      () => rust_sf
          .sfBackResolution(
            dirty: dirty,
            dialogTrue: dialogTrue,
            owns: _owns(e),
            hasFile: _file != null,
          )
          .toInt(),
      () => (dirty && !dialogTrue) || !_owns(e)
          ? 0
          : _file == null
          ? 1
          : 2,
    );
    if (resolution == 0) return;
    if (resolution == 1) {
      widget.onClose();
      return;
    }
    setState(() {
      _file = null;
      _source.clear();
      _editing = false;
      _review = false;
      _saveNote = null;
      _message = null;
    });
  }

  Iterable<({WorkspaceEntry node, int depth})> _visible(
    String path, [
    int depth = 0,
  ]) sync* {
    for (final n in _rows[path] ?? const <WorkspaceEntry>[]) {
      final code = _sfCode(
        () => rust_sf
            .sfVisible(
              showIgnored: _showIgnored,
              ignored: n.ignored == null ? 0 : (n.ignored! ? 2 : 1),
              directory: n.directory,
              expanded: _expanded.contains(n.path),
            )
            .toInt(),
        () => !_showIgnored && n.ignored == true
            ? 0
            : (n.directory && _expanded.contains(n.path) ? 2 : 1),
      );
      if (code == 0) continue;
      yield (node: n, depth: depth);
      if (code == 2) {
        yield* _visible(n.path, depth + 1);
      }
    }
  }

  Widget _tree(WorkspaceTarget t) {
    final visible = _visible(t.fileRoot).toList();
    final flags = (_rows.values.expand((v) => v)).any((n) => n.ignored != null);
    final chrome = _sfCode(
      () => rust_sf
          .sfTreeChrome(hasFlags: flags, visibleEmpty: visible.isEmpty)
          .toInt(),
      () =>
          (flags ? 1 : 0) |
          (!flags && visible.isNotEmpty ? 2 : 0) |
          (visible.isEmpty ? 4 : 0),
    );
    return Column(
      children: [
        ListTile(
          title: Text(
            context
                .sharedL10n
                .release_core_session_files_view_remote_working_directory,
          ),
          subtitle: SelectableText(t.fileRoot),
          trailing: IconButton(
            tooltip: context
                .sharedL10n
                .release_core_session_files_view_change_working_directory,
            icon: const Icon(Icons.drive_file_move_outline),
            onPressed: _busy ? null : _move,
          ),
        ),
        if (chrome & 1 != 0)
          CheckboxListTile(
            dense: true,
            title: Text(
              context
                  .sharedL10n
                  .release_core_session_files_view_show_ignored_files,
            ),
            value: _showIgnored,
            onChanged: (v) => setState(
              () => _showIgnored = _sfBool(
                () => rust_sf.sfShowIgnoredValue(
                  code: v == null ? 0 : (v ? 2 : 1),
                ),
                () => v ?? false,
              ),
            ),
          ),
        if (chrome & 2 != 0)
          Text(
            context
                .sharedL10n
                .release_core_session_files_view_gateway_does_not_report_ignored_status,
          ),
        Expanded(
          child: chrome & 4 != 0
              ? Center(
                  child: Text(
                    context
                        .sharedL10n
                        .release_core_session_files_view_no_visible_entries,
                  ),
                )
              : ListView.builder(
                  itemCount: visible.length,
                  itemBuilder: (ctx, i) {
                    final n = visible[i].node;
                    return Padding(
                      padding: EdgeInsets.only(
                        left: _sfCode(
                          () => rust_sf
                              .sfDepthPadding(depth: visible[i].depth)
                              .toInt(),
                          () => visible[i].depth.clamp(0, 6) * 10,
                        ).toDouble(),
                      ),
                      child: ListTile(
                        dense: true,
                        enabled: !_busy,
                        leading: LongPressDraggable<ComposerDrag>(
                          data: ComposerDrag(
                            path: n.path,
                            directory: n.directory,
                            onGateway: true,
                          ),
                          feedback: Material(
                            child: Padding(
                              padding: const EdgeInsets.all(8),
                              child: Text(n.name),
                            ),
                          ),
                          child: Icon(switch (_sfCode(
                            () => rust_sf
                                .sfIcon(
                                  directory: n.directory,
                                  expanded: _expanded.contains(n.path),
                                )
                                .toInt(),
                            () => !n.directory
                                ? 0
                                : _expanded.contains(n.path)
                                ? 1
                                : 2,
                          )) {
                            1 => Icons.folder_open,
                            2 => Icons.folder_outlined,
                            _ => Icons.description_outlined,
                          }),
                        ),
                        title: Text(n.name),
                        subtitle: switch (_sfCode(
                          () => rust_sf
                              .sfSubtitle(
                                changed: _changed.contains(n.path),
                                ignoredTrue: n.ignored == true,
                              )
                              .toInt(),
                          () => _changed.contains(n.path)
                              ? 1
                              : n.ignored == true
                              ? 2
                              : 0,
                        )) {
                          1 => Text(
                            context
                                .sharedL10n
                                .release_core_session_files_view_changed,
                          ),
                          2 => Text(
                            context
                                .sharedL10n
                                .release_core_session_files_view_ignored,
                          ),
                          _ => null,
                        },
                        onTap: () => _open(n),
                        trailing: PopupMenuButton<String>(
                          tooltip: context.sharedL10n
                              .release_core_session_files_view_actions_for(
                                (n.name).toString(),
                              ),
                          enabled: !_busy,
                          onSelected: (v) {
                            final popup = _sfCode(
                              () => rust_sf
                                  .sfPopup(
                                    ownerEq: n.owner == _target,
                                    value: v == 'relative'
                                        ? 0
                                        : v == 'attach'
                                        ? 2
                                        : 1,
                                  )
                                  .toInt(),
                              () => n.owner != _target
                                  ? 0
                                  : v == 'relative'
                                  ? 1
                                  : v == 'attach'
                                  ? 3
                                  : 2,
                            );
                            if (popup != 0) {
                              _reference(
                                n,
                                relative: popup == 1,
                                copy: popup != 3,
                              );
                            }
                          },
                          itemBuilder: (_) => [
                            PopupMenuItem(
                              value: 'relative',
                              child: Text(
                                context
                                    .sharedL10n
                                    .release_core_session_files_view_copy_relative_path,
                              ),
                            ),
                            PopupMenuItem(
                              value: 'absolute',
                              child: Text(
                                context
                                    .sharedL10n
                                    .release_core_session_files_view_copy_gateway_path,
                              ),
                            ),
                            PopupMenuItem(
                              value: 'attach',
                              child: Text(
                                n.directory
                                    ? context
                                          .sharedL10n
                                          .release_core_session_files_view_attach_folder_reference
                                    : context
                                          .sharedL10n
                                          .release_core_session_files_view_attach_file_reference,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _audioDocument(WorkspaceDocument file) {
    final target = file.entry.owner;
    final files = widget.audioFilesClient!;
    return SingleChildScrollView(
      child: MediaArtifactCard(
        ref: MediaTagRef(
          path: file.entry.path,
          suggestedFilename: file.entry.name,
        ),
        sourceIdentity: (target, file),
        ownerValidity: _audioValidity,
        isOwnerCurrent: () => target.isCurrent,
        filesClient: () {
          target.checkCurrent();
          return files();
        },
      ),
    );
  }

  Widget _document(WorkspaceDocument file) {
    final actions = _sfCode(
      () => rust_sf
          .sfDocActions(
            editing: _editing,
            binary: file.binary,
            editable: file.editable,
            hasNote: _saveNote != null,
            busy: _busy,
            review: _review,
            dirty: _dirty,
          )
          .toInt(),
      () =>
          (!_editing && !file.binary ? 1 : 0) |
          (!_editing && file.editable && _saveNote == null ? 2 : 0) |
          (_editing ? 4 : 0) |
          (_editing && !_busy && !_review && _dirty ? 8 : 0) |
          (_review ? 16 : 0) |
          (_review && !_busy ? 32 : 0),
    );
    final body = _sfCode(
      () => rust_sf
          .sfDocBody(
            hasAudioClient: widget.audioFilesClient != null,
            isAudio: attachmentIsAudio(file.entry.name.split('.').last),
            binary: file.binary,
            showSource: _showSource,
            editing: _editing,
            busy: _busy,
          )
          .toInt(),
      () =>
          (widget.audioFilesClient != null &&
                  attachmentIsAudio(file.entry.name.split('.').last)
              ? 0
              : file.binary
              ? 1
              : !_showSource
              ? 2
              : 3) +
          (!_editing || _busy ? 4 : 0),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SelectableText(file.entry.relative),
        if (file.truncated)
          Text(
            context
                .sharedL10n
                .release_core_session_files_view_preview_truncated_editing_disabled,
          ),
        if (_saveNote != null)
          Text(switch (_saveNote!) {
            guardedSaveUnavailable =>
              context.sharedL10n.release_core_guarded_save_unavailable,
            'Only a file directly in the working directory can be saved.' =>
              context.sharedL10n.release_core_file_save_direct_only,
            "Hidden files can't be saved by the gateway." =>
              context.sharedL10n.release_core_file_save_hidden,
            _ => context.sharedL10n.release_core_guarded_save_refused,
          }),
        Wrap(
          children: [
            if (actions & 1 != 0)
              TextButton(
                onPressed: () => setState(() => _showSource = true),
                child: Text(
                  context
                      .sharedL10n
                      .release_core_session_files_view_select_lines,
                ),
              ),
            if (actions & 2 != 0)
              TextButton(
                onPressed: _busy
                    ? null
                    : () => setState(() {
                        _editing = true;
                        _showSource = true;
                      }),
                child: Text(context.sharedL10n.edit),
              ),
            if (actions & 4 != 0)
              TextButton(
                onPressed: actions & 8 == 0 ? null : _save,
                child: Text(context.sharedL10n.save),
              ),
            if (actions & 16 != 0)
              TextButton(
                onPressed: actions & 32 == 0 ? null : _reviewLatest,
                child: Text(
                  context
                      .sharedL10n
                      .release_core_session_files_view_review_gateway_version,
                ),
              ),
            if (!_editing && _showSource && !file.binary)
              ValueListenableBuilder(
                valueListenable: _source,
                builder: (ctx, v, _) => TextButton(
                  onPressed:
                      _sfCode(
                            () => rust_sf
                                .sfAttachLines(
                                  editing: _editing,
                                  showSource: _showSource,
                                  binary: file.binary,
                                  busy: _busy,
                                  valid: v.selection.isValid,
                                  collapsed: v.selection.isCollapsed,
                                )
                                .toInt(),
                            () => _editing || !_showSource || file.binary
                                ? 0
                                : (_busy ||
                                          !v.selection.isValid ||
                                          v.selection.isCollapsed
                                      ? 1
                                      : 2),
                          ) !=
                          2
                      ? null
                      : () => _reference(file.entry, lines: true),
                  child: Text(
                    context
                        .sharedL10n
                        .release_core_session_files_view_attach_selected_lines,
                  ),
                ),
              ),
          ],
        ),
        Expanded(
          child: body & 3 == 0
              ? _audioDocument(file)
              : body & 3 == 1
              ? Center(
                  child: Text(
                    context
                        .sharedL10n
                        .release_core_session_files_view_binary_file_no_text_preview,
                  ),
                )
              : body & 3 == 2
              ? MarkdownFilePreview(
                  key: ValueKey(file.entry.path),
                  text: file.text,
                )
              : TextField(
                  controller: _source,
                  readOnly: body & 4 != 0,
                  expands: true,
                  minLines: null,
                  maxLines: null,
                  style: const TextStyle(fontFamily: 'monospace'),
                  onChanged: (_) => setState(() {}),
                  textAlignVertical: TextAlignVertical.top,
                  decoration: InputDecoration(
                    labelText: context
                        .sharedL10n
                        .release_core_session_files_view_file_source,
                    alignLabelWithHint: true,
                  ),
                ),
        ),
      ],
    );
  }

  String? _recordedTurnBaseline() {
    final session = widget.route.storedSessionId;
    final cwd = _target?.canonicalCwd;
    final recorded = session == null || cwd == null
        ? null
        : gitTurnMemory.baselineFor(
            ownerId: widget.owner.connectionId,
            profile: widget.owner.profile,
            sessionId: session,
            cwd: cwd,
          );
    final code = _sfCode(
      () => rust_sf
          .sfBaseline(
            hasRecorded: recorded != null,
            hasWidget: widget.turnBaseline != null,
          )
          .toInt(),
      () => recorded != null ? 0 : (widget.turnBaseline != null ? 1 : 2),
    );
    return switch (code) {
      0 => recorded,
      1 => widget.turnBaseline,
      _ => null,
    };
  }

  @override
  Widget build(BuildContext context) {
    final root = _sfCode(
      () => rust_sf
          .sfBuildRoot(
            git: _git,
            hasTarget: _target != null,
            hasFile: _file != null,
          )
          .toInt(),
      () => _git ? 0 : (_target == null ? 1 : (_file == null ? 2 : 3)),
    );
    if (root == 0) {
      return GitReviewPane(
        owner: widget.owner,
        route: widget.route,
        turnBaseline: _recordedTurnBaseline(),
        initialFile: widget.focusGitFile,
        onHandOff: widget.onHandOff,
        onClose: () {
          setState(() => _git = false);
          widget.onGitClosed?.call();
        },
      );
    }
    final t = _target;
    final file = _file;
    final header = _sfCode(
      () => rust_sf.sfHeader(hasFile: file != null, busy: _busy).toInt(),
      () => (file == null ? 3 : 0) | (!_busy ? 4 : 0),
    );
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Material(
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Column(
              children: [
                Row(
                  children: [
                    IconButton(
                      tooltip: header & 1 != 0
                          ? context
                                .sharedL10n
                                .release_core_session_files_view_close_session_files
                          : context
                                .sharedL10n
                                .release_core_session_files_view_back_to_tree,
                      icon: Icon(
                        header & 1 != 0 ? Icons.close : Icons.arrow_back,
                      ),
                      onPressed: header & 4 == 0 ? null : _back,
                    ),
                    Expanded(
                      child: Text(
                        context
                            .sharedL10n
                            .release_core_session_files_view_session_files,
                      ),
                    ),
                    if (header & 2 != 0)
                      IconButton(
                        key: const Key('open-git-review'),
                        tooltip: context
                            .sharedL10n
                            .release_core_session_files_view_git_review,
                        icon: const Icon(Icons.difference_outlined),
                        onPressed: header & 4 == 0
                            ? null
                            : () => setState(() => _git = true),
                      ),
                    if (header & 2 != 0)
                      IconButton(
                        tooltip: context
                            .sharedL10n
                            .release_core_session_files_view_refresh_tree,
                        icon: const Icon(Icons.refresh),
                        onPressed: header & 4 == 0 ? null : _reload,
                      ),
                  ],
                ),
                if (_busy) const LinearProgressIndicator(),
                if (_message != null) Text(_message!(context.sharedL10n)),
                if (root >= 2)
                  Expanded(child: root == 2 ? _tree(t!) : _document(file!)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
