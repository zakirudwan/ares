// User opt-in for private/LAN hosts (allowed_private pattern).
//
// The SSRF guard refuses private hosts by default. A host the user
// explicitly lists here (exact host only, https still required) may be
// reached by direct voice and the reader on this phone. It never
// authorizes server-side fetches (push relay/endpoint): the phone
// user's LAN is not the server's LAN.
// The list is user-owned: it is only ever written from Settings, never
// from a server/gateway response, and defaults to empty.
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'public_host_guard.dart' show canonicalOptInHost;

/// Current opt-in set, normalized (lowercase, no trailing dot).
/// Loaded at startup by `NextGenPreferences.load`.
final ValueNotifier<Set<String>> allowedPrivateHosts = ValueNotifier(const {});

abstract final class AllowedPrivateHostsPreference {
  static const storageKey = 'allowed_private_hosts';
  static const maxHosts = 32;

  /// Normalizes one entry to its canonical form, or null when it is
  /// refused: schemes/ports/paths/credentials/wildcards, `[]` and other
  /// bracketed non-IPv6, non-canonical numeric forms, loopback,
  /// link-local, metadata and localhost hosts, reserved ranges, and
  /// DNS names with non-strict labels. IPv6 is stored RFC 5952
  /// canonical (fd00:0:0:0::1 -> fd00::1). See [canonicalOptInHost].
  static String? normalize(String raw) => canonicalOptInHost(raw);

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
    // Re-canonicalize on write too: a programmatic caller can never
    // store a loopback/metadata/non-canonical entry parse refused.
    final sorted = <String>{
      for (final host in hosts) ?normalize(host),
    }.take(maxHosts).toList()..sort();
    allowedPrivateHosts.value = Set.unmodifiable(sorted);
    try {
      await prefs.setStringList(storageKey, sorted);
    } catch (_) {
      // The choice still holds for this run if storage fails.
    }
  }
}
