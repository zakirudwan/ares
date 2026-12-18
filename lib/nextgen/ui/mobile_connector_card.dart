import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/services/connection_manager.dart';
import '../../core/services/connector_push.dart';
import '../../l10n/app_localizations.dart';
import '../theme/nextgen_theme.dart';
import 'widgets.dart';
import '../../src/rust/api/mobile_connector_card.dart' as rust_mcc;

final class _MccPlanError extends StateError {
  _MccPlanError(super.message);
}

/// Rust-only decision; native failure is fail-loud, never a Dart fallback.
bool _mccBool(bool Function() call) {
  try {
    return call();
  } catch (e) {
    throw _MccPlanError('mobile_connector_card.dart plan failed: $e');
  }
}

int _mccRaw(Object Function() call) {
  final Object v;
  try {
    v = call();
  } catch (e) {
    throw _MccPlanError('mobile_connector_card.dart plan failed: $e');
  }
  return v is int ? v : (v as dynamic).toInt() as int;
}

/// Rust plan code validated to 0..max; decline/out-of-range throws.
int _mccCode(Object Function() call, int max) {
  final code = _mccRaw(call);
  if (code < 0 || code > max) {
    throw _MccPlanError(
      'mobile_connector_card.dart plan decline/out-of-range: $code (max $max)',
    );
  }
  return code;
}

/// Nous's official `hermes-mobile-app-connector` plugin, delivered to Ares by
/// the Ares push relay (server/ares-push-relay): push alerts when Hermes
/// replies, needs an approval, asks a question or a cron job delivers, even
/// while Ares is closed. The card combines three facts: the connector's
/// server pairing, the relay's health, and whether this phone holds the keys.
class NgMobileConnectorCard extends StatefulWidget {
  const NgMobileConnectorCard({
    required this.dashboard,
    required this.connectionId,
    this.profile,
    this.push,
    super.key,
  });

  final DashboardClient dashboard;
  final String connectionId;
  final String? profile;

  /// Injectable for tests; defaults to the app-wide instance.
  final ConnectorPush? push;

  static const pluginName = 'hermes-mobile-app-connector';
  static const pluginUrl =
      'https://github.com/NousResearch/hermes-official-plugins/tree/main/'
      'hermes-mobile-app-connector';
  static const announcementUrl =
      'https://x.com/BkashJosi/status/2129999674946015389';
  static const installCommand = 'hermes plugins install $pluginName';
  static const relayInstallCommand = 'server/ares-push-relay/install.sh';

  @override
  State<NgMobileConnectorCard> createState() => _NgMobileConnectorCardState();
}

enum _ConnectorState {
  loading,
  paired,
  notPaired,
  relayMissing,
  missing,
  error,
}

class _NgMobileConnectorCardState extends State<NgMobileConnectorCard> {
  _ConnectorState _state = _ConnectorState.loading;
  // Server facts from the last completed refresh; local pairing changes are
  // re-derived against these without another network round trip.
  bool _serverChecked = false;
  bool _relayRunning = false;
  String? _detail;
  bool _busy = false;
  String? _actionError;
  int _generation = 0;

  late final ConnectorPush _push;

  /// Link buttons start at the card's left edge like the rows above them.
  static final _flush = TextButton.styleFrom(
    padding: const EdgeInsets.only(right: 12),
    // >=48dp touch target (WCAG 2.5.5).
    minimumSize: const Size(0, 48),
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
  );

  @override
  void initState() {
    super.initState();
    _push =
        _mccCode(
              () =>
                  rust_mcc.mccPushSourceCode(pushPresent: widget.push != null),
              1,
            ) ==
            0
        ? widget.push!
        : ConnectorPush.instance;
    _push.state.addListener(_onLocal);
    unawaited(_refresh());
  }

  @override
  void didUpdateWidget(NgMobileConnectorCard old) {
    super.didUpdateWidget(old);
    if (_mccBool(
      () => rust_mcc.mccUpdateRefresh(
        dashboardNotIdentical: !identical(old.dashboard, widget.dashboard),
        profileNeq: old.profile != widget.profile,
        connectionNeq: old.connectionId != widget.connectionId,
      ),
    )) {
      unawaited(_refresh());
    }
  }

  @override
  void dispose() {
    _push.state.removeListener(_onLocal);
    super.dispose();
  }

  /// Local pairing changed (native counters, pair/unpair): re-derive only.
  /// Never start a refresh here: refresh() itself updates the local state.
  void _onLocal() {
    if (!_mccBool(
      () => rust_mcc.mccOnLocalProceed(
        mounted: mounted,
        serverChecked: _serverChecked,
      ),
    )) {
      return;
    }
    setState(() => _state = _derive());
  }

  _ConnectorState _derive() {
    final code = _mccCode(
      () => rust_mcc.mccDeriveCode(
        delivers: _push.state.value.deliversRepliesFor(widget.connectionId),
        relayRunning: _relayRunning,
      ),
      3,
    );
    return _ConnectorState.values[code];
  }

  Future<void> _refresh({bool quiet = false}) async {
    final generation = ++_generation;
    if (_mccBool(
      () => rust_mcc.mccRefreshLoading(mounted: mounted, quiet: quiet),
    )) {
      setState(() => _state = _ConnectorState.loading);
    }
    try {
      final res = await widget.dashboard.apiRequest(
        'GET',
        'plugins/${NgMobileConnectorCard.pluginName}/pair',
        queryParameters:
            _mccCode(
                  () => rust_mcc.mccProfileQueryCode(
                    profileIsNull: widget.profile == null,
                  ),
                  1,
                ) ==
                0
            ? null
            : {'profile': widget.profile!},
        timeout: const Duration(seconds: 8),
      );
      if (_mccBool(
        () => rust_mcc.mccStale(
          mounted: mounted,
          generationEq: generation == _generation,
        ),
      )) {
        return;
      }
      if (_mccBool(() => rust_mcc.mccIsMissing(statusCode: res.statusCode))) {
        setState(() => _state = _ConnectorState.missing);
        return;
      }
      if (_mccBool(
        () => rust_mcc.mccIsError(
          statusCode: res.statusCode,
          bodyIsMap: jsonDecode(res.body) is Map,
        ),
      )) {
        setState(() {
          _state = _ConnectorState.error;
          _detail = 'HTTP ${res.statusCode}';
        });
        return;
      }
      await _push.refresh();
      final relay = await _push.relayStatus(widget.dashboard);
      if (_mccBool(
        () => rust_mcc.mccStale(
          mounted: mounted,
          generationEq: generation == _generation,
        ),
      )) {
        return;
      }
      final relayRunning = _mccBool(
        () => rust_mcc.mccRelayRunning(
          relayPresent: relay != null,
          relayRunningTrue: relay?['relay_running'] == true,
        ),
      );
      _relayRunning = relayRunning;
      final derived = _derive();
      setState(() {
        _detail = null;
        _serverChecked = true;
        _state = derived;
      });
    } on _MccPlanError {
      if (mounted && generation == _generation) {
        setState(() => _state = _ConnectorState.error);
      }
      rethrow;
    } catch (e) {
      try {
        if (_mccBool(
          () => rust_mcc.mccStale(
            mounted: mounted,
            generationEq: generation == _generation,
          ),
        )) {
          return;
        }
        setState(() {
          _state = _ConnectorState.error;
          _detail = '$e';
        });
      } on _MccPlanError {
        if (mounted && generation == _generation) {
          setState(() {
            _state = _ConnectorState.error;
            _detail = '$e';
          });
        }
        rethrow;
      }
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _actionError = null;
    });
    try {
      await action();
    } on _MccPlanError {
      rethrow;
    } catch (e) {
      if (_mccBool(() => rust_mcc.mccRunErrorApply(mounted: mounted))) {
        setState(() => _actionError = '$e');
      }
    } finally {
      // Plain fence: busy reset must not be plan-gated.
      if (mounted) setState(() => _busy = false);
      await _refresh(quiet: true);
    }
  }

  Future<void> _pair() => _run(
    () => _push.pair(
      dashboard: widget.dashboard,
      connectionId: widget.connectionId,
      profile: widget.profile,
    ),
  );

  Future<void> _unpair() =>
      _run(() => _push.unpair(dashboard: widget.dashboard));

  Future<void> _open(String url) =>
      launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);

  @override
  Widget build(BuildContext context) {
    final c = NgColors.of(context);
    final ngL = AppLocalizations.of(context)!;
    final local = _push.state.value;
    final (
      IconData icon,
      NgTone tone,
      String status,
      String hint,
    ) = switch (_state) {
      _ConnectorState.loading => (
        Icons.hourglass_top_rounded,
        NgTone.neutral,
        ngL.ng_connector_checking,
        ngL.ng_connector_hint,
      ),
      _ConnectorState.paired => (
        Icons.notifications_active_rounded,
        NgTone.success,
        ngL.ng_connector_paired,
        ngL.ng_connector_this_phone(local.received, local.shown),
      ),
      _ConnectorState.notPaired => (
        Icons.notifications_paused_rounded,
        NgTone.warning,
        ngL.ng_connector_not_paired,
        ngL.ng_connector_not_paired_hint,
      ),
      _ConnectorState.relayMissing => (
        Icons.cloud_off_rounded,
        NgTone.warning,
        ngL.ng_connector_relay_missing,
        ngL.ng_connector_relay_missing_hint(
          NgMobileConnectorCard.relayInstallCommand,
        ),
      ),
      _ConnectorState.missing => (
        Icons.extension_off_outlined,
        NgTone.neutral,
        ngL.ng_connector_missing,
        ngL.ng_connector_missing_hint(NgMobileConnectorCard.installCommand),
      ),
      _ConnectorState.error => (
        Icons.error_outline_rounded,
        NgTone.warning,
        ngL.ng_connector_unavailable,
        _mccCode(
                  () => rust_mcc.mccDetailCode(detailPresent: _detail != null),
                  1,
                ) ==
                0
            ? _detail!
            : ngL.ng_connector_hint,
      ),
    };
    return NgCard(
      key: const ValueKey('ng-mobile-connector-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      container: true,
                      header: true,
                      label: ngL.ng_connector_title,
                      child: ExcludeSemantics(
                        child: Text(
                          ngL.ng_connector_title,
                          style: NgType.heading.copyWith(color: c.text),
                        ),
                      ),
                    ),
                    Text(hint, style: NgType.caption.copyWith(color: c.text3)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              // Flexible: at narrow widths with large text the status shares
              // the row with the title (and ellipsises) instead of overflowing.
              Flexible(
                // Status changes are announced (WCAG 4.1.3) as
                // status + hint in words; the pill tone is never
                // the only signal (1.4.1).
                child: Semantics(
                  container: true,
                  liveRegion: true,
                  label: '$status · $hint',
                  child: ExcludeSemantics(
                    child: NgPill(
                      status,
                      key: const ValueKey('ng-mobile-connector-status'),
                      tone: tone,
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (_mccBool(
            () => rust_mcc.mccActionErrorVisible(present: _actionError != null),
          )) ...[
            const SizedBox(height: 8),
            Semantics(
              container: true,
              liveRegion: true,
              label: _actionError!,
              child: ExcludeSemantics(
                child: Text(
                  _actionError!,
                  key: const ValueKey('ng-mobile-connector-error'),
                  style: NgType.caption.copyWith(color: c.danger),
                ),
              ),
            ),
          ],
          const SizedBox(height: 8),
          Wrap(
            spacing: 4,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (_mccBool(
                () => rust_mcc.mccPairVisible(stateCode: _state.index),
              ))
                FilledButton.icon(
                  key: const ValueKey('ng-mobile-connector-pair'),
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
                  onPressed:
                      _mccBool(() => rust_mcc.mccButtonDisabled(busy: _busy))
                      ? null
                      : _pair,
                  icon:
                      _mccCode(
                            () => rust_mcc.mccPairIconCode(busy: _busy),
                            1,
                          ) ==
                          0
                      ? SizedBox.square(
                          dimension: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            semanticsLabel: ngL.loading,
                          ),
                        )
                      : const ExcludeSemantics(
                          child: Icon(Icons.link_rounded, size: 18),
                        ),
                  label: Text(
                    _mccCode(() => rust_mcc.mccPairLabelCode(busy: _busy), 1) ==
                            0
                        ? ngL.ng_connector_pairing
                        : ngL.ng_connector_pair,
                  ),
                ),
              if (_mccBool(
                () => rust_mcc.mccUnpairVisible(stateCode: _state.index),
              ))
                OutlinedButton.icon(
                  key: const ValueKey('ng-mobile-connector-unpair'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 48),
                  ),
                  onPressed:
                      _mccBool(() => rust_mcc.mccButtonDisabled(busy: _busy))
                      ? null
                      : _unpair,
                  icon: const ExcludeSemantics(
                    child: Icon(Icons.link_off_rounded, size: 18),
                  ),
                  label: Text(ngL.ng_connector_unpair),
                ),
              TextButton.icon(
                key: const ValueKey('ng-mobile-connector-plugin-link'),
                style: _flush,
                onPressed: () => _open(NgMobileConnectorCard.pluginUrl),
                icon: const ExcludeSemantics(
                  child: Icon(Icons.open_in_new, size: 18),
                ),
                label: Text(ngL.ng_connector_plugin_page),
              ),
              TextButton.icon(
                key: const ValueKey('ng-mobile-connector-announcement-link'),
                style: _flush,
                onPressed: () => _open(NgMobileConnectorCard.announcementUrl),
                icon: const ExcludeSemantics(
                  child: Icon(Icons.campaign_outlined, size: 18),
                ),
                label: Text(ngL.ng_connector_announcement),
              ),
              TextButton.icon(
                key: const ValueKey('ng-mobile-connector-refresh'),
                style: _flush,
                onPressed:
                    _mccBool(
                      () => rust_mcc.mccRefreshDisabled(
                        stateCode: _state.index,
                        busy: _busy,
                      ),
                    )
                    ? null
                    : _refresh,
                icon: const ExcludeSemantics(
                  child: Icon(Icons.refresh, size: 18),
                ),
                label: Text(ngL.ng_connector_refresh),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
