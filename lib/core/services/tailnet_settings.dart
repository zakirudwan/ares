import 'dart:convert';

import '../../src/rust/api/notification_tailnet.dart' as rust_tailnet;
import 'credential_store.dart';

/// Rust-only plan failure: native throw or malformed plan. Fail-loud;
/// Dart keeps only documented declines.
final class TailnetSettingsPlanError extends StateError {
  TailnetSettingsPlanError(super.message);
}

T _tailnetPlan<T>(T Function() call) {
  try {
    return call();
  } on TailnetSettingsPlanError {
    rethrow;
  } catch (err) {
    throw TailnetSettingsPlanError('plan failed: $err');
  }
}

/// Non-secret embedded-node options. This object never contains an auth key.
final class TailnetConnectionSettings {
  const TailnetConnectionSettings({
    this.enabled = false,
    this.controlUrl = '',
    this.hostname = 'ares-android',
    this.ephemeral = true,
  });

  final bool enabled;
  final String controlUrl;
  final String hostname;
  final bool ephemeral;

  Map<String, Object> toJson() => <String, Object>{
    'enabled': enabled,
    'control_url': controlUrl,
    'hostname': hostname,
    'ephemeral': ephemeral,
  };

  factory TailnetConnectionSettings.fromJson(Map<String, dynamic> json) {
    // Tier 15 (integrate29): explicit typed checks instead of raw casts.
    final rawEnabled = json['enabled'];
    final rawControlUrl = json['control_url'];
    final rawHostname = json['hostname'];
    final rawEphemeral = json['ephemeral'];
    if (rawEnabled != null && rawEnabled is! bool) {
      throw const FormatException('Invalid embedded Tailscale settings');
    }
    if (rawEphemeral != null && rawEphemeral is! bool) {
      throw const FormatException('Invalid embedded Tailscale settings');
    }
    if (rawControlUrl != null && rawControlUrl is! String) {
      throw const FormatException('Invalid Tailscale control URL');
    }
    if (rawHostname != null && rawHostname is! String) {
      throw const FormatException('Invalid embedded Tailscale hostname');
    }
    final settings = TailnetConnectionSettings(
      enabled: rawEnabled is bool ? rawEnabled : false,
      controlUrl: rawControlUrl is String ? rawControlUrl.trim() : '',
      hostname: rawHostname is String ? rawHostname.trim() : 'ares-android',
      ephemeral: rawEphemeral is bool ? rawEphemeral : true,
    );
    settings.validate();
    return settings;
  }

  void validate() {
    final label = RegExp(r'^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$');
    final hostnameOk = label.hasMatch(hostname);
    final hostnameCode = _tailnetPlan(
      () => rust_tailnet.tailnetHostnameCode(hostname: hostname),
    );
    if (hostnameCode != (hostnameOk ? 1 : 0)) {
      throw TailnetSettingsPlanError('hostname mismatch: $hostnameCode');
    }
    if (!hostnameOk) {
      throw const FormatException('Invalid embedded Tailscale hostname');
    }
    if (controlUrl.isEmpty) return;
    final uri = Uri.tryParse(controlUrl);
    final urlOk =
        uri != null &&
        uri.scheme == 'https' &&
        uri.host.isNotEmpty &&
        uri.userInfo.isEmpty &&
        !uri.hasQuery &&
        !uri.hasFragment;
    if (uri != null) {
      final urlCode = _tailnetPlan(
        () => rust_tailnet.tailnetControlUrlCode(
          scheme: uri.scheme,
          host: uri.host,
          userInfo: uri.userInfo,
          hasQuery: uri.hasQuery,
          hasFragment: uri.hasFragment,
        ),
      );
      if (urlCode != (urlOk ? 1 : 0)) {
        throw TailnetSettingsPlanError('control url mismatch: $urlCode');
      }
    }
    if (!urlOk) {
      throw const FormatException('Invalid Tailscale control URL');
    }
  }
}

final class TailnetStoredSettings {
  const TailnetStoredSettings({
    required this.settings,
    this.hasAuthKey = false,
  });

  final TailnetConnectionSettings settings;
  final bool hasAuthKey;

  /// Safe for display; never includes a prefix or suffix of the actual key.
  String get maskedAuthKey {
    final want = hasAuthKey ? '••••••••••••' : '';
    final masked = _tailnetPlan(
      () => rust_tailnet.tailnetMaskedKey(hasAuthKey: hasAuthKey),
    );
    if (masked != want) {
      throw TailnetSettingsPlanError('masked key mismatch');
    }
    return want;
  }
}

/// Per-connection opt-in and auth-key persistence in the same Keystore-backed
/// namespace as the other connection credentials. Nothing in this store is
/// added to SavedConnection.toMap or configuration exports.
final class TailnetSettingsStore {
  TailnetSettingsStore(this._credentials);

  static const String _prefix = 'connection_tailnet_v1.';
  final CredentialStore _credentials;

  String _key(String connectionId) {
    final id = base64Url.encode(utf8.encode(connectionId)).replaceAll('=', '');
    return '$_prefix$id';
  }

  Future<TailnetStoredSettings> read(String connectionId) async {
    final raw = await _credentials.read(_key(connectionId));
    if (raw == null) {
      return const TailnetStoredSettings(settings: TailnetConnectionSettings());
    }
    try {
      final json = jsonDecode(raw) as Map<String, dynamic>;
      final settings = TailnetConnectionSettings.fromJson(
        Map<String, dynamic>.from(json['settings'] as Map),
      );
      final authKey = json['auth_key'];
      if (authKey != null && authKey is! String) {
        throw const FormatException();
      }
      return TailnetStoredSettings(
        settings: settings,
        hasAuthKey: (authKey as String?)?.isNotEmpty == true,
      );
    } on TailnetSettingsPlanError {
      rethrow;
    } catch (_) {
      throw const CredentialStorageException(
        'Embedded Tailscale settings could not be read safely.',
      );
    }
  }

  Future<String?> _readAuthKey(String connectionId) async {
    final raw = await _credentials.read(_key(connectionId));
    if (raw == null) return null;
    try {
      return (jsonDecode(raw) as Map<String, dynamic>)['auth_key'] as String?;
    } catch (_) {
      throw const CredentialStorageException(
        'Embedded Tailscale settings could not be read safely.',
      );
    }
  }

  Future<void> write(
    String connectionId,
    TailnetConnectionSettings settings, {
    String? authKey,
    bool clearAuthKey = false,
  }) async {
    settings.validate();
    final normalizedKey = authKey?.trim();
    if (normalizedKey != null &&
        normalizedKey.isNotEmpty &&
        (!normalizedKey.startsWith('tskey-') ||
            normalizedKey.length > 4096 ||
            normalizedKey.contains(RegExp(r'\s')))) {
      throw const FormatException('Invalid Tailscale auth key');
    }
    final existing = clearAuthKey
        ? null
        : normalizedKey?.isNotEmpty == true
        ? normalizedKey
        : await _readAuthKey(connectionId);
    final encoded = jsonEncode(<String, Object?>{
      'settings': settings.toJson(),
      if (existing != null && existing.isNotEmpty) 'auth_key': existing,
    });
    final key = _key(connectionId);
    await _credentials.write(key, encoded);
    if (await _credentials.read(key) != encoded) {
      throw const CredentialStorageException(
        'Embedded Tailscale settings could not be verified safely.',
      );
    }
  }

  Future<void> clear(String connectionId) async {
    final key = _key(connectionId);
    await _credentials.delete(key);
    if (await _credentials.read(key) != null) {
      throw const CredentialStorageException(
        'Embedded Tailscale settings could not be cleared safely.',
      );
    }
  }

  /// Transaction-only snapshot for ConnectionManager rollback. Callers must not
  /// log, export, display, or retain this encoded value beyond the transaction.
  Future<String?> snapshotForRestore(String connectionId) =>
      _credentials.read(_key(connectionId));

  Future<void> restoreSnapshot(String connectionId, String? encoded) async {
    final key = _key(connectionId);
    if (encoded == null) {
      await _credentials.delete(key);
    } else {
      await _credentials.write(key, encoded);
    }
    if (await _credentials.read(key) != encoded) {
      throw const CredentialStorageException(
        'Embedded Tailscale settings could not be restored safely.',
      );
    }
  }

  /// Internal node-start boundary. The value is returned only to the native
  /// start call and is never included in status, metadata, logs, or exports.
  Future<String?> authKeyForStart(String connectionId) =>
      _readAuthKey(connectionId);
}
