// Insights (`/api/analytics/usage`): totals, daily tokens and the busiest
// models, skills and tools over 7, 30 or 90 days.
import 'dart:async';

import 'package:flutter/material.dart';

import '../theme/nextgen_theme.dart';
import 'nextgen_scope.dart';
import 'widgets.dart';
import '../nextgen_l10n.dart';
import '../../src/rust/api/insights_page.dart' as rust_ngi;

final class _NgiPlanError extends StateError {
  _NgiPlanError(super.message);
}

/// Rust-only code/count; decline (negative) or native failure throws [_NgiPlanError].
int _ngiInt(int Function() call) {
  final int code;
  try {
    code = call();
  } catch (e) {
    throw _NgiPlanError('insights plan native failure: $e');
  }
  if (code < 0) {
    throw _NgiPlanError('insights plan decline: $code');
  }
  return code;
}

/// Rust-only decision; native failure throws [_NgiPlanError].
bool _ngiBool(bool Function() call) {
  try {
    return call();
  } catch (e) {
    throw _NgiPlanError('insights plan native failure: $e');
  }
}

class NgInsightsPage extends StatefulWidget {
  const NgInsightsPage({super.key});

  @override
  State<NgInsightsPage> createState() => _NgInsightsPageState();
}

class _NgInsightsPageState extends State<NgInsightsPage> {
  int _days = 30;
  Map<String, dynamic>? _data;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  int _generation = 0;

  Future<void> _load() async {
    final generation = _generation = _ngiInt(
      () => rust_ngi.ngiNextGeneration(generation: _generation),
    );
    bool current() => _ngiBool(
      () => rust_ngi.ngiCurrent(
        mounted: mounted,
        generationCurrent: generation == _generation,
      ),
    );
    setState(() {
      _data = null;
      _error = null;
    });
    try {
      final data = await NgScope.of(
        context,
      ).gateway.dashboard.getAnalytics(days: _days);
      if (current()) setState(() => _data = data);
    } on _NgiPlanError {
      rethrow;
    } on TimeoutException {
      // Plain fence: no plan call inside a catch handler.
      if (mounted && generation == _generation) {
        setState(() => _error = ngL.ng_insights_timed_out);
      }
    } catch (e) {
      if (mounted && generation == _generation) {
        setState(
          () => _error = '$e'
              .replaceFirst('Exception: ', '')
              .replaceFirst('DashboardHttpException', 'HTTP'),
        );
      }
    }
  }

  static num _n(Object? v) =>
      _ngiInt(() => rust_ngi.ngiNCode(isNum: v is num)) == 0
      ? v as num
      : num.tryParse('$v') ?? 0;

  @override
  Widget build(BuildContext context) {
    final c = NgColors.of(context);
    final data = _data;
    return NgPage(
      title: ngL.ng_insights,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
        children: [
          NgSegmented<int>(
            values: const [7, 30, 90],
            selected: _days,
            labelOf: (d) => ngL.ng_release_insights_days(d),
            onChanged: (d) {
              setState(() => _days = d);
              _load();
            },
          ),
          const SizedBox(height: 16),
          if (_ngiInt(
                () => rust_ngi.ngiBodyCode(
                  errorPresent: _error != null,
                  dataPresent: data != null,
                ),
              ) ==
              0)
            NgEmpty(
              icon: Icons.insights_outlined,
              title: ngL.ng_couldn_t_load_insights,
              body: _error,
              liveRegion: true,
              action: FilledButton.tonal(
                onPressed: _load,
                child: Text(ngL.ng_try_again),
              ),
            )
          else if (_ngiInt(
                () => rust_ngi.ngiBodyCode(
                  errorPresent: _error != null,
                  dataPresent: data != null,
                ),
              ) ==
              1)
            Padding(
              padding: const EdgeInsets.all(40),
              child: Column(
                children: [
                  CircularProgressIndicator(
                    semanticsLabel: ngL.ng_insights_building,
                  ),
                  const SizedBox(height: 16),
                  ExcludeSemantics(
                    child: Text(
                      ngL.ng_insights_building,
                      textAlign: TextAlign.center,
                      style: NgType.bodySmall.copyWith(color: c.text3),
                    ),
                  ),
                ],
              ),
            )
          else
            ..._content(c, data!),
        ],
      ),
    );
  }

  List<Widget> _content(NgColors c, Map<String, dynamic> data) {
    final totals =
        _ngiInt(
              () => rust_ngi.ngiTotalsCode(totalsIsMap: data['totals'] is Map),
            ) ==
            0
        ? Map<String, dynamic>.from(data['totals'] as Map)
        : <String, dynamic>{};
    final daily =
        (_ngiBool(
                  () => rust_ngi.ngiDailyPresent(
                    dailyPresent: data['daily'] != null,
                  ),
                )
                ? data['daily'] as List
                : const [])
            .whereType<Map>()
            .toList();
    Widget stat(String label, String value) => Expanded(
      child: NgCard(
        padding: const EdgeInsets.all(14),
        child: MergeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: NgType.caption.copyWith(color: c.text3)),
              const SizedBox(height: 6),
              Text(value, style: NgType.title.copyWith(color: c.text)),
            ],
          ),
        ),
      ),
    );
    final cost = _n(totals['total_estimated_cost']);
    final maxTokens = daily.fold<num>(
      0,
      (m, d) =>
          _ngiInt(
                () => rust_ngi.ngiPickMaxCode(
                  candidateGreater:
                      (_n(d['input_tokens']) + _n(d['output_tokens'])) > m,
                ),
              ) ==
              0
          ? _n(d['input_tokens']) + _n(d['output_tokens'])
          : m,
    );
    List<Map> ranked(Object? rows) {
      final maps =
          (_ngiBool(() => rust_ngi.ngiRankedIsList(rowsIsList: rows is List))
                  ? rows as List
                  : const [])
              .whereType<Map>()
              .toList();
      return maps
          .take(_ngiInt(() => rust_ngi.ngiRankedTake(count: maps.length)))
          .toList();
    }

    final skills = data['skills'];
    Widget rankCard(
      String title,
      List<Map> rows,
      String nameKey,
      String valueKey,
    ) {
      if (!_ngiBool(
        () => rust_ngi.ngiRankCardVisible(rowsEmpty: rows.isEmpty),
      )) {
        return const SizedBox.shrink();
      }
      final top = rows
          .map((r) => _n(r[valueKey]))
          .fold<num>(
            0,
            (a, b) =>
                _ngiInt(
                      () =>
                          rust_ngi.ngiRankPickTopCode(candidateGreater: b > a),
                    ) ==
                    0
                ? b
                : a,
          );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          NgSectionLabel(title),
          NgCard(
            child: Column(
              children: [
                for (final r in rows)
                  Semantics(
                    label:
                        '${switch (_ngiInt(() => rust_ngi.ngiRankNameCode(namePresent: r[nameKey] != null, fallbackPresent: r['name'] != null))) {
                          0 => r[nameKey],
                          1 => r['name'],
                          _ => '—',
                        }} · ${ngCompactNumber(_n(r[valueKey]))}',
                    child: ExcludeSemantics(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    '${switch (_ngiInt(() => rust_ngi.ngiRankNameCode(namePresent: r[nameKey] != null, fallbackPresent: r['name'] != null))) {
                                      0 => r[nameKey],
                                      1 => r['name'],
                                      _ => '—',
                                    }}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: NgType.label.copyWith(color: c.text),
                                  ),
                                ),
                                Text(
                                  ngCompactNumber(_n(r[valueKey])),
                                  style: NgType.caption.copyWith(
                                    color: c.text3,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            // B3: count text above is the twin.
                            ExcludeSemantics(
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(3),
                                child: LinearProgressIndicator(
                                  minHeight: 5,
                                  value:
                                      _ngiInt(
                                            () => rust_ngi.ngiRankValueCode(
                                              topZero: top == 0,
                                            ),
                                          ) ==
                                          0
                                      ? 0
                                      : _n(r[valueKey]) / top,
                                  backgroundColor: c.well,
                                  color: c.accent,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      );
    }

    return [
      Row(
        children: [
          stat(ngL.ng_sessions, ngCompactNumber(_n(totals['total_sessions']))),
          const SizedBox(width: 10),
          stat(
            ngL.ng_api_calls,
            ngCompactNumber(_n(totals['total_api_calls'])),
          ),
        ],
      ),
      const SizedBox(height: 10),
      Row(
        children: [
          stat(
            ngL.ng_tokens,
            ngCompactNumber(
              _n(totals['total_input']) + _n(totals['total_output']),
            ),
          ),
          const SizedBox(width: 10),
          stat(
            ngL.ng_est_cost,
            _ngiInt(() => rust_ngi.ngiCostCode(costZero: cost == 0)) == 0
                ? '—'
                : '\$${cost.toStringAsFixed(2)}',
          ),
        ],
      ),
      if (_ngiBool(
        () => rust_ngi.ngiDailyVisible(dailyNotEmpty: daily.isNotEmpty),
      )) ...[
        NgSectionLabel(ngL.ng_daily_tokens),
        NgCard(
          child: SizedBox(
            height: 140,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (final d in daily)
                  Expanded(
                    child: Semantics(
                      label:
                          '${d['day']}: ${ngCompactNumber(_n(d['input_tokens']) + _n(d['output_tokens']))}',
                      child: Tooltip(
                        message:
                            '${d['day']}: ${ngCompactNumber(_n(d['input_tokens']) + _n(d['output_tokens']))}',
                        child: ExcludeSemantics(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 1),
                            child: Container(
                              height:
                                  _ngiInt(
                                        () => rust_ngi.ngiMaxTokensCode(
                                          maxZero: maxTokens == 0,
                                        ),
                                      ) ==
                                      0
                                  ? 2
                                  : 2 +
                                        138 *
                                            (_n(d['input_tokens']) +
                                                _n(d['output_tokens'])) /
                                            maxTokens,
                              decoration: BoxDecoration(
                                color: c.accent,
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
      rankCard(ngL.ng_models, ranked(data['by_model']), 'model', 'sessions'),
      rankCard(
        ngL.ng_skills,
        ranked(
          _ngiInt(
                    () => rust_ngi.ngiSkillsSourceCode(
                      skillsIsMap: skills is Map,
                    ),
                  ) ==
                  0
              ? (skills as Map)['top_skills']
              : skills,
        ),
        'skill',
        'total_count',
      ),
      rankCard(ngL.ng_tools, ranked(data['tools']), 'tool', 'count'),
    ];
  }
}
