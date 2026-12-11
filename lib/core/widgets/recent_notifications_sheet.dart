import 'dart:async';

import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../services/notification_prefs.dart';
import '../services/turn_notification_service.dart';
import '../../src/rust/api/settings_page.dart' as rust_sp;
import '../../src/rust/frb_generated.dart' show RustLib;

bool _rnInitStarted = false;
void _noteRustRecentFailure() {
  if (!_rnInitStarted) {
    _rnInitStarted = true;
    RustLib.init().catchError((_) {});
  }
}

/// Rust decision with the identical Dart expression as fallback.
/// Codes outside [min, max] decline to the fallback.
int _rnCode(
  int Function() call,
  int Function() fallback, {
  required int min,
  required int max,
}) {
  try {
    final code = call();
    if (code < min || code > max) return fallback();
    return code;
  } catch (_) {
    _noteRustRecentFailure();
    return fallback();
  }
}

/// Classic Settings' notification diagnostics: what Ares tried to post lately
/// and what came of it, including earlier runs' stored entries (kind, id,
/// outcome and error class only), so a notification that never showed or
/// never opened its chat can be explained on the device.
class RecentNotificationsSheet extends StatelessWidget {
  const RecentNotificationsSheet({super.key});

  static Future<void> show(BuildContext context) {
    unawaited(TurnNotificationService.loadRecentAttempts());
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const RecentNotificationsSheet(),
    );
  }

  static String _stamp(BuildContext context, DateTime at) {
    final local = at.toLocal();
    final strings = MaterialLocalizations.of(context);
    final time = strings.formatTimeOfDay(
      TimeOfDay.fromDateTime(local),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );
    return '${strings.formatShortDate(local)}, $time';
  }

  static Widget _attemptTile(
    BuildContext context,
    NotificationAttempt a,
    ColorScheme scheme,
  ) {
    // Equality stays in Dart, exact and untrimmed: outcome is a
    // free-form stored string, not an enum.
    final outcomeCode = a.outcome == 'skipped'
        ? 0
        : a.outcome == 'unknown'
        ? 1
        : a.outcome == 'failed'
        ? 2
        : 3;
    final iconCode = _rnCode(
      () => rust_sp.spAttemptCode(
        succeeded: a.succeeded,
        outcomeCode: outcomeCode,
      ),
      () => a.succeeded
          ? 0
          : a.outcome == 'skipped'
          ? 1
          : a.outcome == 'unknown'
          ? 2
          : 3,
      min: 0,
      max: 3,
    );
    final toneCode = _rnCode(
      () => rust_sp.spAttemptToneCode(
        succeeded: a.succeeded,
        outcomeCode: outcomeCode,
      ),
      () => a.succeeded
          ? 0
          : a.outcome == 'failed'
          ? 1
          : 2,
      min: 0,
      max: 2,
    );
    // Captured once, in the original title/reference/detail order;
    // whitespace-only strings still count as lines.
    final title = a.title;
    final reference = a.reference;
    final detail = a.detail;
    final subtitleMask = _rnCode(
      () => rust_sp.spAttemptSubtitleMask(
        titleNonempty: title.isNotEmpty,
        referenceNonempty: reference.isNotEmpty,
        detailPresent: detail != null,
      ),
      () =>
          (title.isNotEmpty ? 1 : 0) |
          (reference.isNotEmpty ? 2 : 0) |
          (detail != null ? 4 : 0),
      min: 0,
      max: 7,
    );
    final lines = [
      if (subtitleMask & 1 != 0) title,
      if (subtitleMask & 2 != 0) reference,
      if (subtitleMask & 4 != 0)
        TurnNotificationService.localizedAttemptDetail(
          context.sharedL10n,
          detail!,
        ),
    ];
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      leading: Icon(
        switch (iconCode) {
          0 => Icons.check_circle_outline,
          1 => Icons.remove_circle_outline,
          2 => Icons.help_outline,
          _ => Icons.error_outline,
        },
        color: switch (toneCode) {
          0 => scheme.primary,
          1 => scheme.error,
          _ => scheme.onSurfaceVariant,
        },
      ),
      title: Text('${_stamp(context, a.at)} · ${a.kind} · ${a.outcome}'),
      subtitle: lines.isEmpty
          ? null
          : Text(
              lines.join('\n'),
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final service = TurnNotificationService.shared;
    return SafeArea(
      child: ValueListenableBuilder<List<NotificationAttempt>>(
        valueListenable: TurnNotificationService.recentAttempts,
        builder: (context, attempts, _) {
          final recentMask = _rnCode(
            () => rust_sp.spRecentMask(
              permission: service.permissionGranted,
              masterOn: notificationPrefs.value.enabled,
              attemptCount: attempts.length,
            ),
            () =>
                (service.permissionGranted ? 1 : 0) |
                (notificationPrefs.value.enabled ? 2 : 0) |
                (attempts.isEmpty ? 4 : 0),
            min: 0,
            max: 7,
          );
          return ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * 0.7,
            ),
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              children: [
                Text(
                  context.l10n.ng_recent_notifications,
                  style: theme.textTheme.titleMedium,
                ),
                const SizedBox(height: 4),
                Text(
                  [
                    recentMask & 1 != 0
                        ? context.l10n.ng_notify_permission_granted
                        : context.l10n.ng_notify_permission_denied,
                    recentMask & 2 != 0
                        ? context.l10n.ng_notify_master_on
                        : context.l10n.ng_notify_master_off,
                  ].join(' · '),
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 8),
                if (recentMask & 4 != 0)
                  Text(
                    context.l10n.ng_recent_notifications_empty,
                    style: theme.textTheme.bodySmall,
                  ),
                for (final a in attempts) _attemptTile(context, a, scheme),
              ],
            ),
          );
        },
      ),
    );
  }
}
