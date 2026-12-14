import '../../src/rust/api/main_model_route.dart' as rust_route;

/// Rust main-model-route plan failed/malformed. Fail-loud. The
/// reviewed canonical endpoint table lives only in Rust now; the
/// Dart twin table was deleted with the fallback.
final class MainModelRoutePlanError extends StateError {
  MainModelRoutePlanError(super.message);
}

T _routePlan<T>(T Function() call) {
  try {
    return call();
  } on MainModelRoutePlanError {
    rethrow;
  } catch (_) {
    throw MainModelRoutePlanError('main model route plan failed');
  }
}

bool _routeUnpairedSurrogate(String s) {
  final units = s.codeUnits;
  for (var i = 0; i < units.length; i++) {
    final c = units[i];
    if (c >= 0xd800 && c <= 0xdbff) {
      if (i + 1 >= units.length ||
          units[i + 1] < 0xdc00 ||
          units[i + 1] > 0xdfff) {
        return true;
      }
      i++;
    } else if (c >= 0xdc00 && c <= 0xdfff) {
      return true;
    }
  }
  return false;
}

bool _routeNonAscii(String s) => s.codeUnits.any((c) => c > 127);

/// A persisted canonical standard URL is not an endpoint override. Named active
/// endpoints still take precedence, even when they use a canonical URL.
/// Only trailing slashes are equivalent: paths, query, userinfo and fragments
/// must never be discarded to turn an override into a standard assignment.
bool mainModelUsesCustomEndpoint(String provider, String baseUrl) {
  bool plainDecline() {
    if (provider == 'custom' ||
        provider == 'local' ||
        provider.startsWith('custom:')) {
      return true;
    }
    if (baseUrl.isEmpty) return false;
    // Decline berarti provider/baseUrl non-ASCII: provider non-ASCII
    // tak ada di tabel kanonis ASCII, dan baseUrl non-ASCII tak bisa
    // sama dengan URL kanonis ASCII sesudah slash ekor dibuang.
    return true;
  }

  if (_routeUnpairedSurrogate(provider) || _routeUnpairedSurrogate(baseUrl)) {
    return plainDecline();
  }
  final code = _routePlan(
    () => rust_route.mainModelCustomEndpointCode(
      provider: provider,
      baseUrl: baseUrl,
    ),
  );
  if (code >= 0 && code <= 1) return code == 1;
  if (code == -1) {
    if (!_routeNonAscii(provider) && !_routeNonAscii(baseUrl)) {
      throw MainModelRoutePlanError('mainModelCustomEndpointCode decline');
    }
    return plainDecline();
  }
  throw MainModelRoutePlanError('mainModelCustomEndpointCode payload');
}

/// Provider names the gateway routes as an endpoint with no name of
/// its own; the set lives in Rust, matched in any letter case.
bool isUnnamedEndpointProvider(String provider) {
  // Trim/lowercase Unicode Dart dulu; nama sah semuanya ASCII, jadi
  // sisa non-ASCII pasti bukan nama tak bernama.
  final name = provider.trim().toLowerCase();
  if (_routeNonAscii(name)) return false;
  final code = _routePlan(
    () => rust_route.unnamedEndpointProviderCode(provider: name),
  );
  if (code >= 0 && code <= 1) return code == 1;
  throw MainModelRoutePlanError('unnamedEndpointProviderCode payload');
}

/// An endpoint address as the gateway compares them: no surrounding space,
/// no trailing slash, any letter case.
String normaliseEndpointAddress(Object? raw) {
  if (raw is! String) return '';
  String plain() => raw.trim().replaceFirst(RegExp(r'/+$'), '').toLowerCase();
  if (_routeUnpairedSurrogate(raw)) return plain();
  final plan = _routePlan(
    () => rust_route.normaliseEndpointAddressPlan(raw: raw),
  );
  if (plan != null) {
    if (plan != plain()) {
      throw MainModelRoutePlanError('normaliseEndpointAddressPlan payload');
    }
    return plan;
  }
  // Decline sah: non-ASCII, trim/lowercase Unicode Dart berkuasa.
  if (!_routeNonAscii(raw)) {
    throw MainModelRoutePlanError('normaliseEndpointAddressPlan decline');
  }
  return plain();
}

/// [provider] has a reviewed standard address and [baseUrl] is that address.
/// Null when the app has no reviewed address for [provider].
bool? isReviewedStandardEndpoint(String provider, String baseUrl) {
  // Provider non-ASCII tak mungkin ada di tabel kanonis ASCII, tapi
  // trim/lowercase Unicode bisa menyisakan nama ASCII sah (mis. NBSP
  // di tepi) — kasus itu tetap harus lewat Rust sesudah Dart trim.
  final name = provider.trim().toLowerCase();
  if (_routeUnpairedSurrogate(provider) || _routeUnpairedSurrogate(baseUrl)) {
    if (_routeNonAscii(name)) return null;
    // Nama ASCII sah, baseUrl ber-surrogate tak bisa sama dengan
    // URL kanonis; tapi provider tak dikenal harus null, bukan false.
    // Rust memutuskan dikenal/tidak dari nama saja lewat baseUrl kosong
    // tidak cukup (0 bisa berarti tak sama), jadi pakai kode dengan
    // baseUrl pengganti non-kanonis ASCII.
    final probe = _routePlan(
      () => rust_route.reviewedStandardEndpointCode(
        provider: name,
        baseUrl: 'https://invalid.invalid',
      ),
    );
    if (probe == 2) return null;
    if (probe == 0) return false;
    throw MainModelRoutePlanError('reviewedStandardEndpointCode payload');
  }
  final code = _routePlan(
    () => rust_route.reviewedStandardEndpointCode(
      provider: provider,
      baseUrl: baseUrl,
    ),
  );
  if (code == 2) return null;
  if (code >= 0 && code <= 1) return code == 1;
  if (code == -1) {
    if (!_routeNonAscii(provider) && !_routeNonAscii(baseUrl)) {
      throw MainModelRoutePlanError('reviewedStandardEndpointCode decline');
    }
    if (_routeNonAscii(name)) return null;
    // Nama ASCII sah; baseUrl non-ASCII yang ternormalisasi tetap
    // non-ASCII tak bisa sama dengan kanonis, kecuali non-ASCII-nya
    // hanya whitespace tepi yang ter-trim Dart — normalisasi Dart
    // dulu, lalu tanya Rust dengan hasil ASCII-nya.
    final normalised = normaliseEndpointAddress(baseUrl);
    if (_routeNonAscii(normalised) || normalised.trim() != normalised) {
      // Normalisasi menyisakan whitespace tepi (mis. "url /" + NBSP):
      // tak bisa sama dengan kanonis, dan retry ke Rust akan me-trim
      // ulang lalu salah menganggapnya standar.
      final probe = _routePlan(
        () => rust_route.reviewedStandardEndpointCode(
          provider: name,
          baseUrl: 'https://invalid.invalid',
        ),
      );
      if (probe == 2) return null;
      if (probe == 0) return false;
      throw MainModelRoutePlanError('reviewedStandardEndpointCode payload');
    }
    final retry = _routePlan(
      () => rust_route.reviewedStandardEndpointCode(
        provider: name,
        baseUrl: normalised,
      ),
    );
    if (retry == 2) return null;
    if (retry >= 0 && retry <= 1) return retry == 1;
    throw MainModelRoutePlanError('reviewedStandardEndpointCode payload');
  }
  throw MainModelRoutePlanError('reviewedStandardEndpointCode payload');
}

/// `process://<provider>`: the address an external-process provider plugin
/// registers for itself (`agent/process_transport.py`). The gateway writes it
/// back whenever that provider is chosen, so it is never lost.
bool isProviderOwnProcessAddress(String provider, String baseUrl) {
  final uri = Uri.tryParse(baseUrl.trim());
  return uri != null &&
      uri.scheme.toLowerCase() == 'process' &&
      uri.host.toLowerCase() == provider.trim().toLowerCase() &&
      uri.path.replaceAll('/', '').isEmpty;
}
