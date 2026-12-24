import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../models/background_report.dart';
import '../services/remote_files_client.dart';
import '../services/tool_activity_group_pins.dart';
import '../utils/chat_display_items.dart';
import 'background_report_card.dart';
import 'gateway_activity_card.dart';
import 'gateway_insight_card.dart';
import 'media_artifact_card.dart';

import '../../src/rust/api/received_recovery_inspector.dart' as rust_rri;

final class ReceivedRecoveryPlanError extends StateError {
  ReceivedRecoveryPlanError(super.message);
}

int _rriInt(int Function() c, int min, int max) {
  final int v;
  try {
    v = c();
  } catch (e) {
    throw ReceivedRecoveryPlanError(
      'received recovery plan native failure: $e',
    );
  }
  if (v < min || v > max) {
    throw ReceivedRecoveryPlanError(
      'received recovery plan out of range: $v (min $min, max $max)',
    );
  }
  return v;
}

typedef RecoveryMessageBuilder =
    Widget Function(
      Map<String, dynamic> message,
      bool expanded,
      ValueChanged<bool> onExpansionChanged,
    );

/// Frozen, read-only received output. It owns its own visit-local detail pins.
class ReceivedRecoveryInspector extends StatefulWidget {
  const ReceivedRecoveryInspector({
    required this.section,
    required this.verbose,
    required this.sourceIdentity,
    required this.filesClient,
    required this.messageBuilder,
    super.key,
  });

  final ChatDisplaySection section;
  final bool verbose;
  final Object sourceIdentity;
  final RemoteFilesDataSource Function() filesClient;
  final RecoveryMessageBuilder messageBuilder;

  @override
  State<ReceivedRecoveryInspector> createState() =>
      _ReceivedRecoveryInspectorState();
}

class _ReceivedRecoveryInspectorState extends State<ReceivedRecoveryInspector> {
  final _bucket = PageStorageBucket();
  final _scroll = ScrollController(keepScrollOffset: false);
  final _pins = <Object, bool>{};

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _pin(Object identity, bool expanded) {
    // Plan first (prospective count), so a PlanError cannot strand a
    // half-applied pin mutation inside setState.
    final prospective = _pins.containsKey(identity)
        ? _pins.length
        : _pins.length + 1;
    final evict =
        _rriInt(
          () => rust_rri.rriPinEvictCode(
            pinsCount: prospective,
            maxPins: ToolActivityGroupPins.maxPins,
          ),
          0,
          1,
        ) ==
        1;
    setState(() {
      _pins.remove(identity);
      _pins[identity] = expanded;
      if (evict) {
        _pins.remove(_pins.keys.first);
      }
    });
  }

  Widget _item(dynamic item) {
    // Fail-closed even if a malformed model_only row reaches the
    // inspector directly: never render it or its header.
    if (item is Map<String, dynamic> &&
        BackgroundReport.isHiddenDisplayRow(item)) {
      return const SizedBox.shrink();
    }
    final identity = chatDisplayItemIdentity(item);
    final expanded =
        _rriInt(
          () => rust_rri.rriExpandedCode(
            pinIsMissing: !_pins.containsKey(identity),
            pinnedExpanded: _pins[identity] ?? false,
          ),
          0,
          1,
        ) ==
        1;
    void pin(bool value) => _pin(identity, value);
    Widget child;
    final kind = _rriInt(
      () => rust_rri.rriItemKindCode(
        isToolGroup: item is ChatToolActivityGroup,
        isReasoning: item is ChatReasoningItem,
        isAttachment: item is ChatAttachmentItem,
      ),
      0,
      3,
    );
    if (kind == 0) {
      child = GatewayActivityCard(
        activities: (item as ChatToolActivityGroup).activities,
        verbose: widget.verbose,
        pinnedExpansion: expanded,
        onPinChanged: pin,
      );
    } else if (kind == 1) {
      child = GatewayReasoningCard(
        id: (item as ChatReasoningItem).id,
        text: item.text,
        pinnedExpansion: expanded,
        onPinChanged: pin,
      );
    } else if (kind == 2) {
      child = Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: MediaArtifactCard(
          ref: (item as ChatAttachmentItem).ref,
          filesClient: widget.filesClient,
          sourceIdentity: widget.sourceIdentity,
        ),
      );
    } else {
      final message = item as Map<String, dynamic>;
      final report = BackgroundReport.fromMessage(message);
      child =
          _rriInt(
                () => rust_rri.rriMessageKindCode(reportIsNull: report == null),
                0,
                1,
              ) ==
              0
          ? widget.messageBuilder(message, expanded, pin)
          : BackgroundReportCard(
              report: report!,
              initiallyExpanded: expanded,
              onExpansionChanged: pin,
            );
    }
    final fact = widget.section.outcomes[identity];
    final localPrompt =
        _rriInt(
          () => rust_rri.rriProvenanceCode(
            isMap: item is Map<String, dynamic>,
            roleIsUser: item is Map<String, dynamic> && item['role'] == 'user',
          ),
          0,
          1,
        ) ==
        1;
    final provenance = localPrompt
        ? context.l10n.local_prompt_context
        : context.l10n.received_output_badge;
    final outcome = switch (_rriInt(
      () => rust_rri.rriOutcomeCode(outcomeIndex: fact?.outcome.index ?? -1),
      -1,
      2,
    )) {
      0 => context.l10n.turn_completed,
      1 => context.l10n.turn_failed,
      2 => context.l10n.received_outcome_unknown,
      _ => null,
    };
    return KeyedSubtree(
      key: ValueKey(identity),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_rriInt(
                () => rust_rri.rriHeaderCode(
                  verbose: widget.verbose,
                  outcomeIsNull: outcome == null,
                ),
                0,
                2,
              ) !=
              0)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
              child: Text(
                outcome == null ? provenance : '$outcome · $provenance',
                style: Theme.of(context).textTheme.labelSmall,
              ),
            ),
          child,
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => FractionallySizedBox(
    heightFactor: .85,
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  context.l10n.received_output_heading,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              IconButton(
                key: const Key('chat-retained-received-close'),
                tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.close),
              ),
            ],
          ),
          Expanded(
            child: PageStorage(
              bucket: _bucket,
              child: ListView.builder(
                // A PageStorageKey here aliases ScrollPosition's double with every
                // unkeyed ExpansionTile's bool. Keep storage/pins explicit instead.
                key: const Key('retained-recovery-inspector'),
                controller: _scroll,
                itemCount: _rriInt(
                  () => rust_rri.rriItemCountCode(
                    itemsCount: widget.section.items.length,
                  ),
                  widget.section.items.length + 1,
                  widget.section.items.length + 1,
                ),
                itemBuilder: (context, index) =>
                    _rriInt(
                          () => rust_rri.rriRowKindCode(index: index),
                          0,
                          1,
                        ) ==
                        0
                    ? Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Column(
                          children: [
                            Text(context.l10n.received_output_explanation),
                            const SizedBox(height: 8),
                            Text(context.l10n.received_output_lifetime),
                          ],
                        ),
                      )
                    : _item(widget.section.items[index - 1]),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
