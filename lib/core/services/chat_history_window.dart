import '../../src/rust/api/history_quick.dart' as rust_history;
import '../../src/rust/frb_generated.dart' show RustLib;
import '../utils/chat_display_items.dart';

bool _rustHistoryInitStarted = false;

void _rustHistoryFallbackInit() {
  if (_rustHistoryInitStarted) return;
  _rustHistoryInitStarted = true;
  RustLib.init().catchError((Object _) {});
}

typedef MessagePageFetcher =
    Future<List<Map<String, dynamic>>> Function(int offset);

/// A bounded latest-first scan of raw rows. Tool calls/results can consume an
/// entire page without producing a single conversation bubble.
class ChatHistoryPageBatch {
  const ChatHistoryPageBatch(this.rows, this.rawCount, this.hasOlder);

  final List<Map<String, dynamic>> rows;
  final int rawCount;
  final bool hasOlder;
}

class ChatHistoryWindow {
  static const pageSize = 50;
  // Covers ordinary long tool runs without transferring an unbounded transcript.
  // Work beyond this window remains reachable with Load more.
  static const initialPageBudget = 12;

  List<Map<String, dynamic>> rows = [];
  int _olderOffset = 0;
  bool hasOlder = false;
  bool _initialized = false;

  int get olderOffset => _olderOffset;

  static int? _rowId(Map<String, dynamic> row) {
    final id = row['id'];
    if (id is int) return id;
    try {
      final plan = rust_history.historyRowIdPlan(
        isNum: id is num,
        numValue: id is num ? id.toDouble() : 0,
        text: id is num ? '' : (id?.toString() ?? ''),
      );
      if (plan.isNotEmpty && plan[0] == 1) return plan[1].toInt();
      if (plan.isNotEmpty && plan[0] == 0) return null;
    } catch (_) {
      _rustHistoryFallbackInit();
    }
    return _rowIdDart(row);
  }

  static int? _rowIdDart(Map<String, dynamic> row) {
    final id = row['id'];
    if (id is int) return id;
    if (id is num && id.isFinite && id == id.truncate()) return id.toInt();
    return int.tryParse(id?.toString() ?? '');
  }

  /// Fetch at most twelve raw pages on a cold open, stopping as soon as both
  /// sides of the conversation are visible or the server reaches its end.
  /// Subsequent refreshes usually need only the first page. An explicit
  /// persistence receipt may request additional fresh context, within the same
  /// page budget; already retained rows are never fresh confirmation context.
  /// A failed additional page keeps the usable first page.
  Future<ChatHistoryPageBatch> fetchRecent(
    MessagePageFetcher fetch, {
    bool Function()? shouldContinue,
    bool forceColdScan = false,
    bool Function(List<Map<String, dynamic>> rows)? needsContext,
  }) async {
    final first = await fetch(0);
    final pages = <List<Map<String, dynamic>>>[first];
    var count = first.length;
    var hasMore = first.length == pageSize;
    // An owner seed can already offer a valid Load more cursor while the
    // route's first physical read still owes its bounded cold-open scan.
    final needsFirst = needsContext?.call(first);
    var scanGate = !_initialized || forceColdScan || needsFirst == true;
    try {
      scanGate =
          rust_history.historyScanGateCode(
            initialized: _initialized,
            forceCold: forceColdScan,
            needsContext: needsFirst == null ? -1 : (needsFirst ? 1 : 0),
          ) ==
          1;
    } catch (_) {
      _rustHistoryFallbackInit();
    }
    if (scanGate) {
      while (hasMore && pages.length < initialPageBudget) {
        if (shouldContinue != null && !shouldContinue()) break;
        final combined = pages.reversed.expand((page) => page).toList();
        final bubbles = buildChatDisplayItems(
          messages: combined,
        ).whereType<Map<String, dynamic>>();
        final hasUser = bubbles.any((row) => row['role'] == 'user');
        final hasAssistant = bubbles.any((row) => row['role'] == 'assistant');
        final needsCombined = needsContext?.call(combined);
        var stopScan = hasUser && hasAssistant && needsCombined != true;
        try {
          stopScan =
              rust_history.historyScanStopCode(
                hasUser: hasUser,
                hasAssistant: hasAssistant,
                needsContext: needsCombined == null
                    ? -1
                    : (needsCombined ? 1 : 0),
              ) ==
              1;
        } catch (_) {
          _rustHistoryFallbackInit();
        }
        if (stopScan) {
          break;
        }
        try {
          final older = await fetch(count);
          pages.add(older);
          count += older.length;
          hasMore = older.length == pageSize;
        } catch (_) {
          // A usable recent page must not become an error screen just because
          // older context failed. The Load more action can retry it.
          break;
        }
      }
    }
    return ChatHistoryPageBatch(
      pages.reversed.expand((page) => page).toList(),
      count,
      hasMore,
    );
  }

  /// Merge by durable row identity, never by text/role (repeated prompts are
  /// valid). The API returns each raw page in chronological order even with
  /// `order=latest`, so numeric row IDs restore order across sliding windows.
  void acceptRecent(ChatHistoryPageBatch batch) {
    final cut = _cut;
    if (cut != null && batch.rows.any((row) => _archived(row, cut))) {
      // The server still lists a row the cut hid: the rewind did not take
      // there, so the fresh page is the truth and the rows come back.
      _cut = null;
    }
    var cursorDone = false;
    try {
      final plan = rust_history.historyAcceptPlan(
        initialized: _initialized,
        olderOffset: _olderOffset.toDouble(),
        rawCount: batch.rawCount.toDouble(),
        batchHasOlder: batch.hasOlder,
        wasHasOlder: hasOlder,
        previousIds: [
          for (final id in rows.map(_rowId).whereType<int>()) id.toDouble(),
        ],
        incomingIds: [
          for (final id in batch.rows.map(_rowId).whereType<int>().toSet())
            id.toDouble(),
        ],
      );
      if (plan.length == 3) {
        _olderOffset = plan[0].toInt();
        hasOlder = plan[1] == 1;
        _initialized = plan[2] == 1;
        cursorDone = true;
      }
    } catch (_) {
      _rustHistoryFallbackInit();
    }
    if (!cursorDone) {
      final previousMax = rows
          .map(_rowId)
          .whereType<int>()
          .fold<int>(0, (maximum, id) => id > maximum ? id : maximum);
      if (!_initialized) {
        _olderOffset = batch.rawCount;
        hasOlder = batch.hasOlder;
        _initialized = true;
      } else {
        final previousIds = rows.map(_rowId).whereType<int>().toSet();
        final incomingIds = batch.rows.map(_rowId).whereType<int>().toSet();
        if (incomingIds.isNotEmpty &&
            previousIds.isNotEmpty &&
            incomingIds.intersection(previousIds).isEmpty) {
          _olderOffset = batch.rawCount;
        } else {
          _olderOffset += incomingIds.where((id) => id > previousMax).length;
        }
        if (batch.hasOlder) hasOlder = true;
      }
    }
    rows = _merge(rows, batch.rows);
  }

  void acceptOlder(List<Map<String, dynamic>> older) {
    _olderOffset += older.length;
    hasOlder = older.length == pageSize;
    rows = _merge(older, rows);
  }

  /// An app-owner observation supplies usable rows, not a physical route page.
  /// In particular it must not reset/advance an in-flight older-page cursor or
  /// mark a cold route scan initialized. Physical batches retain that authority.
  void mergeObservedRows(List<Map<String, dynamic>> latest) {
    rows = _merge(rows, latest);
  }

  /// The rows an accepted rewind archived: from its target row through the
  /// newest row known when it was accepted. Rows saved after it have higher
  /// ids and are never hidden.
  ({int from, int through})? _cut;

  static bool _archived(
    Map<String, dynamic> row,
    ({int from, int through}) cut,
  ) {
    final id = _rowId(row);
    try {
      final code = rust_history.historyArchivedCode(
        hasId: id != null,
        id: (id ?? 0).toDouble(),
        from: cut.from.toDouble(),
        through: cut.through.toDouble(),
      );
      if (code >= 0) return code == 1;
    } catch (_) {
      _rustHistoryFallbackInit();
    }
    return id != null && id >= cut.from && id <= cut.through;
  }

  /// The gateway accepted a rewind at row [from]: that turn and everything
  /// after it are archived, so they leave the window at once (Desktop's
  /// `applyRewindOptimistic`) and a stale observation cannot bring them
  /// back. [through] is the newest row the transcript had then. The next
  /// fresh latest page reconciles ([acceptRecent]).
  void applyRewind(int from, {int? through}) {
    try {
      final ids = [for (final row in rows) _rowId(row)];
      final plan = rust_history.historyRewindPlan(
        ids: [for (final id in ids) (id ?? 0).toDouble()],
        has: [for (final id in ids) id != null],
        from: from.toDouble(),
        hasThrough: through != null,
        through: (through ?? 0).toDouble(),
        olderOffset: _olderOffset.toDouble(),
      );
      final sep = plan.indexOf(-1);
      if (plan.length >= 3 && sep > 0) {
        _cut = (from: from, through: plan[0].toInt());
        rows = [for (var i = 1; i < sep; i++) rows[plan[i].toInt()]];
        _olderOffset = plan[sep + 1].toInt();
        return;
      }
    } catch (_) {
      _rustHistoryFallbackInit();
    }
    final newest = rows
        .map(_rowId)
        .whereType<int>()
        .fold<int>(from, (maximum, id) => id > maximum ? id : maximum);
    final cut = (
      from: from,
      through: through != null && through > newest ? through : newest,
    );
    final kept = [
      for (final row in rows)
        if (_rowId(row) != null && !_archived(row, cut)) row,
    ];
    final removed = rows.length - kept.length;
    _cut = cut;
    rows = kept;
    _olderOffset = removed >= _olderOffset ? 0 : _olderOffset - removed;
  }

  List<Map<String, dynamic>> _merge(
    List<Map<String, dynamic>> older,
    List<Map<String, dynamic>> newer,
  ) {
    try {
      final combined = [...older, ...newer];
      final ids = [for (final row in combined) _rowId(row)];
      final plan = rust_history.historyMergePlan(
        ids: [for (final id in ids) (id ?? 0).toDouble()],
        has: [for (final id in ids) id != null],
        newerStart: older.length,
        hasCut: _cut != null,
        cutFrom: (_cut?.from ?? 0).toDouble(),
        cutThrough: (_cut?.through ?? 0).toDouble(),
      );
      final sep = plan.indexOf(-1);
      if (sep >= 0) {
        return [
          for (var i = 0; i < sep; i++) combined[plan[i]],
          for (var i = sep + 1; i < plan.length; i++) combined[plan[i]],
        ];
      }
    } catch (_) {
      _rustHistoryFallbackInit();
    }
    final cut = _cut;
    final byId = <int, Map<String, dynamic>>{};
    // Without a durable key, old latest-window rows cannot be reconciled.
    final withoutId = newer.where((row) => _rowId(row) == null).toList();
    for (final row in [...older, ...newer]) {
      final id = _rowId(row);
      if (id != null && (cut == null || !_archived(row, cut))) {
        byId[id] = row;
      }
    }
    final ids = byId.keys.toList()..sort();
    // Legacy rows without IDs cannot be safely matched across refreshes.
    // Keep only the latest fetched set, never duplicate it by content.
    return [for (final id in ids) byId[id]!, ...withoutId];
  }
}
