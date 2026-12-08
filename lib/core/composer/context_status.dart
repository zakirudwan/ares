import 'package:shared_preferences/shared_preferences.dart';

import '../../src/rust/api/context_status.dart' as rust_context;
import '../../src/rust/frb_generated.dart' show RustLib;

bool _rustContextInitStarted = false;

void _noteRustContextFailure() {
  if (!_rustContextInitStarted) {
    _rustContextInitStarted = true;
    RustLib.init().catchError((_) {});
  }
}

/// Status items that stay hidden until the user turns them on. Matches the
/// Desktop bar: cache, context, timers and throughput are diagnostics, not
/// the default chrome.
const kStatusHiddenByDefault = <String>{
  'cache-hit-rate',
  'context-usage',
  'running-timer',
  'session-timer',
  'tokens-per-second',
};

class StatusBarLayout {
  const StatusBarLayout(this.hidden);

  final Set<String> hidden;

  factory StatusBarLayout.defaults() =>
      StatusBarLayout(Set<String>.of(kStatusHiddenByDefault));

  bool visible(String id) {
    try {
      return rust_context.statusVisibleCode(hidden: hidden.toList(), id: id) ==
          1;
    } catch (_) {
      _noteRustContextFailure();
      return !hidden.contains(id);
    }
  }

  bool get isDefault {
    try {
      return rust_context.statusIsDefaultCode(hidden: hidden.toList()) == 1;
    } catch (_) {
      _noteRustContextFailure();
      return hidden.length == kStatusHiddenByDefault.length &&
          kStatusHiddenByDefault.every(hidden.contains);
    }
  }

  StatusBarLayout setVisible(String id, bool show) {
    final next = Set<String>.of(hidden);
    if (show) {
      next.remove(id);
    } else {
      next.add(id);
    }
    return StatusBarLayout(next);
  }

  StatusBarLayout reset() => StatusBarLayout.defaults();
}

const _statusLayoutKey = 'composer_status_hidden_v1';

/// The status bar the person chose, kept across launches (both layouts).
Future<StatusBarLayout> loadStatusLayout() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getStringList(_statusLayoutKey);
    return saved == null
        ? StatusBarLayout.defaults()
        : StatusBarLayout(saved.toSet());
  } catch (_) {
    return StatusBarLayout.defaults();
  }
}

Future<void> saveStatusLayout(StatusBarLayout layout) async {
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_statusLayoutKey, layout.hidden.toList()..sort());
  } catch (_) {
    // The choice still applies for this session.
  }
}

class ContextCategory {
  const ContextCategory({
    required this.id,
    required this.label,
    required this.tokens,
    this.color,
  });

  final String id;
  final String label;
  final int tokens;
  final String? color;
}

class ContextReading {
  const ContextReading({
    required this.categories,
    this.contextUsed,
    this.contextMax,
    this.contextPercent,
    this.estimated = false,
    this.usable = false,
  });

  final List<ContextCategory> categories;
  final int? contextUsed;
  final int? contextMax;
  final int? contextPercent;
  final bool estimated;

  /// False for a missing payload or a zeroed breakdown (no window and no
  /// categories). The meter stays dark instead of showing invented zeros.
  final bool usable;

  static const empty = ContextReading(categories: []);
}

class UsageReading {
  const UsageReading({
    this.cacheHitPct,
    this.avgTps,
    this.contextUsed,
    this.contextMax,
    this.contextPercent,
    this.estimated = false,
    this.compressions,
  });

  /// Present only when the payload sent `cache_hit_pct`. Zero is reported.
  final double? cacheHitPct;

  /// Present only when the payload sent `avg_tps`.
  final double? avgTps;
  final int? contextUsed;
  final int? contextMax;
  final int? contextPercent;
  final bool estimated;

  /// Present only when the payload sent `compressions`, including zero.
  final int? compressions;
}

int? _int(Object? value) {
  if (value is int) return value;
  if (value is num && value.isFinite) return value.round();
  return null;
}

double? _double(Object? value) {
  if (value is num && value.isFinite) return value.toDouble();
  return null;
}

/// Reads only fields the payload actually carried.
UsageReading parseUsageReading(Object? raw) {
  if (raw is! Map) return const UsageReading();
  final hasPercent = raw.containsKey('context_percent');
  final rawUsed = _int(raw['context_used'] ?? raw['context_tokens']);
  final rawMax = _int(raw['context_max'] ?? raw['context_length']);
  final used = rawUsed != null && rawUsed >= 0 ? rawUsed : null;
  final max = rawMax != null && rawMax > 0 ? rawMax : null;
  final rawPercent = hasPercent ? _int(raw['context_percent']) : null;
  int? percent = rawPercent != null && rawPercent >= 0 ? rawPercent : null;
  if (percent == null && used != null && max != null) {
    percent = _derivedPercent(used, max);
  }
  return UsageReading(
    cacheHitPct: raw.containsKey('cache_hit_pct')
        ? _double(raw['cache_hit_pct'])
        : null,
    avgTps: raw.containsKey('avg_tps') ? _double(raw['avg_tps']) : null,
    contextUsed: used,
    contextMax: max,
    contextPercent: percent,
    estimated: raw['context_estimated'] == true,
    compressions: raw.containsKey('compressions')
        ? _int(raw['compressions'])
        : null,
  );
}

ContextReading parseContextBreakdown(Object? raw) {
  if (raw is! Map) return ContextReading.empty;
  final categories = <ContextCategory>[];
  final listed = raw['categories'];
  if (listed is List) {
    for (final item in listed) {
      if (item is! Map) continue;
      final id = item['id'];
      final label = item['label'];
      final tokens = _int(item['tokens']);
      if (id is! String || id.isEmpty || label is! String || tokens == null) {
        continue;
      }
      final color = item['color'];
      categories.add(
        ContextCategory(
          id: id,
          label: label,
          tokens: tokens,
          color: color is String && color.isNotEmpty ? color : null,
        ),
      );
    }
  }
  final max = _int(raw['context_max']) ?? 0;
  final rawUsed = _int(raw['context_used']);
  final used = rawUsed != null && rawUsed >= 0 ? rawUsed : null;
  if (max <= 0 && categories.isEmpty) return ContextReading.empty;
  final rawPercent = raw.containsKey('context_percent')
      ? _int(raw['context_percent'])
      : null;
  final reportedPercent = rawPercent != null && rawPercent >= 0
      ? rawPercent
      : null;
  final percent =
      reportedPercent ??
      (used != null && max > 0 ? _derivedPercent(used, max) : null);
  return ContextReading(
    categories: categories,
    contextUsed: used,
    contextMax: max > 0 ? max : null,
    contextPercent: percent,
    estimated: raw['context_estimated'] == true,
    usable: true,
  );
}

/// `87%` when reported, including zero. Empty when the field was omitted.
int _derivedPercent(int used, int max) {
  try {
    final code = rust_context.contextDerivedPercent(
      used: used.toDouble(),
      max: max.toDouble(),
    );
    if (code >= 0) return code;
    if (code == -1) return ((used / max) * 100).round().clamp(0, 100);
  } catch (_) {
    _noteRustContextFailure();
  }
  return ((used / max) * 100).round().clamp(0, 100);
}

String cacheHitLabel(double? pct) {
  try {
    final plan = rust_context.cacheHitLabel(
      pct: pct ?? 0,
      present: pct != null,
    );
    if (plan.isNotEmpty) return plan.first;
  } catch (_) {
    _noteRustContextFailure();
  }
  if (pct == null || !pct.isFinite) return '';
  return '${pct.round()}%';
}

/// `42 t/s` once a positive average was reported. Zero and omissions stay blank.
String tokensPerSecondLabel(double? tps) {
  try {
    final plan = rust_context.tokensPerSecondLabel(
      tps: tps ?? 0,
      present: tps != null,
    );
    if (plan.isNotEmpty) return plan.first;
  } catch (_) {
    _noteRustContextFailure();
  }
  if (tps == null || !tps.isFinite || tps <= 0) return '';
  return '${tps.round()} t/s';
}

String formatDuration(int elapsedMs) {
  try {
    final label = rust_context.formatDurationLabel(
      elapsedMs: elapsedMs.toDouble(),
    );
    if (label != '-1') return label;
  } catch (_) {
    _noteRustContextFailure();
  }
  final totalSeconds = elapsedMs <= 0 ? 0 : elapsedMs ~/ 1000;
  final seconds = totalSeconds % 60;
  final minutes = (totalSeconds ~/ 60) % 60;
  final hours = totalSeconds ~/ 3600;
  final ss = seconds.toString().padLeft(2, '0');
  final mm = minutes.toString().padLeft(2, '0');
  return hours > 0 ? '$hours:$mm:$ss' : '$minutes:$ss';
}

String contextSummary(UsageReading usage) {
  final max = usage.contextMax;
  final used = usage.contextUsed;
  try {
    final plan = rust_context.contextSummaryLabel(
      used: used?.toDouble() ?? 0,
      hasUsed: used != null,
      max: max?.toDouble() ?? 0,
      hasMax: max != null,
      estimated: usage.estimated,
    );
    if (plan.isNotEmpty) return plan.first;
  } catch (_) {
    _noteRustContextFailure();
  }
  if (max == null || max <= 0 || used == null || used < 0) return '';
  final mark = usage.estimated ? '~' : '';
  return '$mark$used/$max';
}

int? contextUsagePercent(UsageReading usage) {
  final reported = usage.contextPercent;
  if (reported != null) {
    try {
      final code = rust_context.contextReportedPercent(
        reported: reported.toDouble(),
        present: true,
      );
      return code < 0 ? null : code;
    } catch (_) {
      _noteRustContextFailure();
    }
    if (reported < 0) return null;
    return reported.clamp(0, 100).toInt();
  }
  final used = usage.contextUsed;
  final max = usage.contextMax;
  if (used == null || used < 0 || max == null || max <= 0) return null;
  return _derivedPercent(used, max);
}

/// Whether [breakdown] carries a reported context window or percent figure
/// (not just category labels).
bool hasBreakdownContextWindow(ContextReading? breakdown) {
  if (breakdown != null) {
    try {
      return rust_context.breakdownWindowCode(
            usable: breakdown.usable,
            percent: breakdown.contextPercent?.toDouble() ?? 0,
            hasPercent: breakdown.contextPercent != null,
            used: breakdown.contextUsed?.toDouble() ?? 0,
            hasUsed: breakdown.contextUsed != null,
            max: breakdown.contextMax?.toDouble() ?? 0,
            hasMax: breakdown.contextMax != null,
          ) ==
          1;
    } catch (_) {
      _noteRustContextFailure();
    }
  }
  if (breakdown == null || !breakdown.usable) return false;
  if (breakdown.contextPercent != null && breakdown.contextPercent! >= 0) {
    return true;
  }
  final used = breakdown.contextUsed;
  final max = breakdown.contextMax;
  return used != null && used >= 0 && max != null && max > 0;
}

/// Picks one coherent context-window reading from [usage] and [breakdown],
/// keeping the non-context status metrics from [usage] and never splicing
/// token counts from one source with percent/estimated flags from another.
UsageReading resolveContextUsageReading({
  required UsageReading usage,
  ContextReading? breakdown,
  bool preferUsageContext = false,
}) {
  final usageHasWindow = contextUsagePercent(usage) != null;
  final breakdownHasWindow = hasBreakdownContextWindow(breakdown);
  int? resolveCode;
  try {
    resolveCode = rust_context.resolveContextCode(
      usageHasWindow: usageHasWindow,
      breakdownHasWindow: breakdownHasWindow,
      preferUsage: preferUsageContext,
    );
  } catch (_) {
    _noteRustContextFailure();
  }
  if (resolveCode == 0 ||
      (resolveCode == null &&
          (!breakdownHasWindow || (preferUsageContext && usageHasWindow)))) {
    return usage;
  }
  return UsageReading(
    cacheHitPct: usage.cacheHitPct,
    avgTps: usage.avgTps,
    contextUsed: breakdown!.contextUsed,
    contextMax: breakdown.contextMax,
    contextPercent: breakdown.contextPercent,
    estimated: breakdown.estimated,
    compressions: usage.compressions,
  );
}

final Expando<bool> _contextBreakdownUnsupported = Expando(
  'session.context_breakdown unsupported',
);

/// Whether [scope] (a live socket or gateway client) already answered
/// `session.context_breakdown` with method-not-found.
bool isContextBreakdownUnsupported(Object scope) =>
    _contextBreakdownUnsupported[scope] == true;

/// Remembers that [scope] does not implement `session.context_breakdown` so
/// polling and turn-end refreshes do not keep hammering an older host.
void markContextBreakdownUnsupported(Object scope) {
  _contextBreakdownUnsupported[scope] = true;
}

/// Clears an unsupported verdict for [scope] (e.g. after a gateway reconnect).
void clearContextBreakdownUnsupported(Object scope) {
  _contextBreakdownUnsupported[scope] = null;
}
