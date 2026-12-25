import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../services/connection_manager.dart';
import '../services/tailnet_native.dart';
import '../services/tailnet_runtime.dart';
import '../services/tailnet_settings.dart';
import 'a11y_controls.dart';
import '../../src/rust/api/tailnet_connection_card.dart' as rust_tcc;

/// Rust decision code, or the identical Dart fallback (computed
/// from the same guarded locals) when the native library is
/// unavailable or Rust declines with a negative code. Only
/// flags cross; the auth key never leaves Dart.
final class _TccPlanError extends StateError {
  _TccPlanError(super.message);
}

int _tccCode(int Function() call) {
  final int code;
  try {
    code = call();
  } catch (e) {
    throw _TccPlanError('_tccCode plan failed: $e');
  }
  if (code < 0) throw _TccPlanError('_tccCode plan decline: $code');
  return code;
}

/// User-facing, per-connection embedded-node controls. Enabling persists the
/// opt-in and attempts real native registration; an error never becomes a
/// success state and never falls back to direct networking.
final class TailnetConnectionCard extends StatefulWidget {
  const TailnetConnectionCard({
    required this.connection,
    required this.connectionManager,
    this.runtime,
    this.onConnectionChanged,
    super.key,
  });

  final SavedConnection connection;
  final ConnectionManager connectionManager;
  final TailnetRuntime? runtime;
  final ValueChanged<SavedConnection>? onConnectionChanged;

  @override
  State<TailnetConnectionCard> createState() => _TailnetConnectionCardState();
}

class _TailnetConnectionCardState extends State<TailnetConnectionCard> {
  late SavedConnection _connection = widget.connection;
  late final TailnetRuntime _runtime =
      widget.runtime ?? TailnetRuntime.instance;
  late final TextEditingController _authKey = TextEditingController();
  late final TextEditingController _controlUrl = TextEditingController();
  late final TextEditingController _hostname = TextEditingController();
  TailnetStoredSettings _stored = const TailnetStoredSettings(
    settings: TailnetConnectionSettings(),
  );
  TailnetNodeStatus? _status;
  bool _ephemeral = true;
  bool _loading = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final stored = await widget.connectionManager.readTailnetSettings(
        _connection.id,
      );
      if (!mounted) return;
      setState(() {
        _stored = stored;
        _controlUrl.text = stored.settings.controlUrl;
        _hostname.text = stored.settings.hostname;
        _ephemeral = stored.settings.ephemeral;
        _status = _currentStatus();
        _loading = false;
      });
    } on TailnetSettingsPlanError {
      if (mounted) setState(() => _loading = false);
      rethrow;
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = context.sharedL10n.tailnet_operation_failed;
        _loading = false;
      });
    }
  }

  TailnetNodeStatus _currentStatus() {
    final service = _runtime.service;
    final nativePresent = _runtime.nativeSupportPresent;
    final activeMatches =
        nativePresent &&
        service != null &&
        service.activeConnectionId == _connection.id;
    int statusFallback() =>
        !nativePresent || service == null ? 0 : (activeMatches ? 1 : 2);
    final statusCode = _tccCode(
      () => rust_tcc
          .tccCurrentStatusCode(
            nativePresent: nativePresent,
            hasService: service != null,
            activeMatches: activeMatches,
          )
          .toInt(),
    );
    final status = switch (statusCode) {
      0 || 1 || 2 => statusCode,
      _ => statusFallback(),
    };
    if (status == 0) {
      return const TailnetNodeStatus(state: 'unavailable');
    }
    if (status == 1) return service!.status;
    return const TailnetNodeStatus(state: 'stopped');
  }

  TailnetConnectionSettings _settings(bool enabled) =>
      TailnetConnectionSettings(
        enabled: enabled,
        controlUrl: _controlUrl.text.trim(),
        hostname: _hostname.text.trim(),
        ephemeral: _ephemeral,
      );

  Future<void> _setEnabled(bool enabled) async {
    final nativePresent = !_busy && enabled && _runtime.nativeSupportPresent;
    int guardFallback() => (_busy || (enabled && !nativePresent)) ? 1 : 0;
    final guardCode = _tccCode(
      () => rust_tcc
          .tccSetEnabledGuardCode(
            busy: _busy,
            enabled: enabled,
            nativePresent: nativePresent,
          )
          .toInt(),
    );
    final guard = switch (guardCode) {
      0 || 1 => guardCode,
      _ => guardFallback(),
    };
    if (guard == 1) return;
    late final TailnetConnectionSettings settings;
    try {
      settings = _settings(enabled);
      settings.validate();
    } on TailnetSettingsPlanError {
      rethrow;
    } catch (_) {
      setState(() => _error = context.sharedL10n.tailnet_validation);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    SavedConnection? changed;
    try {
      if (!enabled) await _runtime.stop(_connection.id);
      var updated = await widget.connectionManager.updateTailnetConfiguration(
        _connection.id,
        settings,
        authKey: enabled ? _authKey.text.trim() : null,
        clearAuthKey: !enabled,
      );
      changed = updated;
      TailnetNodeStatus status = const TailnetNodeStatus(state: 'stopped');
      if (enabled) status = await _runtime.start(updated);
      final startRunning = enabled && status.isRunning;
      int startFallback() => !enabled ? 0 : (startRunning ? 1 : 2);
      final startCode = _tccCode(
        () => rust_tcc
            .tccStartResultCode(enabled: enabled, isRunning: startRunning)
            .toInt(),
      );
      final start = switch (startCode) {
        0 || 1 || 2 => startCode,
        _ => startFallback(),
      };
      if (start == 1) {
        // Clear the registration key through the same serialized manager as
        // other configuration writes. The node service never writes an older
        // snapshot over a disable/re-enable or replacement auth key.
        updated = await widget.connectionManager.updateTailnetConfiguration(
          updated.id,
          settings,
          clearAuthKey: true,
        );
        changed = updated;
      } else if (start == 2) {
        updated = widget.connectionManager.getConnections().singleWhere(
          (connection) => connection.id == updated.id,
        );
        changed = updated;
      }
      final stored = await widget.connectionManager.readTailnetSettings(
        updated.id,
      );
      final mountedNow = mounted;
      final completionRunning = mountedNow && status.isRunning;
      int completionFallback() => !mountedNow ? 0 : (completionRunning ? 1 : 2);
      final completionCode = _tccCode(
        () => rust_tcc
            .tccCompletionCode(
              mounted: mountedNow,
              isRunning: completionRunning,
              notifyWhenNotRunning: true,
            )
            .toInt(),
      );
      final completion = switch (completionCode) {
        0 || 1 || 2 || 3 => completionCode,
        _ => completionFallback(),
      };
      if (completion == 0) return;
      if (!mounted) return;
      setState(() {
        _connection = updated;
        _stored = stored;
        _status = status;
        _busy = false;
        if (completion == 1) _authKey.clear();
      });
      widget.onConnectionChanged?.call(updated);
    } on TailnetSettingsPlanError {
      if (mounted) setState(() => _busy = false);
      rethrow;
    } on StateError catch (error) {
      if (!mounted) return;
      setState(() {
        if (changed != null) _connection = changed;
        _status = _currentStatus();
        _error = error.message;
        _busy = false;
      });
      if (changed != null) widget.onConnectionChanged?.call(changed);
    } on CredentialStorageException catch (error) {
      if (!mounted) return;
      setState(() {
        if (changed != null) _connection = changed;
        _error = error.message;
        _busy = false;
      });
      if (changed != null) widget.onConnectionChanged?.call(changed);
    } on FormatException {
      if (!mounted) return;
      setState(() {
        if (changed != null) _connection = changed;
        _error = context.sharedL10n.tailnet_validation;
        _busy = false;
      });
      if (changed != null) widget.onConnectionChanged?.call(changed);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        if (changed != null) _connection = changed;
        _status = _currentStatus();
        _error = context.sharedL10n.tailnet_operation_failed;
        _busy = false;
      });
      if (changed != null) widget.onConnectionChanged?.call(changed);
    }
  }

  Future<void> _retry() async {
    if (_busy || !_connection.tailnetEnabled) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final status = await _runtime.start(_connection);
      var updated = _connection;
      var stored = await widget.connectionManager.readTailnetSettings(
        updated.id,
      );
      if (status.isRunning) {
        updated = await widget.connectionManager.updateTailnetConfiguration(
          updated.id,
          stored.settings,
          clearAuthKey: true,
        );
        stored = await widget.connectionManager.readTailnetSettings(updated.id);
      }
      final mountedNow = mounted;
      final completionRunning = mountedNow && status.isRunning;
      int completionFallback() => !mountedNow ? 0 : (completionRunning ? 1 : 3);
      final completionCode = _tccCode(
        () => rust_tcc
            .tccCompletionCode(
              mounted: mountedNow,
              isRunning: completionRunning,
              notifyWhenNotRunning: false,
            )
            .toInt(),
      );
      final completion = switch (completionCode) {
        0 || 1 || 2 || 3 => completionCode,
        _ => completionFallback(),
      };
      if (completion == 0) return;
      if (!mounted) return;
      setState(() {
        _connection = updated;
        _status = status;
        _stored = stored;
        _busy = false;
        if (completion == 1) _authKey.clear();
      });
      if (completion == 1) widget.onConnectionChanged?.call(updated);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _status = _currentStatus();
        _error = context.sharedL10n.tailnet_operation_failed;
        _busy = false;
      });
    }
  }

  Future<void> _confirmForget() async {
    final l10n = context.sharedL10n;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.tailnet_forget_title),
        content: Text(l10n.tailnet_forget_body),
        actions: <Widget>[
          TextButton(
            key: const Key('tailnet_forget_cancel'),
            onPressed: () => Navigator.pop(context, false),
            child: Text(l10n.tailnet_cancel),
          ),
          FilledButton(
            key: const Key('tailnet_forget_confirm'),
            onPressed: () => Navigator.pop(context, true),
            child: Text(l10n.tailnet_forget_confirm),
          ),
        ],
      ),
    );
    final confirmedTrue = confirmed == true;
    final mountedNow = confirmedTrue && mounted;
    final busyNow = mountedNow && _busy;
    int forgetFallback() => (!confirmedTrue || !mountedNow || busyNow) ? 1 : 0;
    final forgetCode = _tccCode(
      () => rust_tcc
          .tccForgetGuardCode(
            confirmedTrue: confirmedTrue,
            mounted: mountedNow,
            busy: busyNow,
          )
          .toInt(),
    );
    final forget = switch (forgetCode) {
      0 || 1 => forgetCode,
      _ => forgetFallback(),
    };
    if (forget == 1) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _runtime.forgetNode(_connection.id);
      final updated = await widget.connectionManager.updateTailnetConfiguration(
        _connection.id,
        const TailnetConnectionSettings(),
        clearAuthKey: true,
      );
      if (!mounted) return;
      setState(() {
        _connection = updated;
        _stored = const TailnetStoredSettings(
          settings: TailnetConnectionSettings(),
        );
        _status = const TailnetNodeStatus(state: 'stopped');
        _authKey.clear();
        _busy = false;
      });
      widget.onConnectionChanged?.call(updated);
    } on TailnetSettingsPlanError {
      if (mounted) setState(() => _busy = false);
      rethrow;
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _status = _currentStatus();
        _error = context.sharedL10n.tailnet_operation_failed;
        _busy = false;
      });
    }
  }

  @override
  void dispose() {
    _authKey.dispose();
    _controlUrl.dispose();
    _hostname.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.sharedL10n;
    final supported = _runtime.nativeSupportPresent;
    final unsupported = TailnetRuntime.unsupportedReason(_connection);
    final enabled = _connection.tailnetEnabled;
    final status = _status ?? _currentStatus();
    // Ares v5.5.1 leaf: registration_failed gets a specific, localized
    // message instead of the raw native code. Other codes stay as-is.
    // (No change to the ephemeral default; that decision is still open.)
    final statusText = <String>[
      status.state,
      ...status.tailscaleIps,
      if (status.lastError == 'registration_failed')
        l10n.tailnet_registration_failed
      else if (status.lastError != null)
        status.lastError!,
    ].join(' · ');
    int toggleFallback() =>
        (unsupported != null || _busy || (!supported && !enabled)) ? 0 : 1;
    final toggleCode = _tccCode(
      () => rust_tcc
          .tccToggleCode(
            hasUnsupportedReason: unsupported != null,
            busy: _busy,
            supported: supported,
            enabled: enabled,
          )
          .toInt(),
    );
    final toggle = switch (toggleCode) {
      0 || 1 => toggleCode,
      _ => toggleFallback(),
    };
    int fieldsFallback() => (supported && !enabled && !_busy) ? 1 : 0;
    final fieldsCode = _tccCode(
      () => rust_tcc
          .tccFieldsEditableCode(
            supported: supported,
            enabled: enabled,
            busy: _busy,
          )
          .toInt(),
    );
    final fields = switch (fieldsCode) {
      0 || 1 => fieldsCode,
      _ => fieldsFallback(),
    };
    final retryRunning = enabled && status.isRunning;
    int retryFallback() =>
        (!enabled || retryRunning) ? 0 : (supported && !_busy ? 2 : 1);
    final retryCode = _tccCode(
      () => rust_tcc
          .tccRetryBuildCode(
            enabled: enabled,
            isRunning: retryRunning,
            supported: supported,
            busy: _busy,
          )
          .toInt(),
    );
    final retry = switch (retryCode) {
      0 || 1 || 2 => retryCode,
      _ => retryFallback(),
    };
    final forgetHasAuthKey = !enabled && _stored.hasAuthKey;
    int forgetBuildFallback() =>
        (!enabled && !forgetHasAuthKey) ? 0 : (supported && !_busy ? 2 : 1);
    final forgetBuildCode = _tccCode(
      () => rust_tcc
          .tccForgetBuildCode(
            enabled: enabled,
            hasAuthKey: forgetHasAuthKey,
            supported: supported,
            busy: _busy,
          )
          .toInt(),
    );
    final forgetBuild = switch (forgetBuildCode) {
      0 || 1 || 2 => forgetBuildCode,
      _ => forgetBuildFallback(),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const Divider(height: 24),
        Text(
          l10n.tailnet_title,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 4),
        Text(l10n.tailnet_subtitle, style: const TextStyle(fontSize: 12)),
        if (_loading)
          Padding(
            padding: const EdgeInsets.all(12),
            child: LinearProgressIndicator(semanticsLabel: l10n.loading),
          )
        else ...<Widget>[
          if (!supported)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                l10n.tailnet_unavailable,
                key: const Key('tailnet_unavailable'),
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          if (unsupported != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(unsupported),
            ),
          A11ySwitchTile(
            child: SwitchListTile(
              key: const Key('connection_tailnet_toggle'),
              contentPadding: EdgeInsets.zero,
              value: enabled,
              title: Text(l10n.tailnet_enable),
              onChanged: toggle == 1 ? _setEnabled : null,
            ),
          ),
          TextField(
            key: const Key('tailnet_auth_key_field'),
            controller: _authKey,
            enabled: fields == 1,
            obscureText: true,
            autocorrect: false,
            decoration: InputDecoration(
              labelText: l10n.tailnet_auth_key,
              hintText: _stored.hasAuthKey
                  ? '${l10n.tailnet_auth_key_masked}${_stored.maskedAuthKey}'
                  : l10n.tailnet_auth_key_hint,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('tailnet_control_url_field'),
            controller: _controlUrl,
            enabled: fields == 1,
            autocorrect: false,
            keyboardType: TextInputType.url,
            decoration: InputDecoration(
              labelText: l10n.tailnet_control_url,
              hintText: l10n.tailnet_control_url_hint,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('tailnet_hostname_field'),
            controller: _hostname,
            enabled: fields == 1,
            autocorrect: false,
            decoration: InputDecoration(labelText: l10n.tailnet_hostname),
          ),
          A11ySwitchTile(
            child: SwitchListTile(
              key: const Key('tailnet_ephemeral_toggle'),
              contentPadding: EdgeInsets.zero,
              value: _ephemeral,
              title: Text(l10n.tailnet_ephemeral),
              subtitle: Text(l10n.tailnet_ephemeral_hint),
              onChanged: fields == 1
                  ? (value) => setState(() => _ephemeral = value)
                  : null,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            '${l10n.tailnet_status}: $statusText',
            key: const Key('tailnet_status_text'),
          ),
          if (retry != 0)
            TextButton.icon(
              key: const Key('tailnet_retry_button'),
              onPressed: retry == 2 ? _retry : null,
              icon: const Icon(Icons.refresh),
              label: Text(l10n.tailnet_retry),
            ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                _error!,
                key: const Key('tailnet_error_text'),
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          const SizedBox(height: 8),
          Text(l10n.tailnet_acl_guidance, style: const TextStyle(fontSize: 12)),
          if (forgetBuild != 0)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: const Key('tailnet_forget_button'),
                onPressed: forgetBuild == 2 ? _confirmForget : null,
                icon: const Icon(Icons.delete_outline),
                label: Text(l10n.tailnet_forget),
              ),
            ),
        ],
      ],
    );
  }
}
