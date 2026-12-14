import '../../src/rust/api/history_quick.dart' as rust_history;
import '../utils/chat_display_items.dart';

/// Rust chat-history plan failed/malformed. Fail-loud, fence at callers.
final class ChatHistoryPlanError extends StateError {
  ChatHistoryPlanError(super.message);
}

T _chPlan<T>(T Function() call) {
  try {
    return call();
  } on ChatHistoryPlanError {
    rethrow;
  } catch (_) {
    throw ChatHistoryPlanError('chat history plan failed');
  }
}

bool _hasUnpairedSurrogate(String s) {
  final units = s.codeUnits;
  for (var i = 0; i < units.length; i++) {
    final c = units[i];
    if (c >= 0xd800 && c <= 0xdbff) {
      if (i + 1 >= units.length ||
          units[i + 1] < 0xdc00 ||
          units[i + 1] > 0xdfff) {
        return true;
      }
      i++;
    } else if (c >= 0xdc00 && c <= 0xdfff) {
      return true;
    }
  }
  return false;
}

const _exactLimit = 9007199254740992; // 2^53
bool _inexact(int v) => v.abs() > _exactLimit;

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
    final text = id is num ? '' : (id?.toString() ?? '');
    if (_hasUnpairedSurrogate(text)) return _rowIdDart(row);
    // Unicode-ws di wilayah trim (mis. NBSP sesudah spasi ASCII): trim
    // Dart berkuasa, Rust hanya decline di edge non-ASCII.
    final asciiTrimmed = text
        .replaceFirst(RegExp(r'^[ \t\n\v\f\r]+'), '')
        .replaceFirst(RegExp(r'[ \t\n\v\f\r]+$'), '');
    if (asciiTrimmed.trim() != asciiTrimmed) return _rowIdDart(row);
    final twin = _rowIdDart(row);
    final plan = _chPlan(
      () => rust_history.historyRowIdPlan(
        isNum: id is num,
        numValue: id is num ? id.toDouble() : 0,
        text: text,
      ),
    );
    if (plan.length == 1 && plan[0] == -1) {
      // Decline sah: f64 tak exact / trim unicode / parse >2^53.
      final parsed = int.tryParse(text);
      final trigger =
          (id is num &&
              id.isFinite &&
              id == id.truncate() &&
              id.abs() > _exactLimit) ||
          (text.isNotEmpty &&
              (text.codeUnitAt(0) > 127 ||
                  text.codeUnitAt(text.length - 1) > 127)) ||
          (parsed != null && _inexact(parsed));
      if (!trigger) throw ChatHistoryPlanError('historyRowIdPlan decline');
      return twin;
    }
    if (plan.length == 1 && plan[0] == 0 && twin == null) return null;
    if (plan.length == 2 && plan[0] == 1 && plan[1] == twin?.toDouble()) {
      return twin;
    }
    throw ChatHistoryPlanError('historyRowIdPlan payload');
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
    final scanGateTwin = !_initialized || forceColdScan || needsFirst == true;
    final scanGateCode = _chPlan(
      () => rust_history.historyScanGateCode(
        initialized: _initialized,
        forceCold: forceColdScan,
        needsContext: needsFirst == null ? -1 : (needsFirst ? 1 : 0),
      ),
    );
    if (scanGateCode != (scanGateTwin ? 1 : 0)) {
      throw ChatHistoryPlanError('historyScanGateCode payload');
    }
    final scanGate = scanGateTwin;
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
        final stopTwin = hasUser && hasAssistant && needsCombined != true;
        final stopCode = _chPlan(
          () => rust_history.historyScanStopCode(
            hasUser: hasUser,
            hasAssistant: hasAssistant,
            needsContext: needsCombined == null ? -1 : (needsCombined ? 1 : 0),
          ),
        );
        if (stopCode != (stopTwin ? 1 : 0)) {
          throw ChatHistoryPlanError('historyScanStopCode payload');
        }
        final stopScan = stopTwin;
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
    // Keputusan cut + plan + merge dihitung dulu; assign atomik di akhir
    // supaya PlanError tidak meninggalkan state separuh.
    final nextCut =
        (cut != null && batch.rows.any((row) => _archived(row, cut)))
        ? null
        : cut;
    final previousIds = rows.map(_rowId).whereType<int>().toList();
    final incomingIds = batch.rows.map(_rowId).whereType<int>().toSet();
    final previousMax = previousIds.fold<int>(
      0,
      (maximum, id) => id > maximum ? id : maximum,
    );
    final int twinOffset;
    final bool twinHasOlder;
    if (!_initialized) {
      twinOffset = batch.rawCount;
      twinHasOlder = batch.hasOlder;
    } else {
      twinOffset =
          (incomingIds.isNotEmpty &&
              previousIds.isNotEmpty &&
              incomingIds.intersection(previousIds.toSet()).isEmpty)
          ? batch.rawCount
          : _olderOffset + incomingIds.where((id) => id > previousMax).length;
      twinHasOlder = hasOlder || batch.hasOlder;
    }
    final plan = _chPlan(
      () => rust_history.historyAcceptPlan(
        initialized: _initialized,
        olderOffset: _olderOffset.toDouble(),
        rawCount: batch.rawCount.toDouble(),
        batchHasOlder: batch.hasOlder,
        wasHasOlder: hasOlder,
        previousIds: [for (final id in previousIds) id.toDouble()],
        incomingIds: [for (final id in incomingIds) id.toDouble()],
      ),
    );
    if (plan.length == 1 && plan[0] == -1) {
      final trigger =
          _inexact(_olderOffset) ||
          _inexact(batch.rawCount) ||
          previousIds.any(_inexact) ||
          incomingIds.any(_inexact);
      if (!trigger) throw ChatHistoryPlanError('historyAcceptPlan decline');
    } else if (plan.length != 3 ||
        plan[0] != twinOffset.toDouble() ||
        plan[1] != (twinHasOlder ? 1 : 0) ||
        plan[2] != 1) {
      throw ChatHistoryPlanError('historyAcceptPlan payload');
    }
    final merged = _merge(rows, batch.rows, cut: nextCut);
    _cut = nextCut;
    _olderOffset = twinOffset;
    hasOlder = twinHasOlder;
    _initialized = true;
    rows = merged;
  }

  void acceptOlder(List<Map<String, dynamic>> older) {
    final merged = _merge(older, rows, cut: _cut);
    _olderOffset += older.length;
    hasOlder = older.length == pageSize;
    rows = merged;
  }

  /// An app-owner observation supplies usable rows, not a physical route page.
  /// In particular it must not reset/advance an in-flight older-page cursor or
  /// mark a cold route scan initialized. Physical batches retain that authority.
  void mergeObservedRows(List<Map<String, dynamic>> latest) {
    rows = _merge(rows, latest, cut: _cut);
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
    final twin = id != null && id >= cut.from && id <= cut.through;
    final code = _chPlan(
      () => rust_history.historyArchivedCode(
        hasId: id != null,
        id: (id ?? 0).toDouble(),
        from: cut.from.toDouble(),
        through: cut.through.toDouble(),
      ),
    );
    if (code == -1) {
      final trigger =
          (id != null && _inexact(id)) ||
          _inexact(cut.from) ||
          _inexact(cut.through);
      if (!trigger) throw ChatHistoryPlanError('historyArchivedCode decline');
      return twin;
    }
    if (code != (twin ? 1 : 0)) {
      throw ChatHistoryPlanError('historyArchivedCode payload');
    }
    return twin;
  }

  /// The gateway accepted a rewind at row [from]: that turn and everything
  /// after it are archived, so they leave the window at once (Desktop's
  /// `applyRewindOptimistic`) and a stale observation cannot bring them
  /// back. [through] is the newest row the transcript had then. The next
  /// fresh latest page reconciles ([acceptRecent]).
  void applyRewind(int from, {int? through}) {
    final ids = [for (final row in rows) _rowId(row)];
    final newest = ids.whereType<int>().fold<int>(
      from,
      (maximum, id) => id > maximum ? id : maximum,
    );
    final cut = (
      from: from,
      through: through != null && through > newest ? through : newest,
    );
    final keptIdx = [
      for (var i = 0; i < rows.length; i++)
        if (ids[i] != null && !(ids[i]! >= cut.from && ids[i]! <= cut.through))
          i,
    ];
    final removed = rows.length - keptIdx.length;
    final twinOffset = removed >= _olderOffset ? 0 : _olderOffset - removed;
    final plan = _chPlan(
      () => rust_history.historyRewindPlan(
        ids: [for (final id in ids) (id ?? 0).toDouble()],
        has: [for (final id in ids) id != null],
        from: from.toDouble(),
        hasThrough: through != null,
        through: (through ?? 0).toDouble(),
        olderOffset: _olderOffset.toDouble(),
      ),
    );
    if (plan.length == 1 && plan[0] == -2) {
      final trigger =
          _inexact(from) ||
          (through != null && _inexact(through)) ||
          _inexact(_olderOffset) ||
          ids.whereType<int>().any(_inexact);
      if (!trigger) throw ChatHistoryPlanError('historyRewindPlan decline');
    } else {
      // Parse dari belakang: [through, keptIdx..., -1, offset]; through
      // sah bisa -1 sehingga indexOf(-1) tidak boleh dipakai.
      final expected = <double>[
        cut.through.toDouble(),
        for (final i in keptIdx) i.toDouble(),
        -1,
        twinOffset.toDouble(),
      ];
      if (plan.length != expected.length ||
          !List.generate(
            plan.length,
            (i) => plan[i] == expected[i],
          ).every((ok) => ok)) {
        throw ChatHistoryPlanError('historyRewindPlan payload');
      }
    }
    _cut = cut;
    rows = [for (final i in keptIdx) rows[i]];
    _olderOffset = twinOffset;
  }

  List<Map<String, dynamic>> _merge(
    List<Map<String, dynamic>> older,
    List<Map<String, dynamic>> newer, {
    required ({int from, int through})? cut,
  }) {
    final combined = [...older, ...newer];
    final ids = [for (final row in combined) _rowId(row)];
    bool archivedPlain(int? id) =>
        id != null && cut != null && id >= cut.from && id <= cut.through;
    final byId = <int, int>{};
    for (var i = 0; i < combined.length; i++) {
      final id = ids[i];
      if (id != null && !archivedPlain(id)) byId[id] = i;
    }
    final sortedIds = byId.keys.toList()..sort();
    final twinIdx = <int>[
      for (final id in sortedIds) byId[id]!,
      for (var i = older.length; i < combined.length; i++)
        if (ids[i] == null) i,
    ];
    if (older.length > 2147483647) {
      return [for (final i in twinIdx) combined[i]];
    }
    final plan = _chPlan(
      () => rust_history.historyMergePlan(
        ids: [for (final id in ids) (id ?? 0).toDouble()],
        has: [for (final id in ids) id != null],
        newerStart: older.length,
        hasCut: cut != null,
        cutFrom: (cut?.from ?? 0).toDouble(),
        cutThrough: (cut?.through ?? 0).toDouble(),
      ),
    );
    if (plan.length == 1 && plan[0] == -2) {
      final trigger =
          (cut != null && (_inexact(cut.from) || _inexact(cut.through))) ||
          ids.whereType<int>().any(_inexact);
      if (!trigger) throw ChatHistoryPlanError('historyMergePlan decline');
      return [for (final i in twinIdx) combined[i]];
    }
    final sep = plan.indexOf(-1);
    if (sep < 0) throw ChatHistoryPlanError('historyMergePlan payload');
    final planIdx = <int>[
      for (var i = 0; i < sep; i++) plan[i],
      for (var i = sep + 1; i < plan.length; i++) plan[i],
    ];
    if (planIdx.length != twinIdx.length ||
        !List.generate(
          planIdx.length,
          (i) => planIdx[i] == twinIdx[i],
        ).every((ok) => ok)) {
      throw ChatHistoryPlanError('historyMergePlan payload');
    }
    return [for (final i in twinIdx) combined[i]];
  }
}
