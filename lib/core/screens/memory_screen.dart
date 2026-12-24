import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../l10n/l10n.dart';
import '../models/memory_fact.dart';
import '../services/connection_manager.dart';
import '../services/memory_repository.dart';

import '../../src/rust/api/memory_screen.dart' as rust_mscr;

final class _MscrPlanError extends StateError {
  _MscrPlanError(super.message);
}

/// Rust-only decision; native failure is fail-loud, never a Dart fallback.
bool _mscrBool(bool Function() call) {
  try {
    return call();
  } catch (e) {
    throw _MscrPlanError('memory_screen.dart plan failed: $e');
  }
}

int _mscrRaw(Object Function() call) {
  final Object v;
  try {
    v = call();
  } catch (e) {
    throw _MscrPlanError('memory_screen.dart plan failed: $e');
  }
  return v is int ? v : (v as dynamic).toInt() as int;
}

/// Rust plan code validated to 0..max; decline/out-of-range throws.
int _mscrCode(Object Function() call, int max) {
  final code = _mscrRaw(call);
  if (code < 0 || code > max) {
    throw _MscrPlanError(
      'memory_screen.dart plan decline/out-of-range: $code (max $max)',
    );
  }
  return code;
}

/// Rust count/index validated non-negative; negative throws.
int _mscrCount(Object Function() call) {
  final code = _mscrRaw(call);
  if (code < 0) {
    throw _MscrPlanError(
      'memory_screen.dart plan decline/out-of-range: $code (count)',
    );
  }
  return code;
}

/// Saved built-in memory facts for the connected Hermes profile, not settings.
class MemoryScreen extends StatefulWidget {
  final SavedConnection connection;

  /// The screen owns this client just as it owns its production client.
  @visibleForTesting
  final http.Client? testHttpClient;

  const MemoryScreen({
    required this.connection,
    this.testHttpClient,
    super.key,
  });

  @override
  State<MemoryScreen> createState() => _MemoryScreenState();
}

class _MemoryScreenState extends State<MemoryScreen> {
  MemoryRepository? _repository;
  List<MemoryFact> _facts = const [];
  Future<void>? _loadFlight;
  int _generation = 0;
  bool _loading = false;
  bool _hasError = false;
  bool _unavailable = false;

  @override
  void initState() {
    super.initState();
    _loadMemory();
  }

  @override
  void didUpdateWidget(covariant MemoryScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_mscrBool(
      () => rust_mscr.mscrRebind(
        connectionNeq: oldWidget.connection != widget.connection,
        clientNeq: oldWidget.testHttpClient != widget.testHttpClient,
      ),
    )) {
      _generation++;
      _loadFlight = null;
      _repository?.close();
      _repository = null;
      _facts = const [];
      _loadMemory();
    }
  }

  @override
  void dispose() {
    _generation++;
    try {
      _repository?.close();
    } finally {
      super.dispose();
    }
  }

  Future<void> _loadMemory() {
    final inFlight = _loadFlight;
    if (_mscrBool(
      () => rust_mscr.mscrLoadBlocked(inFlightPresent: inFlight != null),
    )) {
      return inFlight!;
    }
    final future = _readMemory(++_generation);
    _loadFlight = future;
    future.whenComplete(() {
      // Plain fence: clearing must not be plan-gated or swallowed.
      if (identical(_loadFlight, future)) {
        _loadFlight = null;
      }
    }).ignore();
    return future;
  }

  bool _owns(int generation) => _mscrBool(
    () => rust_mscr.mscrOwns(
      mounted: mounted,
      generationCurrent: generation == _generation,
    ),
  );

  Future<void> _readMemory(int generation) async {
    setState(() {
      _loading = true;
      _hasError = false;
      _unavailable = false;
    });
    try {
      final repository = _repository ??= MemoryRepository.fromConnection(
        widget.connection,
        httpClient: widget.testHttpClient,
      );
      final facts = await repository.loadFacts();
      if (!_owns(generation)) return;
      setState(() {
        _facts = facts;
        _loading = false;
      });
    } on _MscrPlanError {
      if (mounted) {
        setState(() {
          _loading = false;
          _hasError = true;
        });
      }
      rethrow;
    } on MemoryRepositoryPlanError {
      if (mounted) {
        setState(() {
          _loading = false;
          _hasError = true;
        });
      }
      rethrow;
    } catch (error) {
      try {
        if (!_owns(generation)) return;
        final unavailable = _mscrBool(
          () => rust_mscr.mscrUnavailable(
            isFormat: error is FormatException,
            isDashboard: error is DashboardHttpException,
            statusCode: error is DashboardHttpException ? error.statusCode : -1,
          ),
        );
        setState(() {
          _hasError = true;
          _unavailable = unavailable;
          _loading = false;
        });
      } on _MscrPlanError {
        if (mounted) setState(() => _loading = false);
        rethrow;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      key: ValueKey(widget.connection),
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          toolbarHeight: MediaQuery.textScalerOf(context)
              .scale(kToolbarHeight)
              .clamp(kToolbarHeight, double.infinity)
              .toDouble(),
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(context.l10n.memory),
              Text(
                _mscrCode(
                          () => rust_mscr.mscrTitleCode(
                            gatewayProfilePresent:
                                widget.connection.gatewayProfile != null,
                          ),
                          1,
                        ) ==
                        0
                    ? widget.connection.gatewayProfile!
                    : widget.connection.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
          actions: [
            IconButton(
              tooltip: context.l10n.refresh,
              icon: const Icon(Icons.refresh),
              onPressed:
                  _mscrBool(
                    () => rust_mscr.mscrRefreshEnabled(loading: _loading),
                  )
                  ? _loadMemory
                  : null,
            ),
          ],
          bottom: TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: [
              Tab(text: context.l10n.memory_about_you),
              Tab(text: context.l10n.memory_agent_notes),
            ],
          ),
        ),
        body: _buildBody(context),
      ),
    );
  }

  Widget _buildBody(BuildContext context) {
    final bodyCode = _mscrCode(
      () => rust_mscr.mscrBodyCode(loading: _loading, hasError: _hasError),
      2,
    );
    if (bodyCode == 0) {
      return Center(
        child: CircularProgressIndicator(
          semanticsLabel: context.sharedL10n.loading,
        ),
      );
    }
    if (bodyCode == 1) {
      return ListView(
        padding: const EdgeInsets.all(32),
        children: [
          Icon(
            Icons.error_outline,
            size: 48,
            color: Theme.of(context).colorScheme.error,
          ),
          const SizedBox(height: 16),
          Text(
            context.l10n.failed_to_load_memory,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          Text(
            _mscrCode(
                      () => rust_mscr.mscrErrorTextCode(
                        unavailable: _unavailable,
                      ),
                      1,
                    ) ==
                    0
                ? context.l10n.memory_unavailable
                : context.l10n.memory_load_error,
          ),
          const SizedBox(height: 24),
          FilledButton(onPressed: _loadMemory, child: Text(context.l10n.retry)),
        ],
      );
    }
    return TabBarView(
      children: [
        _buildFacts(context, MemoryFactSource.profile),
        _buildFacts(context, MemoryFactSource.memory),
      ],
    );
  }

  Widget _buildFacts(BuildContext context, MemoryFactSource source) {
    final facts = _facts
        .where(
          (fact) => _mscrBool(
            () => rust_mscr.mscrSourceMatches(equal: fact.source == source),
          ),
        )
        .toList();
    return RefreshIndicator(
      onRefresh: _loadMemory,
      child: ListView.builder(
        key: PageStorageKey(source),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        itemCount: _mscrCount(
          () => rust_mscr.mscrItemCount(factsLen: facts.length),
        ),
        itemBuilder: (context, index) {
          final itemKind = _mscrCode(
            () => rust_mscr.mscrItemKind(index: index, factsLen: facts.length),
            2,
          );
          if (itemKind == 0) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(context.l10n.memory_builtin_scope),
                  const SizedBox(height: 8),
                  Text(
                    context.l10n.memory_read_only,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    context.l10n.source(source.fileName),
                    style: Theme.of(context).textTheme.labelMedium,
                  ),
                ],
              ),
            );
          }
          if (itemKind == 2) {
            if (_mscrBool(
              () => rust_mscr.mscrFooterShrink(factsNotEmpty: facts.isNotEmpty),
            )) {
              return const SizedBox.shrink();
            }
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 32),
              child: Column(
                children: [
                  const Icon(Icons.psychology_outlined, size: 48),
                  const SizedBox(height: 16),
                  Text(
                    context.l10n.no_memory_entries,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    context
                        .l10n
                        .memory_entries_are_cross_session_facts_the_agent_remembers_they,
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            );
          }
          final fact =
              facts[_mscrCount(() => rust_mscr.mscrFactIndex(index: index))];
          return _MemoryFactCard(
            key: ValueKey('$_generation:${fact.id}'),
            fact: fact,
            repository: _repository!,
          );
        },
      ),
    );
  }
}

class _MemoryFactCard extends StatefulWidget {
  final MemoryFact fact;
  final MemoryRepository repository;

  const _MemoryFactCard({
    required this.fact,
    required this.repository,
    super.key,
  });

  @override
  State<_MemoryFactCard> createState() => _MemoryFactCardState();
}

class _MemoryFactCardState extends State<_MemoryFactCard> {
  String? _fullContent;
  bool _loading = false;
  bool _failed = false;

  Future<void> _loadFullFact() async {
    if (_mscrBool(() => rust_mscr.mscrCardLoadBlocked(loading: _loading))) {
      return;
    }
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final content = await widget.repository.loadFullFact(widget.fact);
      if (!_mscrBool(
        () => rust_mscr.mscrCardContinueAfterLoad(mounted: mounted),
      )) {
        return;
      }
      setState(() {
        _fullContent = content;
        _loading = false;
      });
    } on _MscrPlanError {
      if (mounted) {
        setState(() {
          _loading = false;
          _failed = true;
        });
      }
      rethrow;
    } catch (_) {
      try {
        if (!_mscrBool(
          () => rust_mscr.mscrCardContinueAfterError(mounted: mounted),
        )) {
          return;
        }
        setState(() {
          _failed = true;
          _loading = false;
        });
      } on _MscrPlanError {
        if (mounted) setState(() => _loading = false);
        rethrow;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SelectableText(
              _mscrCode(
                        () => rust_mscr.mscrContentCode(
                          fullPresent: _fullContent != null,
                        ),
                        1,
                      ) ==
                      0
                  ? _fullContent!
                  : widget.fact.content,
            ),
            if (_mscrBool(
              () => rust_mscr.mscrTruncatedVisible(
                mayBeTruncated: widget.fact.mayBeTruncated,
                fullPresent: _fullContent != null,
              ),
            )) ...[
              const SizedBox(height: 8),
              Text(
                context.l10n.preview_truncated,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              if (_mscrBool(
                () => rust_mscr.mscrStableHintVisible(
                  hasStableIdentity: widget.fact.hasStableIdentity,
                ),
              ))
                Text(context.l10n.memory_full_fact_requires_update)
              else if (_mscrBool(
                () => rust_mscr.mscrDetailControlsVisible(
                  hasStableIdentity: widget.fact.hasStableIdentity,
                ),
              )) ...[
                if (_mscrBool(
                  () => rust_mscr.mscrFailedVisible(
                    hasStableIdentity: widget.fact.hasStableIdentity,
                    failed: _failed,
                  ),
                ))
                  Semantics(
                    liveRegion: true,
                    child: Text(context.l10n.memory_fact_detail_error),
                  ),
                if (_mscrBool(
                  () => rust_mscr.mscrDetailLoadingVisible(
                    hasStableIdentity: widget.fact.hasStableIdentity,
                    loading: _loading,
                  ),
                ))
                  LinearProgressIndicator(
                    semanticsLabel: context.sharedL10n.loading,
                  )
                else if (_mscrBool(
                  () => rust_mscr.mscrReadButtonVisible(
                    hasStableIdentity: widget.fact.hasStableIdentity,
                    loading: _loading,
                  ),
                ))
                  TextButton(
                    onPressed: _loadFullFact,
                    child: Text(context.l10n.memory_read_full_fact),
                  ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}
