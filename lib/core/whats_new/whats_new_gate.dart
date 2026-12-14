// Shows "What's new" once after an update, in both interfaces.
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../src/rust/api/whats_new.dart' as rust_whats_new;
import '../l10n/l10n.dart';
import 'release_notes.dart';

/// Rust whats-new plan failed or was malformed.
final class WhatsNewPlanError extends StateError {
  WhatsNewPlanError(super.message);
}

String _ffiSafeVersion(String value) {
  final units = value.codeUnits;
  final out = <int>[];
  for (var i = 0; i < units.length; i++) {
    final u = units[i];
    if (u >= 0xd800 &&
        u <= 0xdbff &&
        i + 1 < units.length &&
        units[i + 1] >= 0xdc00 &&
        units[i + 1] <= 0xdfff) {
      out.add(u);
      out.add(units[++i]);
    } else if (u >= 0xd800 && u <= 0xdfff) {
      // A lone surrogate makes its version part unparseable in Dart;
      // 'x' keeps exactly that outcome across FFI.
      out.add(0x78);
    } else {
      out.add(u);
    }
  }
  return String.fromCharCodes(out);
}

/// The newest release whose notes this install has been shown.
const whatsNewSeenVersionKey = 'whats_new_seen_version';

/// Present once the install has ever saved a connection; its absence marks a
/// fresh install, which has nothing "new" to be told about.
const _savedConnectionsKey = 'saved_connections';

/// The notes to show now, newest first, or empty when there is nothing to
/// show. An install that never recorded a version (it updated from a build
/// without this screen) gets every entry in [notes].
List<ReleaseNote> pendingReleaseNotes(
  SharedPreferences prefs, {
  List<ReleaseNote> notes = releaseNotes,
  TargetPlatform? platform,
}) {
  final seen = prefs.getString(whatsNewSeenVersionKey);
  final target = platform ?? defaultTargetPlatform;
  final List<int> plan;
  try {
    plan = rust_whats_new.whatsNewPendingPlan(
      versions: [for (final note in notes) _ffiSafeVersion(note.version)],
      itemCounts: [for (final note in notes) note.items.length],
      itemPlatformMasks: [
        for (final note in notes)
          for (final item in note.items)
            item.platforms == null
                ? -1
                : item.platforms!.fold(0, (mask, p) => mask | (1 << p.index)),
      ],
      hasSavedConnections: prefs.containsKey(_savedConnectionsKey),
      seenPresent: seen != null,
      seen: _ffiSafeVersion(seen ?? ''),
      targetIndex: target.index,
    );
  } catch (e) {
    throw WhatsNewPlanError('whats-new plan native failure: $e');
  }
  // Exactness oracle: the full expected plan, group by group.
  final want = <int>[];
  if (notes.isNotEmpty &&
      prefs.containsKey(_savedConnectionsKey) &&
      (seen == null || compareReleaseVersions(notes.first.version, seen) > 0)) {
    for (var n = 0; n < notes.length; n++) {
      final note = notes[n];
      if (seen != null && compareReleaseVersions(note.version, seen) <= 0) {
        continue;
      }
      final items = [
        for (var j = 0; j < note.items.length; j++)
          if (note.items[j].platforms?.contains(target) ?? true) j,
      ];
      if (items.isEmpty) continue;
      want.addAll([n, items.length, ...items]);
    }
  }
  if (plan.length != want.length ||
      !List.generate(plan.length, (i) => plan[i] == want[i]).every((e) => e)) {
    throw WhatsNewPlanError('whats-new plan malformed');
  }
  final pending = <ReleaseNote>[];
  var i = 0;
  while (i < plan.length) {
    final note = notes[plan[i]];
    final count = plan[i + 1];
    pending.add(
      ReleaseNote(note.version, [
        for (var j = 0; j < count; j++) note.items[plan[i + 2 + j]],
      ]),
    );
    i += 2 + count;
  }
  return pending;
}

class WhatsNewGate extends StatefulWidget {
  const WhatsNewGate({
    required this.prefs,
    required this.child,
    this.notes = releaseNotes,
    super.key,
  });

  final SharedPreferences prefs;
  final Widget child;
  final List<ReleaseNote> notes;

  @override
  State<WhatsNewGate> createState() => _WhatsNewGateState();
}

class _WhatsNewGateState extends State<WhatsNewGate> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybeShow());
  }

  void _maybeShow() {
    if (!mounted || widget.notes.isEmpty) return;
    final List<ReleaseNote> pending;
    try {
      pending = pendingReleaseNotes(widget.prefs, notes: widget.notes);
      // Recorded before the dialog opens, so it is shown once per release
      // even if the app is closed while it is up.
      unawaited(
        widget.prefs
            .setString(whatsNewSeenVersionKey, widget.notes.first.version)
            .catchError((Object _) => false),
      );
    } on WhatsNewPlanError {
      // Plain recovery: no dialog this launch, seen version untouched.
      return;
    } on ReleaseNotesPlanError {
      rethrow;
    } catch (_) {
      // A preference store that cannot be read must not block the app, and
      // a dialog that could not be recorded would come back on every launch.
      return;
    }
    if (pending.isEmpty) return;
    showDialog<void>(
      context: context,
      builder: (_) => WhatsNewDialog(notes: pending),
    );
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class WhatsNewDialog extends StatelessWidget {
  const WhatsNewDialog({required this.notes, super.key});

  final List<ReleaseNote> notes;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    return AlertDialog(
      key: const ValueKey('whats-new-dialog'),
      scrollable: true,
      title: Text(l10n.whats_new_title),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (index, note) in notes.indexed) ...[
              if (index > 0) const SizedBox(height: 16),
              Text(
                l10n.version_label(note.version),
                style: theme.textTheme.titleSmall,
              ),
              const SizedBox(height: 6),
              for (final item in note.items)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('•  '),
                      Expanded(child: Text(item.text(l10n))),
                    ],
                  ),
                ),
            ],
          ],
        ),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.whats_new_dismiss),
        ),
      ],
    );
  }
}
