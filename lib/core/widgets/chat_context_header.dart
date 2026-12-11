import 'package:flutter/material.dart';

import '../services/model_admin.dart';
import '../theme/hermes_theme.dart';

import 'package:hermes_android/core/l10n/l10n.dart';

import '../../src/rust/api/chat_context_header.dart' as rust_cch;
import '../../src/rust/frb_generated.dart' show RustLib;

int _cchInt(int Function() c, int Function() f) {
  try {
    return c();
  } catch (_) {
    _noteCch();
    return f();
  }
}

bool _cchInit = false;
void _noteCch() {
  if (!_cchInit) {
    _cchInit = true;
    RustLib.init().catchError((_) {});
  }
}

/// Transport state shown in the sticky chat context header.
enum ChatConnectionStatus {
  connecting('connecting'),
  connected('connected'),
  reconnecting('reconnecting'),
  offline('offline');

  final String label;
  const ChatConnectionStatus(this.label);
}

/// Sticky context row under the chat title.
///
/// Keeps the four decisions that affect a turn visible while messages scroll:
/// Project, effective model, reasoning effort, and connection state. It is
/// deliberately horizontally scrollable instead of wrapping into the chat,
/// so large text and narrow phones never clip or grow the AppBar unpredictably.
class ChatContextHeader extends StatelessWidget {
  final String? projectName;
  final String model;
  final String reasoningEffort;
  final String? reasoningEffortWire;
  final String connectionLabel;
  final ChatConnectionStatus connectionStatus;

  const ChatContextHeader({
    required this.model,
    required this.reasoningEffort,
    required this.connectionLabel,
    this.reasoningEffortWire,
    required this.connectionStatus,
    this.projectName,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = HermesTokens.of(context);
    final project = projectName?.trim();

    return Material(
      color: tokens.raised,
      child: SizedBox(
        height: _cchInt(
          () => rust_cch.cchHeaderHeightCode(),
          () => 48,
        ).toDouble(),
        width: double.infinity,
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(
            horizontal: HermesSpacing.md,
            vertical: HermesSpacing.xs,
          ),
          child: Row(
            children: [
              _ContextChip(
                icon: Icons.folder_outlined,
                label:
                    _cchInt(
                          () => rust_cch.cchProjectLabelCode(
                            projectMissingOrEmpty:
                                project == null || project.isEmpty,
                          ),
                          () => project == null || project.isEmpty ? 1 : 0,
                        ) ==
                        1
                    ? context.l10n.unassigned
                    : project!,
              ),
              const SizedBox(width: HermesSpacing.sm),
              _ContextChip(icon: Icons.smart_toy_outlined, label: model),
              const SizedBox(width: HermesSpacing.sm),
              _ContextChip(
                icon: Icons.psychology_outlined,
                label: _effortChip(context),
              ),
              const SizedBox(width: HermesSpacing.sm),
              Semantics(
                label: context.l10n.connection_status_label(
                  connectionLabel,
                  connectionStatus.label,
                ),
                container: true,
                child: ExcludeSemantics(
                  child: _ContextChip(
                    icon: _connectionIcon(),
                    iconColor: _connectionColor(context),
                    label: connectionLabel,
                    trailingLabel:
                        _cchInt(
                              () => rust_cch.cchTrailingLabelCode(
                                statusIndex: _cchStatusIndex,
                              ),
                              () =>
                                  connectionStatus ==
                                      ChatConnectionStatus.connected
                                  ? 0
                                  : 1,
                            ) ==
                            0
                        ? null
                        : '· ${connectionStatus.label}',
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // Canonical code for Rust: connected=0, connecting=1, reconnecting=2,
  // offline=3. Enum index differs (connecting=0, connected=1); do not pass it.
  int get _cchStatusIndex => switch (connectionStatus) {
    ChatConnectionStatus.connected => 0,
    ChatConnectionStatus.connecting => 1,
    ChatConnectionStatus.reconnecting => 2,
    ChatConnectionStatus.offline => 3,
  };

  IconData _connectionIcon() {
    return switch (_cchInt(
      () => rust_cch.cchConnectionIconCode(statusIndex: _cchStatusIndex),
      () => switch (connectionStatus) {
        ChatConnectionStatus.connected => 0,
        ChatConnectionStatus.connecting ||
        ChatConnectionStatus.reconnecting => 1,
        ChatConnectionStatus.offline => 2,
      },
    )) {
      0 => Icons.circle,
      1 => Icons.sync,
      _ => Icons.cloud_off_outlined,
    };
  }

  Color _connectionColor(BuildContext context) {
    final tokens = HermesTokens.of(context);
    return switch (_cchInt(
      () => rust_cch.cchConnectionColorCode(statusIndex: _cchStatusIndex),
      () => switch (connectionStatus) {
        ChatConnectionStatus.connected => 0,
        ChatConnectionStatus.connecting ||
        ChatConnectionStatus.reconnecting => 1,
        ChatConnectionStatus.offline => 2,
      },
    )) {
      0 => tokens.success,
      1 => tokens.warning,
      _ => tokens.danger,
    };
  }

  String _effortChip(BuildContext context) {
    final clamp = reasoningEffortClamp(reasoningEffort, reasoningEffortWire);
    if (_cchInt(
          () => rust_cch.cchEffortChipCode(clampIsNull: clamp == null),
          () => clamp == null ? 1 : 0,
        ) ==
        1) {
      return _reasoningLabel(context, reasoningEffort);
    }
    return '${_reasoningLabel(context, clamp!.picked)}→${_reasoningLabel(context, clamp.wire)}';
  }

  String _reasoningLabel(BuildContext context, String value) {
    final normalized = value.trim().toLowerCase();
    final normalizedIndex = switch (normalized) {
      '' || 'none' => 0,
      'minimal' => 1,
      'low' => 2,
      'medium' => 3,
      'high' => 4,
      'xhigh' => 5,
      'max' => 6,
      'ultra' => 7,
      _ => -1,
    };
    return switch (_cchInt(
      () => rust_cch.cchReasoningLabelCode(normalizedIndex: normalizedIndex),
      () => normalizedIndex,
    )) {
      0 => context.l10n.reasoning_off,
      1 => context.l10n.reasoning_minimal,
      2 => context.l10n.reasoning_low,
      3 => context.l10n.reasoning_medium,
      4 => context.l10n.reasoning_high,
      5 => context.l10n.extra_high,
      6 => context.l10n.reasoning_max,
      7 => context.l10n.reasoning_ultra,
      _ => value,
    };
  }
}

class _ContextChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final String? trailingLabel;
  final Color? iconColor;

  const _ContextChip({
    required this.icon,
    required this.label,
    this.trailingLabel,
    this.iconColor,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = HermesTokens.of(context);
    return Container(
      constraints:
          _cchInt(
                () => rust_cch.cchChipConstraintsCode(
                  trailingIsNull: trailingLabel == null,
                ),
                () => trailingLabel == null ? 1 : 0,
              ) ==
              1
          ? BoxConstraints(
              maxWidth: _cchInt(
                () => rust_cch.cchChipMaxWidthCode(),
                () => 220,
              ).toDouble(),
            )
          : null,
      padding: const EdgeInsets.symmetric(
        horizontal: HermesSpacing.sm,
        vertical: HermesSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(HermesRadius.sm),
        border: Border.all(color: tokens.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size: _cchInt(
              () => rust_cch.cchIconSizeCode(),
              () => 13,
            ).toDouble(),
            color:
                _cchInt(
                      () => rust_cch.cchIconColorCode(
                        iconColorIsNull: iconColor == null,
                      ),
                      () => iconColor == null ? 1 : 0,
                    ) ==
                    1
                ? tokens.muted
                : iconColor,
          ),
          SizedBox(
            width: _cchInt(
              () => rust_cch.cchLabelGapCode(),
              () => 5,
            ).toDouble(),
          ),
          ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: _cchInt(
                () => rust_cch.cchLabelMaxWidthCode(),
                () => 160,
              ).toDouble(),
            ),
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: tokens.typography.label.copyWith(color: tokens.onSurface),
            ),
          ),
          if (_cchInt(
                () => rust_cch.cchTrailingSectionCode(
                  trailingIsNull: trailingLabel == null,
                ),
                () => trailingLabel == null ? 0 : 1,
              ) ==
              1) ...[
            SizedBox(
              width: _cchInt(
                () => rust_cch.cchTrailingGapCode(),
                () => 4,
              ).toDouble(),
            ),
            Text(
              trailingLabel!,
              maxLines: 1,
              style: tokens.typography.label.copyWith(
                color:
                    _cchInt(
                          () => rust_cch.cchTrailingColorCode(
                            iconColorIsNull: iconColor == null,
                          ),
                          () => iconColor == null ? 1 : 0,
                        ) ==
                        1
                    ? tokens.onSurface
                    : iconColor,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
