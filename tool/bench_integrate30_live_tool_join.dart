// Reproducible bench for the integrate30 O(n) live-tool join
// (lib/core/utils/chat_display_items.dart): the old shape rescanned
// liveTools with `any` for every queued tool (O(n*m)); the new shape
// builds identity/toolId Sets once (O(n+m)) and probes them in O(1).
//
// Run from the repository root:
//   dart run tool/bench_integrate30_live_tool_join.dart
//
// Deterministic payload: seed 20261225, sizes 0/1/256/1000/10000,
// duplicate identity/toolId planted at the end of the live list.
// 30 rounds, ABBA order (old,new,new,old alternating per round pair)
// to cancel order bias. Prints median/p95 per shape, win count, and
// a checksum that must be identical between shapes.
import 'dart:io';
import 'dart:math';

typedef _Tool = ({String identity, String? toolId});

List<bool> _oldKeep(List<_Tool> live, List<_Tool> queue) => [
  for (final a in queue)
    !(live.any((l) => l.identity == a.identity) ||
        live.any((l) => l.toolId != null && l.toolId == a.toolId)),
];

List<bool> _newKeep(List<_Tool> live, List<_Tool> queue) {
  final identities = {for (final l in live) l.identity};
  final toolIds = {
    for (final l in live)
      if (l.toolId != null) l.toolId!,
  };
  return [
    for (final a in queue)
      !(identities.contains(a.identity) || toolIds.contains(a.toolId)),
  ];
}

int _checksum(List<bool> keep) {
  var sum = 0;
  for (var i = 0; i < keep.length; i++) {
    if (keep[i]) sum += i + 1;
  }
  return sum;
}

double _median(List<int> samples) {
  final sorted = [...samples]..sort();
  final mid = sorted.length ~/ 2;
  return sorted.length.isOdd
      ? sorted[mid].toDouble()
      : (sorted[mid - 1] + sorted[mid]) / 2;
}

int _p95(List<int> samples) {
  final sorted = [...samples]..sort();
  return sorted[((sorted.length * 95) / 100).ceil() - 1];
}

void main() {
  stdout.writeln(
    'bench integrate30 live-tool join seed=20261225 rounds=30 ABBA',
  );
  for (final n in [0, 1, 256, 1000, 10000]) {
    final rng = Random(20261225);
    final live = <_Tool>[
      for (var i = 0; i < n; i++)
        (
          identity: 'tool:${rng.nextInt(n + 1)}',
          toolId: 'call-${rng.nextInt(n + 1)}',
        ),
    ];
    final queue = <_Tool>[
      for (var i = 0; i < n; i++)
        (
          identity: 'tool:${rng.nextInt(n + 1)}',
          toolId: 'call-${rng.nextInt(n + 1)}',
        ),
    ];
    if (n > 1) {
      // Duplicate identity/toolId at the very end of the live list.
      live[n - 1] = live[0];
      queue[n - 1] = live[0];
    }
    // Warm-up + checksum identity gate.
    final oldChecksum = _checksum(_oldKeep(live, queue));
    final newChecksum = _checksum(_newKeep(live, queue));
    if (oldChecksum != newChecksum) {
      stderr.writeln(
        'checksum mismatch n=$n old=$oldChecksum new=$newChecksum',
      );
      exitCode = 1;
      return;
    }
    final oldSamples = <int>[];
    final newSamples = <int>[];
    var newWins = 0;
    for (var round = 0; round < 30; round++) {
      int timeOld() {
        final sw = Stopwatch()..start();
        _checksum(_oldKeep(live, queue));
        return sw.elapsedMicroseconds;
      }

      int timeNew() {
        final sw = Stopwatch()..start();
        _checksum(_newKeep(live, queue));
        return sw.elapsedMicroseconds;
      }

      // ABBA: even rounds old->new, odd rounds new->old.
      final int oldUs;
      final int newUs;
      if (round.isEven) {
        oldUs = timeOld();
        newUs = timeNew();
      } else {
        newUs = timeNew();
        oldUs = timeOld();
      }
      oldSamples.add(oldUs);
      newSamples.add(newUs);
      if (newUs < oldUs) newWins++;
    }
    final oldMedian = _median(oldSamples);
    final newMedian = _median(newSamples);
    final delta = oldMedian == 0
        ? 0.0
        : (newMedian - oldMedian) / oldMedian * 100;
    stdout.writeln(
      'n=$n old_median_us=${oldMedian.toStringAsFixed(1)} '
      'old_p95_us=${_p95(oldSamples)} '
      'new_median_us=${newMedian.toStringAsFixed(1)} '
      'new_p95_us=${_p95(newSamples)} '
      'median_delta_pct=${delta.toStringAsFixed(2)} '
      'new_wins=$newWins/30 checksum=$oldChecksum',
    );
  }
}
