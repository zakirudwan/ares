// User opt-in for private/LAN hosts (allowed_private pattern).
//
// The SSRF guard refuses private hosts by default. A host the user
// explicitly lists here (exact host only, https still required) may be
// reached by direct voice, push endpoint/relay checks and the reader.
// The list is user-owned: it is only ever written from Settings, never
// from a server/gateway response, and defaults to empty.
import 'dart:io' show InternetAddress, InternetAddressType;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Current opt-in set, normalized (lowercase, no trailing dot).
/// Loaded at startup by `NextGenPreferences.load`.
final ValueNotifier<Set<String>> allowedPrivateHosts = ValueNotifier(const {});

abstract final class AllowedPrivateHostsPreference {
  static const storageKey = 'allowed_private_hosts';
  static const maxHosts = 32;

  /// Normalizes one entry, or null when it is not a bare host.
  /// Schemes, ports, paths, credentials, wildcards and whitespace are
  /// refused: opt-in is exact-host only.
  static String? normalize(String raw) {
    var host = raw.trim().toLowerCase();
    while (host.endsWith('.')) {
      host = host.substring(0, host.length - 1);
    }
    if (host.isEmpty || host.length > 253) return null;
    // IPv6 literals may be typed bracketed (as in URLs) or bare; store bare.
    if (host.startsWith('[') && host.endsWith(']')) {
      host = host.substring(1, host.length - 1);
    }
    if (host.contains(':')) {
      // Bare IPv6 only (host:port has one colon and never parses).
      final parsed = InternetAddress.tryParse(host);
      if (parsed == null || parsed.type != InternetAddressType.IPv6) {
        return null;
      }
      return host;
    }
    if (host.contains(RegExp(r'[\s/:@*?#\[\]\\]'))) return null;
    if (host.startsWith('.') || host.startsWith('-') || host.contains('..')) {
      return null;
    }
    return host;
  }

  /// Parses free-form Settings text (comma/space/newline separated).
  /// Returns null when any entry is invalid or the cap is exceeded, so
  /// a typo never silently drops or widens the opt-in.
  static Set<String>? parse(String text) {
    final parts = text
        .split(RegExp(r'[,\s]+'))
        .where((part) => part.isNotEmpty)
        .toList();
    if (parts.length > maxHosts) return null;
    final hosts = <String>{};
    for (final part in parts) {
      final host = normalize(part);
      if (host == null) return null;
      hosts.add(host);
    }
    return Set.unmodifiable(hosts);
  }

  static Set<String> read(SharedPreferences prefs) {
    try {
      final raw = prefs.get(storageKey);
      if (raw is! List) return const {};
      final hosts = <String>{};
      for (final entry in raw) {
        if (entry is! String) continue;
        final host = normalize(entry);
        if (host != null) hosts.add(host);
        if (hosts.length >= maxHosts) break;
      }
      return Set.unmodifiable(hosts);
    } catch (_) {
      return const {};
    }
  }

  static void loadFromPrefs(SharedPreferences prefs) {
    allowedPrivateHosts.value = read(prefs);
  }

  static Future<void> set(SharedPreferences prefs, Set<String> hosts) async {
    final sorted = hosts.toList()..sort();
    allowedPrivateHosts.value = Set.unmodifiable(sorted);
    try {
      await prefs.setStringList(storageKey, sorted);
    } catch (_) {
      // The choice still holds for this run if storage fails.
    }
  }
}
