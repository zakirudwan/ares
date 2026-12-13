import 'dart:async';

import 'package:flutter/material.dart';

import '../l10n/l10n.dart';

import '../../src/rust/api/prepared_image_recovery.dart' as rust_pir;
import '../../src/rust/frb_generated.dart' show RustLib;
import '../models/attachment_draft.dart';
import '../services/attachment_draft_service.dart';
import '../services/prepared_image_store.dart';

bool _rustPirInitStarted = false;

void _noteRustPirFailure() {
  if (!_rustPirInitStarted) {
    _rustPirInitStarted = true;
    RustLib.init().catchError((_) {});
  }
}

/// Rust decision code, or the identical Dart fallback (computed
/// from the same guarded locals) when the native library is
/// unavailable or Rust declines with a negative code.
int _pirCode(int Function() call, int Function() fallback) {
  try {
    final code = call();
    return code < 0 ? fallback() : code;
  } catch (_) {
    _noteRustPirFailure();
    return fallback();
  }
}

/// Read only this chat's journal folder on mount, target/store/revision changes,
/// and store notifications. Choosing a row fills the composer; neither opening
/// the chooser nor restoring a row submits anything.
class PreparedImageRecovery extends StatefulWidget {
  const PreparedImageRecovery({
    super.key,
    required this.target,
    required this.revision,
    required this.install,
    this.store,
  });
  final PreparedImageTarget target;
  final Object? Function() revision;
  final void Function(String, List<AttachmentDraft>) install;
  final PreparedImageStore? store;
  @override
  State<PreparedImageRecovery> createState() => _PreparedImageRecoveryState();
}

class _PreparedImageRecoveryState extends State<PreparedImageRecovery> {
  bool busy = false;
  bool _recoverable = false;
  String? _checkedTarget;
  Object? _checkedRevision;
  int _checkGeneration = 0;
  final _checkWaiters = <(int, Completer<void>)>[];

  @override
  void initState() {
    super.initState();
    PreparedImageStore.changes.addListener(_check);
    _check();
  }

  @override
  void didUpdateWidget(PreparedImageRecovery oldWidget) {
    super.didUpdateWidget(oldWidget);
    final keyChanged = oldWidget.target.key != widget.target.key;
    final storeChanged = !keyChanged && oldWidget.store != widget.store;
    final retarget = keyChanged || storeChanged;
    final revisionChanged = !retarget && _checkedRevision != widget.revision();
    int updateFallback() => retarget ? 2 : (revisionChanged ? 1 : 0);
    final updateCode = _pirCode(
      () => rust_pir
          .pirUpdateCode(
            targetKeyChanged: keyChanged,
            storeChanged: storeChanged,
            revisionChanged: revisionChanged,
          )
          .toInt(),
      updateFallback,
    );
    final update = switch (updateCode) {
      0 || 1 || 2 => updateCode,
      _ => updateFallback(),
    };
    // Only a different chat or store hides the button before the re-read; a
    // revision change keeps the current answer until the re-read lands, so a
    // shown button does not blink.
    if (update == 2) _recoverable = false;
    if (update != 0) _check();
  }

  // A check superseded by a newer one is discarded, so awaiting _check()
  // alone does not prove fresh state landed: open() after discard could
  // clear busy with a stale _recoverable=true while the newer read was
  // still in flight. The returned future therefore completes only once a
  // check at least as new as this one has been applied (or abandoned as
  // the latest for a stale target/unmounted widget).
  Future<void> _check() async {
    final generation = ++_checkGeneration;
    final target = widget.target;
    _checkedRevision = widget.revision();
    final waiter = Completer<void>();
    _checkWaiters.add((generation, waiter));
    final bool found;
    try {
      found = await (widget.store ?? PreparedImageStore.shared).hasRecoverable(
        target,
      );
    } catch (_) {
      // Plain fence: waiters never hang on a failed check.
      _releaseCheckWaiters(generation);
      rethrow;
    }
    final mountedNow = mounted;
    final targetStale = mountedNow && widget.target.key != target.key;
    final isLatest = generation == _checkGeneration;
    int completionFallback() =>
        !mountedNow || targetStale ? (isLatest ? 1 : 0) : (isLatest ? 2 : 0);
    final completionCode = _pirCode(
      () => rust_pir
          .pirCheckCompletionCode(
            mounted: mountedNow,
            targetStale: targetStale,
            generationIsLatest: isLatest,
          )
          .toInt(),
      completionFallback,
    );
    final completion = switch (completionCode) {
      0 || 1 || 2 => completionCode,
      _ => completionFallback(),
    };
    if (completion == 2) {
      setState(() {
        _checkedTarget = target.key;
        _recoverable = found;
      });
      _releaseCheckWaiters(generation);
    } else if (completion == 1) {
      _releaseCheckWaiters(generation);
    }
    return waiter.future;
  }

  void _releaseCheckWaiters(int appliedGeneration) {
    _checkWaiters.removeWhere((w) {
      if (w.$1 > appliedGeneration) return false;
      if (!w.$2.isCompleted) w.$2.complete();
      return true;
    });
  }

  @override
  void dispose() {
    PreparedImageStore.changes.removeListener(_check);
    _releaseCheckWaiters(_checkGeneration);
    super.dispose();
  }

  Future<void> open() async {
    final l10n = context.sharedL10n;
    if (busy) return;
    final revision = widget.revision();
    if (revision == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            l10n.release_core_prepared_image_recovery_wait_for_an_empty_draft_before_restoring,
          ),
        ),
      );
      return;
    }
    setState(() => busy = true);
    final target = widget.target;
    bool current() =>
        mounted &&
        widget.target.key == target.key &&
        widget.revision() == revision;
    final store = widget.store ?? PreparedImageStore.shared;
    try {
      final entries = await store.list(target);
      final listMounted = mounted;
      final listCurrent = listMounted && current();
      final hasEntries = listMounted && listCurrent && entries.isNotEmpty;
      int listFallback() =>
          !listMounted || !listCurrent ? 0 : (!hasEntries ? 1 : 2);
      final listCode = _pirCode(
        () => rust_pir
            .pirListResultCode(
              mounted: listMounted,
              current: listCurrent,
              hasEntries: hasEntries,
            )
            .toInt(),
        listFallback,
      );
      final listResult = switch (listCode) {
        0 || 1 || 2 => listCode,
        _ => listFallback(),
      };
      if (listResult == 0) return;
      if (!mounted) return;
      if (listResult == 1) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              l10n.release_core_prepared_image_recovery_no_unacknowledged_image_drafts_in_this_chat,
            ),
          ),
        );
        return;
      }
      final choice = await showModalBottomSheet<({PreparedImageEntry entry, bool discard})>(
        context: context,
        builder: (context) => SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: [
              ListTile(
                title: Text(
                  l10n.release_core_prepared_image_recovery_unacknowledged_image_drafts,
                ),
                subtitle: Text(
                  l10n.release_core_prepared_image_recovery_the_gateway_may_already_have_received_these_restore,
                ),
              ),
              for (final entry in entries)
                ListTile(
                  title: Text(
                    entry.text.isEmpty
                        ? l10n.release_core_prepared_image_recovery_image_draft
                        : entry.text,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    [
                      l10n.release_core_image_recovery_metadata(
                        entry.imageCount,
                        MaterialLocalizations.of(
                          context,
                        ).formatFullDate(entry.created.toLocal()),
                      ),
                      if (entry.copyOnly)
                        l10n.release_core_image_recovery_new_turn,
                    ].join(' · '),
                  ),
                  onTap: () =>
                      Navigator.pop(context, (entry: entry, discard: false)),
                  trailing: IconButton(
                    tooltip: l10n
                        .release_core_prepared_image_recovery_discard_local_copy,
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () =>
                        Navigator.pop(context, (entry: entry, discard: true)),
                  ),
                ),
            ],
          ),
        ),
      );
      final choiceMounted = mounted;
      final choiceCurrent = choiceMounted && current();
      final hasChoice = choiceMounted && choiceCurrent && choice != null;
      final discard = hasChoice && choice.discard;
      int choiceFallback() => !choiceMounted || !choiceCurrent || !hasChoice
          ? 0
          : (discard ? 1 : 2);
      final choiceCode = _pirCode(
        () => rust_pir
            .pirChoiceResultCode(
              mounted: choiceMounted,
              current: choiceCurrent,
              hasChoice: hasChoice,
              discard: discard,
            )
            .toInt(),
        choiceFallback,
      );
      final choiceResult = switch (choiceCode) {
        0 || 1 || 2 => choiceCode,
        _ => choiceFallback(),
      };
      if (choiceResult == 0) return;
      if (!mounted) return;
      if (choiceResult == 1) {
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(
              l10n.release_core_prepared_image_recovery_discard_this_local_image_draft,
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(l10n.cancel),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(l10n.release_core_git_review_pane_discard),
              ),
            ],
          ),
        );
        if (confirmed == true && current()) {
          await PreparedImageStore.retire(choice!.entry);
          // Re-read before busy clears: retire's change signal only starts
          // an async check, so without this the button can reappear (busy
          // off, stale _recoverable) until that disk read lands. Awaiting
          // our own check also keeps other drafts' button up correctly.
          if (current()) await _check();
        }
        return;
      }
      final drafts = await store.restore(choice!.entry, current);
      final hasDrafts = drafts != null;
      final restoreCurrent = hasDrafts && current();
      int restoreFallback() => !hasDrafts ? 0 : (!restoreCurrent ? 1 : 2);
      final restoreCode = _pirCode(
        () => rust_pir
            .pirRestoreCode(hasDrafts: hasDrafts, current: restoreCurrent)
            .toInt(),
        restoreFallback,
      );
      final restoreResult = switch (restoreCode) {
        0 || 1 || 2 => restoreCode,
        _ => restoreFallback(),
      };
      if (restoreResult == 0) return;
      if (restoreResult == 1) {
        await AttachmentDraftService().removeAll(drafts!);
        return;
      }
      widget.install(choice.entry.text, drafts!);
    } on StateError {
      rethrow;
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              l10n.release_core_prepared_image_recovery_image_draft_recovery_is_unavailable,
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isBusy = busy;
    final matches = !isBusy && _checkedTarget == widget.target.key;
    int buildFallback() => isBusy ? 1 : (!_recoverable || !matches ? 0 : 2);
    final buildCode = _pirCode(
      () => rust_pir
          .pirBuildCode(
            busy: isBusy,
            recoverable: _recoverable,
            checkedTargetMatches: matches,
          )
          .toInt(),
      buildFallback,
    );
    final buildResult = switch (buildCode) {
      0 || 1 || 2 => buildCode,
      _ => buildFallback(),
    };
    return buildResult == 0
        ? const SizedBox.shrink()
        : TextButton.icon(
            onPressed: buildResult == 2 ? open : null,
            icon: const Icon(Icons.restore, size: 18),
            label: Text(
              context
                  .sharedL10n
                  .release_core_prepared_image_recovery_recover_image_draft,
            ),
          );
  }
}
