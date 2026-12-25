import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

import '../l10n/service_strings.dart';
import '../models/connection.dart';
import 'gateway_headers.dart';
import '../../src/rust/api/backup_crypto.dart' as rust_backup_crypto;

/// Rust-only key-derivation failure: native throw or malformed key.
/// Fail-loud; never carries secret material.
final class ConfigBackupPlanError extends StateError {
  ConfigBackupPlanError(super.message);
}

/// Raised for every backup failure. The message is intentionally generic and
/// never carries platform errors or secret material, so it can be surfaced
/// directly in the UI.
class ConfigBackupException implements Exception {
  final String message;

  const ConfigBackupException(this.message);

  @override
  String toString() => message;
}

Never _backupDamaged() {
  throw ConfigBackupException(
    serviceStrings.rel_svc_backup_damaged_unreadable,
  );
}

String _backupString(Object? value) {
  if (value is String) return value;
  _backupDamaged();
}

String? _backupOptString(Object? value) {
  if (value == null || value is String) return value as String?;
  _backupDamaged();
}

bool _backupOptBool(Object? value) {
  if (value == null || value is bool) return (value as bool?) ?? false;
  _backupDamaged();
}

int? _backupOptInt(Object? value) {
  if (value == null || value is int) return value as int?;
  _backupDamaged();
}

Map<String, dynamic> _backupMap(Object? value) {
  if (value is Map) {
    try {
      return Map<String, dynamic>.from(value);
    } catch (_) {
      _backupDamaged();
    }
  }
  _backupDamaged();
}

/// A client identity carried inside an encrypted configuration backup.
///
/// The PEM contents live here (not in the connection metadata) so a backup can
/// restore mTLS on another device. This object is only ever serialized inside
/// [ConfigBackup], which [ConfigBackupCodec] encrypts.
class ClientCertificateBackup {
  final String label;
  final String certificatePem;
  final String privateKeyPem;

  /// Password for an encrypted PEM key, when the key itself is encrypted.
  final String? password;

  const ClientCertificateBackup({
    required this.label,
    required this.certificatePem,
    required this.privateKeyPem,
    this.password,
  });

  Map<String, dynamic> toJson() => <String, dynamic>{
    'label': label,
    'certificate_pem': certificatePem,
    'private_key_pem': privateKeyPem,
    if (password != null) 'private_key_password': password,
  };

  factory ClientCertificateBackup.fromJson(Map<String, dynamic> json) {
    // Tier 15 (integrate29): validate every field instead of raw casts.
    final label = _backupString(json['label']);
    final certificatePem = _backupString(json['certificate_pem']);
    final privateKeyPem = _backupString(json['private_key_pem']);
    final password = _backupOptString(json['private_key_password']);
    return ClientCertificateBackup(
      label: label,
      certificatePem: certificatePem,
      privateKeyPem: privateKeyPem,
      password: password,
    );
  }
}

/// A complete, portable snapshot of what the user configured on this device:
/// every saved connection (including its secrets) plus the non-secret app
/// preferences.
///
/// This object is only ever written to disk through [ConfigBackupCodec], which
/// encrypts it. It must never be serialized to an unprotected file.
class ConfigBackup {
  static const String format = 'hermes-android-config';

  /// v2 adds optional mTLS client identities ([clientCertificates]).
  static const int currentVersion = 2;

  final DateTime createdAt;
  final String appVersion;
  final List<SavedConnection> connections;
  final Map<String, Object> preferences;

  /// Client certificate/key PEM contents keyed by connection id.
  final Map<String, ClientCertificateBackup> clientCertificates;

  ConfigBackup({
    required this.createdAt,
    required this.appVersion,
    required this.connections,
    required this.preferences,
    this.clientCertificates = const <String, ClientCertificateBackup>{},
  });

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'format': format,
      'version': currentVersion,
      'created_at': createdAt.toUtc().toIso8601String(),
      'app_version': appVersion,
      'connections': connections.map(_connectionToJson).toList(),
      if (clientCertificates.isNotEmpty)
        'client_certificates': clientCertificates.map(
          (id, certificate) => MapEntry(id, certificate.toJson()),
        ),
      'preferences': preferences.map(
        (key, value) => MapEntry(key, _preferenceToJson(value)),
      ),
    };
  }

  factory ConfigBackup.fromJson(Map<String, dynamic> json) {
    if (json['format'] != format) {
      throw ConfigBackupException(
        serviceStrings.rel_svc_backup_not_hermes_configuration_backup,
      );
    }
    final version = json['version'];
    if (version is! int || version < 1 || version > currentVersion) {
      throw ConfigBackupException(
        serviceStrings.rel_svc_backup_newer_version_cannot_import,
      );
    }

    try {
      final rawConnectionsValue = json['connections'];
      if (rawConnectionsValue is! List) _backupDamaged();
      final rawConnections = rawConnectionsValue;
      final rawPreferences = json['preferences'] == null
          ? const <String, dynamic>{}
          : _backupMap(json['preferences']);
      final rawCertificates = json['client_certificates'] == null
          ? const <String, dynamic>{}
          : _backupMap(json['client_certificates']);
      final certificates = <String, ClientCertificateBackup>{};
      for (final entry in rawCertificates.entries) {
        certificates[entry.key] = ClientCertificateBackup.fromJson(
          _backupMap(entry.value),
        );
      }
      final connectionMaps = <Map<String, dynamic>>[];
      for (final entry in rawConnections) {
        connectionMaps.add(_backupMap(entry));
      }
      final connections = connectionMaps.map(_connectionFromJson).toList();
      // Explicitly reject an unreadable restoration instead of claiming a
      // complete restore that silently dropped mTLS. The marker must be a
      // real bool: any other value fails closed rather than bypassing mTLS.
      for (final map in connectionMaps) {
        if (!map.containsKey('requires_client_certificate')) continue;
        final marker = map['requires_client_certificate'];
        if (marker is! bool) _backupDamaged();
        if (marker && !certificates.containsKey(map['id'])) {
          throw ConfigBackupException(
            serviceStrings.rel_svc_backup_missing_client_certificate,
          );
        }
      }
      final rawCreatedAt = _backupOptString(json['created_at']);
      final rawAppVersion = _backupOptString(json['app_version']);
      final preferences = <String, Object>{};
      for (final entry in rawPreferences.entries) {
        preferences[entry.key] = _preferenceFromJson(_backupMap(entry.value));
      }

      return ConfigBackup(
        createdAt:
            DateTime.tryParse(rawCreatedAt ?? '')?.toUtc() ??
            DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
        appVersion: rawAppVersion ?? 'unknown',
        connections: connections,
        clientCertificates: certificates,
        preferences: preferences,
      );
    } on ConfigBackupException {
      rethrow;
    } on GatewayHeadersPlanError {
      rethrow;
    } catch (_) {
      throw ConfigBackupException(
        serviceStrings.rel_svc_backup_damaged_unreadable,
      );
    }
  }

  static Map<String, dynamic> _connectionToJson(SavedConnection connection) {
    return <String, dynamic>{
      'id': connection.id,
      'label': connection.label,
      'host': connection.host,
      'port': connection.port,
      'api_key': connection.apiKey,
      'use_https': connection.useHttps,
      'gateway_prefix': connection.gatewayPrefix,
      'dashboard_prefix': connection.dashboardPrefix,
      'dashboard_proxied': connection.dashboardProxied,
      'desktop_gateway_url': connection.desktopGatewayUrl,
      'dashboard_port': connection.dashboardPortOverride,
      'dashboard_username': connection.dashboardUsername,
      'dashboard_password': connection.dashboardPassword,
      'gateway_profile': connection.gatewayProfile,
      if (connection.singleLogin) 'single_login': true,
      if (connection.signInMethod != null)
        'sign_in_method': connection.signInMethod,
      if (connection.deploymentToken != null &&
          connection.deploymentToken!.isNotEmpty)
        'deployment_token': connection.deploymentToken,
      if (connection.customHeaders.isNotEmpty)
        'custom_headers': connection.customHeaders,
      // Paths are device-specific and meaningless on the target device; the
      // PEM contents travel in `client_certificates`. The marker lets a
      // hand-edited file fail closed instead of silently dropping mTLS.
      if (connection.clientCertificate != null)
        'requires_client_certificate': true,
    };
  }

  static SavedConnection _connectionFromJson(Map<String, dynamic> map) {
    String? nonEmpty(Object? value) {
      final text = _backupOptString(value)?.trim();
      return (text == null || text.isEmpty) ? null : text;
    }

    // Tier 15 (integrate29): validate every field instead of raw casts.
    final id = _backupString(map['id']);
    final label = _backupString(map['label']);
    final host = _backupString(map['host']);
    final port = _backupOptInt(map['port']) ?? 8642;
    final apiKey = _backupOptString(map['api_key']) ?? '';
    final useHttps = _backupOptBool(map['use_https']);
    final dashboardProxied = _backupOptBool(map['dashboard_proxied']);
    final dashboardPortOverride = _backupOptInt(map['dashboard_port']);
    final singleLogin = _backupOptBool(map['single_login']);

    final Map<String, String> customHeaders;
    final rawHeaders = map['custom_headers'];
    if (rawHeaders == null) {
      customHeaders = const <String, String>{};
    } else if (rawHeaders is Map) {
      final normalized = <String, dynamic>{};
      for (final entry in rawHeaders.entries) {
        if (entry.key is! String || entry.value is! String) {
          _backupDamaged();
        }
        normalized[entry.key as String] = entry.value;
      }
      customHeaders = normalizeRemoteHeaders(normalized);
    } else {
      _backupDamaged();
    }

    return SavedConnection(
      id: id,
      label: label,
      host: host,
      port: port,
      apiKey: apiKey,
      useHttps: useHttps,
      gatewayPrefix: nonEmpty(map['gateway_prefix']),
      dashboardPrefix: nonEmpty(map['dashboard_prefix']),
      dashboardProxied: dashboardProxied,
      desktopGatewayUrl: nonEmpty(map['desktop_gateway_url']),
      dashboardPortOverride: dashboardPortOverride,
      dashboardUsername: nonEmpty(map['dashboard_username']),
      dashboardPassword: nonEmpty(map['dashboard_password']),
      gatewayProfile: nonEmpty(map['gateway_profile']),
      singleLogin: singleLogin,
      signInMethod: nonEmpty(map['sign_in_method']),
      deploymentToken: nonEmpty(map['deployment_token']),
      customHeaders: customHeaders,
    );
  }

  /// Preferences are tagged with their runtime type. Without the tag a Dart
  /// `int` would come back as a `double` (or vice versa) after the JSON round
  /// trip and `SharedPreferences` would then reject the write.
  static Map<String, dynamic> _preferenceToJson(Object value) {
    if (value is bool) {
      return <String, dynamic>{'type': 'bool', 'value': value};
    }
    if (value is int) {
      return <String, dynamic>{'type': 'int', 'value': value};
    }
    if (value is double) {
      return <String, dynamic>{'type': 'double', 'value': value};
    }
    if (value is String) {
      return <String, dynamic>{'type': 'string', 'value': value};
    }
    if (value is List<String>) {
      return <String, dynamic>{'type': 'string_list', 'value': value};
    }
    throw ConfigBackupException(
      serviceStrings.rel_svc_backup_unsupported_preference_type,
    );
  }

  static Object _preferenceFromJson(Map<String, dynamic> entry) {
    final type = entry['type'];
    final value = entry['value'];
    switch (type) {
      case 'bool':
        if (value is bool) return value;
        break;
      case 'int':
        if (value is int) return value;
        break;
      case 'double':
        if (value is num) return value.toDouble();
        break;
      case 'string':
        if (value is String) return value;
        break;
      case 'string_list':
        if (value is List && value.every((item) => item is String)) {
          return value.cast<String>().toList();
        }
        break;
    }
    throw ConfigBackupException(
      serviceStrings.rel_svc_backup_damaged_unreadable,
    );
  }
}

/// Encrypts and decrypts a [ConfigBackup] with a user-supplied passphrase.
///
/// The exported file holds API keys and dashboard passwords, so it is always
/// encrypted: PBKDF2-HMAC-SHA256 derives a key from the passphrase, and
/// AES-256-GCM provides confidentiality plus authentication. A tampered file
/// fails the MAC check and is rejected instead of being partially imported.
class ConfigBackupCodec {
  static const String envelopeFormat = 'hermes-android-config-encrypted';
  static const int envelopeVersion = 1;
  static const int defaultIterations = 210000;
  static const int _maxIterations = 2000000;
  static const int _saltLength = 16;
  static const int _nonceLength = 12;

  static final Random _random = Random.secure();

  static Future<String> encrypt(
    ConfigBackup backup, {
    required String passphrase,
    int iterations = defaultIterations,
  }) async {
    if (passphrase.trim().isEmpty) {
      throw ConfigBackupException(
        serviceStrings.rel_svc_backup_choose_passphrase_api_keys,
      );
    }
    if (iterations < 1 || iterations > _maxIterations) {
      throw ConfigBackupException(
        serviceStrings.rel_svc_backup_could_not_protect_safely,
      );
    }

    final salt = _randomBytes(_saltLength);
    final nonce = _randomBytes(_nonceLength);
    final secretKey = await _deriveKey(passphrase, salt, iterations);
    final plaintext = utf8.encode(jsonEncode(backup.toJson()));

    final SecretBox box;
    try {
      box = await AesGcm.with256bits().encrypt(
        plaintext,
        secretKey: secretKey,
        nonce: nonce,
      );
    } catch (_) {
      throw ConfigBackupException(
        serviceStrings.rel_svc_backup_could_not_protect_safely,
      );
    }

    return jsonEncode(<String, dynamic>{
      'format': envelopeFormat,
      'version': envelopeVersion,
      'kdf': <String, dynamic>{
        'algorithm': 'pbkdf2-hmac-sha256',
        'iterations': iterations,
        'salt': base64Encode(salt),
      },
      'cipher': <String, dynamic>{
        'algorithm': 'aes-256-gcm',
        'nonce': base64Encode(box.nonce),
        'ciphertext': base64Encode(box.cipherText),
        'mac': base64Encode(box.mac.bytes),
      },
    });
  }

  static Future<ConfigBackup> decrypt(
    String armored, {
    required String passphrase,
  }) async {
    final Map<String, dynamic> envelope;
    try {
      envelope = jsonDecode(armored) as Map<String, dynamic>;
    } catch (_) {
      throw ConfigBackupException(
        serviceStrings.rel_svc_backup_not_hermes_configuration_backup,
      );
    }

    if (envelope['format'] != envelopeFormat) {
      throw ConfigBackupException(
        serviceStrings.rel_svc_backup_not_hermes_configuration_backup,
      );
    }
    final version = envelope['version'];
    if (version is! int || version < 1 || version > envelopeVersion) {
      throw ConfigBackupException(
        serviceStrings.rel_svc_backup_newer_version_cannot_import,
      );
    }

    final int iterations;
    final List<int> salt;
    final List<int> nonce;
    final List<int> ciphertext;
    final List<int> mac;
    try {
      final kdf = envelope['kdf'] as Map<String, dynamic>;
      final cipher = envelope['cipher'] as Map<String, dynamic>;
      if (kdf['algorithm'] != 'pbkdf2-hmac-sha256' ||
          cipher['algorithm'] != 'aes-256-gcm') {
        throw ConfigBackupException(
          serviceStrings.rel_svc_backup_unsupported_encryption,
        );
      }
      iterations = kdf['iterations'] as int;
      salt = base64Decode(kdf['salt'] as String);
      nonce = base64Decode(cipher['nonce'] as String);
      ciphertext = base64Decode(cipher['ciphertext'] as String);
      mac = base64Decode(cipher['mac'] as String);
    } on ConfigBackupException {
      rethrow;
    } catch (_) {
      throw ConfigBackupException(
        serviceStrings.rel_svc_backup_damaged_unreadable,
      );
    }

    // An untrusted file must never be able to pin the UI thread by asking for
    // an unbounded amount of key-stretching work.
    if (iterations < 1 || iterations > _maxIterations) {
      throw ConfigBackupException(
        serviceStrings.rel_svc_backup_damaged_unreadable,
      );
    }

    final secretKey = await _deriveKey(passphrase, salt, iterations);

    final List<int> plaintext;
    try {
      plaintext = await AesGcm.with256bits().decrypt(
        SecretBox(ciphertext, nonce: nonce, mac: Mac(mac)),
        secretKey: secretKey,
      );
    } catch (_) {
      // Wrong passphrase and tampered ciphertext are indistinguishable here by
      // design — both fail the GCM authentication tag.
      throw ConfigBackupException(
        serviceStrings.rel_svc_backup_wrong_passphrase_or_altered,
      );
    }

    try {
      return ConfigBackup.fromJson(
        jsonDecode(utf8.decode(plaintext)) as Map<String, dynamic>,
      );
    } on ConfigBackupException {
      rethrow;
    } catch (_) {
      throw ConfigBackupException(
        serviceStrings.rel_svc_backup_damaged_unreadable,
      );
    }
  }

  static Future<SecretKey> _deriveKey(
    String passphrase,
    List<int> salt,
    int iterations,
  ) async {
    // Key derivation runs Rust-only in the Rust port
    // (`rust/src/api/backup_crypto.rs`, PBKDF2-HMAC-SHA256, same
    // iteration count) on the FRB thread pool; native failure or a
    // malformed key throws [ConfigBackupPlanError] fail-loud.
    final List<int> key;
    try {
      key = await rust_backup_crypto.deriveBackupKey(
        passphrase: utf8.encode(passphrase),
        salt: Uint8List.fromList(salt),
        iterations: iterations,
      );
    } catch (e) {
      throw ConfigBackupPlanError('backup key derivation failed');
    }
    if (key.length != 32) {
      throw ConfigBackupPlanError('backup key derivation malformed');
    }
    return SecretKey(key);
  }

  static Uint8List _randomBytes(int length) {
    final bytes = Uint8List(length);
    for (var i = 0; i < length; i++) {
      bytes[i] = _random.nextInt(256);
    }
    return bytes;
  }
}
