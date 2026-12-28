// Inline embeds, matching Hermes Desktop's "Inline Embeds" setting
// (apps/desktop/src/store/embed-consent.ts and embeds/providers/). A rich
// preview reaches out to a third party, so by default it waits behind a
// placeholder until the reader loads it once or always allows the service.
//
// Ares has no WebView: nothing here runs a provider's scripts or frames.
// Markdown images are decoded from a capped https download, and provider
// previews are a public thumbnail and title from a documented endpoint
// (oEmbed, or YouTube's thumbnail URL). Tapping a preview opens the link in
// the browser.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:url_launcher/url_launcher.dart';

import '../../nextgen/theme/nextgen_theme.dart';
import '../../src/rust/api/embeds.dart' as rust_embeds;
import '../../src/rust/api/inline_embeds.dart' as rust_iem;
import '../l10n/l10n.dart';
import '../services/public_host_guard.dart';
import '../theme/hermes_theme.dart';
import 'reading_controls.dart';

/// The services Desktop embeds. [id] is Desktop's provider id and the key a
/// standing "Always allow" is saved under.
enum EmbedProvider {
  youtube('youtube', 'YouTube'),
  vimeo('vimeo', 'Vimeo'),
  instagram('instagram', 'Instagram'),
  pinterest('pinterest', 'Pinterest'),
  tiktok('tiktok', 'TikTok'),
  twitter('twitter', 'X'),
  spotify('spotify', 'Spotify'),
  googleMaps('googlemaps', 'Google Maps'),
  openStreetMap('openstreetmap', 'OpenStreetMap');

  const EmbedProvider(this.id, this.label);

  final String id;
  final String label;

  /// Whether showing a preview contacts the provider. Instagram, Pinterest
  /// and the map services publish no keyless thumbnail or title endpoint,
  /// so their card is drawn from the link alone and needs no consent.
  bool get fetches => switch (this) {
    youtube || vimeo || twitter || tiktok || spotify => true,
    instagram || pinterest || googleMaps || openStreetMap => false,
  };

  static EmbedProvider? withId(String id) {
    for (final provider in values) {
      if (provider.id == id) return provider;
    }
    return null;
  }
}

/// The service key an https Markdown image is allowed under: its host.
String imageEmbedService(String host) => 'image:$host';

/// True when [host] is [domain] or one of its subdomains. Never a substring
/// match: `eviltiktok.com` is not `tiktok.com`, and
/// `maps.google.evil.example` is not Google.
bool hostIs(String host, String domain) =>
    host == domain || host.endsWith('.$domain');

/// A recognised provider link, resolved without any network access.
@immutable
final class EmbedDescriptor {
  const EmbedDescriptor._({
    required this.provider,
    required this.id,
    required this.source,
    this.detail,
  });

  final EmbedProvider provider;

  /// Stable per embed, e.g. `youtube:dQw4w9WgXcQ`.
  final String id;

  /// The link as the reply wrote it; opened in the browser on tap.
  final Uri source;

  /// The video id, track, place or coordinates the link names.
  final String? detail;

  /// The host named on the placeholder. X posts often arrive as
  /// twitter.com links; Desktop shows the current brand.
  String get host => provider == EmbedProvider.twitter
      ? 'x.com'
      : source.host.startsWith('www.')
      ? source.host.substring(4)
      : source.host;

  @override
  bool operator ==(Object other) =>
      other is EmbedDescriptor && other.id == id && other.source == source;

  @override
  int get hashCode => Object.hash(id, source);
}

const _maxUrlLength = 2048;

Uri? _webUri(String raw) {
  final uri = (raw.isEmpty || raw.length > _maxUrlLength)
      ? null
      : Uri.tryParse(raw.trim());
  final plan = _iemPlan(
    () => rust_iem.iemWebUriGate(
      len: raw.length,
      parsedNull: raw.isNotEmpty && raw.length <= _maxUrlLength && uri == null,
      schemeOk: uri != null && (uri.scheme == 'https' || uri.scheme == 'http'),
      hostEmpty: uri != null && uri.host.isEmpty,
      userinfoNonempty: uri != null && uri.userInfo.isNotEmpty,
    ),
    1,
  );
  return plan == 1 ? uri : null;
}

final _youtubeId = RegExp(r'^[A-Za-z0-9_-]{11}$');
final _digits = RegExp(r'^\d{1,32}$');
final _slug = RegExp(r'^[A-Za-z0-9_-]{1,64}$');
final _spotifyId = RegExp(r'^[A-Za-z0-9]{1,64}$');
final _latLng = RegExp(
  r'@(-?\d{1,3}(?:\.\d{1,12})?),(-?\d{1,3}(?:\.\d{1,12})?)(?:,(\d{1,2}(?:\.\d{1,6})?)z)?',
);
final _osmMap = RegExp(
  r'map=(\d{1,2}(?:\.\d{1,6})?)/(-?\d{1,3}(?:\.\d{1,12})?)/(-?\d{1,3}(?:\.\d{1,12})?)',
);

const _spotifyTypes = {
  'album',
  'artist',
  'episode',
  'playlist',
  'show',
  'track',
};

// Pinterest's locale sites (Desktop matched any host containing
// "pinterest.", which also accepts evilpinterest.example).
const _pinterestDomains = [
  'pinterest.com',
  'pinterest.co.uk',
  'pinterest.com.au',
  'pinterest.ca',
  'pinterest.de',
  'pinterest.fr',
  'pinterest.es',
  'pinterest.it',
  'pinterest.pt',
  'pinterest.ie',
  'pinterest.nz',
  'pinterest.jp',
  'pinterest.co.kr',
  'pinterest.com.mx',
  'pinterest.at',
  'pinterest.ch',
  'pinterest.se',
  'pinterest.dk',
  'pinterest.ph',
  'pinterest.cl',
];

// Google Maps hosts (Desktop accepted any host starting "google.").
const _googleDomains = [
  'google.com',
  'google.co.uk',
  'google.com.au',
  'google.ca',
  'google.de',
  'google.fr',
  'google.es',
  'google.it',
  'google.nl',
  'google.be',
  'google.ch',
  'google.at',
  'google.ie',
  'google.co.nz',
  'google.co.jp',
  'google.co.kr',
  'google.co.in',
  'google.com.br',
  'google.com.mx',
  'google.com.sg',
  'google.com.hk',
  'google.com.tw',
  'google.co.za',
  'google.se',
  'google.no',
  'google.dk',
  'google.fi',
  'google.pl',
  'google.pt',
];

List<String> _segments(Uri uri) =>
    uri.pathSegments.where((segment) => segment.isNotEmpty).toList();

/// Rust-only plan code validated to 0..max before any side effect;
/// decline, out-of-range, or a native failure throws [_IemPlanError] (fail-loud).
final class _IemPlanError extends StateError {
  _IemPlanError(super.message);
}

int _iemPlan(Object Function() call, int max) {
  final int code;
  try {
    final v = call();
    code = v is int ? v : (v as dynamic).toInt() as int;
  } on _IemPlanError {
    rethrow;
  } catch (e) {
    throw _IemPlanError('inline_embeds plan native failure: $e');
  }
  if (code < 0 || code > max) {
    throw _IemPlanError(
      'inline_embeds plan decline/out-of-range: $code (max $max)',
    );
  }
  return code;
}

/// Resolves a link to a provider embed, or null. Pure and synchronous.
///
/// Classification runs in the Rust port (`rust/src/api/embeds.rs`, same
/// provider rules); an empty reply means the URL shape is not claimed
/// identical to Dart's [Uri] parsing, and a native classification failure
/// falls back to the Dart original below. The private plan error
/// deliberately propagates instead: a plan decline or native plan failure
/// is a fail-loud canary, and the Dart original is itself plan-gated, not
/// a plan-free fallback.
EmbedDescriptor? detectEmbed(String? raw) {
  if (raw == null) return null;
  try {
    final reply = rust_embeds.detectEmbed(raw: raw);
    final replyNullWord = reply == 'null';
    final replyEmpty = !replyNullWord && reply.isEmpty;
    Object? decoded;
    Map? decodedMap;
    EmbedProvider? provider;
    Uri? uri;
    var decodedIsMap = false;
    var providerKnown = false;
    var uriOk = false;
    if (!replyNullWord && !replyEmpty) {
      decoded = jsonDecode(reply);
      decodedIsMap = decoded is Map;
      if (decodedIsMap) {
        decodedMap = decoded;
        provider = EmbedProvider.withId(decoded['provider'] as String);
        providerKnown = provider != null;
        if (providerKnown) {
          uri = _webUri(raw);
          uriOk = uri != null;
        }
      }
    }
    final plan = _iemPlan(
      () => rust_iem.iemDetectReplyRoute(
        replyNullWord: replyNullWord,
        replyEmpty: replyEmpty,
        decodedIsMap: decodedIsMap,
        providerKnown: providerKnown,
        uriOk: uriOk,
      ),
      2,
    );
    if (plan == 0) return null;
    if (plan == 1) {
      return EmbedDescriptor._(
        provider: provider!,
        id: decodedMap!['id'],
        source: uri!,
        detail: decodedMap['detail'],
      );
    }
  } on _IemPlanError {
    rethrow;
  } catch (_) {
    // Native embed classification unavailable: Dart original decides.
  }
  return _detectEmbedDart(raw);
}

EmbedDescriptor? _detectEmbedDart(String? raw) {
  if (raw == null) return null;
  final uri = _webUri(raw);
  if (uri == null) return null;
  var host = uri.host.toLowerCase();
  if (host.endsWith('.')) host = host.substring(0, host.length - 1);
  final segments = _segments(uri);
  EmbedDescriptor make(EmbedProvider provider, String detail) =>
      EmbedDescriptor._(
        provider: provider,
        id: '${provider.id}:$detail',
        source: uri,
        detail: detail,
      );

  // YouTube.
  if (hostIs(host, 'youtu.be') ||
      hostIs(host, 'youtube.com') ||
      hostIs(host, 'youtube-nocookie.com')) {
    final isYoutuBe = hostIs(host, 'youtu.be');
    final firstWatch = !isYoutuBe && segments.firstOrNull == 'watch';
    final firstInEmbedSet =
        !isYoutuBe &&
        !firstWatch &&
        segments.length > 1 &&
        const {'embed', 'shorts', 'live', 'v'}.contains(segments.first);
    final source = _iemPlan(
      () => rust_iem.iemYoutubeIdSource(
        isYoutuBe: isYoutuBe,
        firstWatch: firstWatch,
        segLen: segments.length,
        firstInEmbedSet: firstInEmbedSet,
      ),
      2,
    );
    // Code 0 is the first segment only for youtu.be; an unmatched
    // youtube host keeps the original empty id.
    final id = source == 1
        ? uri.queryParameters['v'] ?? ''
        : source == 2
        ? segments[1]
        : isYoutuBe
        ? segments.firstOrNull ?? ''
        : '';
    return _youtubeId.hasMatch(id) ? make(EmbedProvider.youtube, id) : null;
  }
  // Vimeo: the clip is the last all-digits segment.
  if (hostIs(host, 'vimeo.com')) {
    final id = segments.reversed.where(_digits.hasMatch).firstOrNull;
    return id == null ? null : make(EmbedProvider.vimeo, id);
  }
  if (hostIs(host, 'instagram.com')) {
    final type = segments.length >= 2
        ? (segments[0] == 'reels' ? 'reel' : segments[0])
        : '';
    final typeKnown =
        segments.length >= 2 && const {'p', 'reel', 'tv'}.contains(type);
    final slugOk = typeKnown && _slug.hasMatch(segments[1]);
    final plan = _iemPlan(
      () => rust_iem.iemInstagramGate(
        segLen: segments.length,
        typeKnown: typeKnown,
        slugOk: slugOk,
      ),
      1,
    );
    if (plan == 0) return null;
    return make(EmbedProvider.instagram, '$type/${segments[1]}');
  }
  if (_pinterestDomains.any((domain) => hostIs(host, domain))) {
    final firstPin = segments.length >= 2 && segments[0] == 'pin';
    final digitsOk = firstPin && _digits.hasMatch(segments[1]);
    final plan = _iemPlan(
      () => rust_iem.iemPinGate(
        segLen: segments.length,
        firstPin: firstPin,
        digitsOk: digitsOk,
      ),
      1,
    );
    if (plan == 0) return null;
    return make(EmbedProvider.pinterest, segments[1]);
  }
  if (hostIs(host, 'tiktok.com')) {
    final at = segments.indexOf('video');
    final idPresent = at >= 0 && at + 1 < segments.length;
    final id = idPresent ? segments[at + 1] : '';
    final digitsOk = idPresent && _digits.hasMatch(id);
    final plan = _iemPlan(
      () => rust_iem.iemIndexedIdGate(
        at: at,
        segLen: segments.length,
        digitsOk: digitsOk,
      ),
      1,
    );
    return plan == 1 ? make(EmbedProvider.tiktok, id) : null;
  }
  if (hostIs(host, 'twitter.com') || hostIs(host, 'x.com')) {
    final at = segments.indexOf('status');
    final idPresent = at >= 0 && at + 1 < segments.length;
    final id = idPresent ? segments[at + 1] : '';
    final digitsOk = idPresent && _digits.hasMatch(id);
    final plan = _iemPlan(
      () => rust_iem.iemIndexedIdGate(
        at: at,
        segLen: segments.length,
        digitsOk: digitsOk,
      ),
      1,
    );
    return plan == 1 ? make(EmbedProvider.twitter, id) : null;
  }
  if (host == 'open.spotify.com') {
    final start = segments.firstOrNull?.startsWith('intl-') == true ? 1 : 0;
    final typeKnown =
        segments.length >= start + 2 && _spotifyTypes.contains(segments[start]);
    final idOk = typeKnown && _spotifyId.hasMatch(segments[start + 1]);
    final plan = _iemPlan(
      () => rust_iem.iemSpotifyGate(
        start: start,
        segLen: segments.length,
        typeKnown: typeKnown,
        idOk: idOk,
      ),
      1,
    );
    if (plan == 0) return null;
    return make(
      EmbedProvider.spotify,
      '${segments[start]}/${segments[start + 1]}',
    );
  }
  if (_googleDomains.any((domain) => hostIs(host, domain))) {
    if (!host.startsWith('maps.') && !uri.path.startsWith('/maps')) {
      return null;
    }
    final path = uri.path.length > 1024 ? '' : uri.path;
    final coords = _latLng.firstMatch(path);
    final query = uri.queryParameters['q'] ?? uri.queryParameters['query'];
    final at = segments.indexOf('place');
    final place = at >= 0 && at + 1 < segments.length
        ? segments[at + 1].split('@').first.replaceAll('+', ' ')
        : '';
    final detail = coords != null
        ? '${coords[1]},${coords[2]}'
        : (query != null && query.trim().isNotEmpty)
        ? query.trim()
        : place.trim();
    final coordsFound = coords != null;
    final queryNonempty =
        !coordsFound && query != null && query.trim().isNotEmpty;
    final placeNonempty =
        !coordsFound && !queryNonempty && place.trim().isNotEmpty;
    final plan = _iemPlan(
      () => rust_iem.iemGoogleDetail(
        coordsFound: coordsFound,
        queryNonempty: queryNonempty,
        placeNonempty: placeNonempty,
        detailLen: detail.length,
      ),
      3,
    );
    if (plan == 3) return null;
    return make(EmbedProvider.googleMaps, detail);
  }
  if (hostIs(host, 'openstreetmap.org')) {
    final match = uri.fragment.length > 256
        ? null
        : _osmMap.firstMatch(uri.fragment);
    final matchFound = uri.fragment.length <= 256 && match != null;
    final plan = _iemPlan(
      () => rust_iem.iemOsmGate(
        fragmentLen: uri.fragment.length,
        matchFound: matchFound,
      ),
      1,
    );
    if (plan == 0) return null;
    return make(EmbedProvider.openStreetMap, '${match![2]},${match[3]}');
  }
  return null;
}

// ------------------------------------------------- bare links in Markdown --

/// Desktop turns only bare autolinks into embeds; a labelled link such as
/// `[watch](https://youtu.be/…)` stays a link. At most [max] per block.
List<EmbedDescriptor> bareProviderLinks(String markdown, {int max = 3}) {
  final lenOk = markdown.isNotEmpty && markdown.length <= _maxScannedMarkdown;
  // Remove + reinsert is the original LRU touch; the plan validates the
  // route afterwards and the fallback reads these locals, never repeating it.
  final cached = lenOk ? _bareLinks.remove(markdown) : null;
  final cachedFound = lenOk && cached != null;
  if (cachedFound) _bareLinks[markdown] = cached;
  // Cheap pre-check: no provider host in the text, nothing to parse.
  final hintsFound =
      lenOk &&
      !cachedFound &&
      _providerHints.any(markdown.toLowerCase().contains);
  final scan = _iemPlan(
    () => rust_iem.iemBareScanGate(
      markdownLen: markdown.length,
      cachedFound: cachedFound,
      hintsFound: hintsFound,
    ),
    3,
  );
  if (scan == 0) return const [];
  if (scan == 1) return cached!.take(max).toList();
  final found = <EmbedDescriptor>[];
  final seen = <String>{};
  void visit(md.Node node) {
    final element = node is md.Element ? node : null;
    final isElement = element != null;
    final active = found.length < 8 && isElement;
    final tagA = active && element.tag == 'a';
    final href = tagA ? element.attributes['href'] : null;
    final hrefNonnull = tagA && href != null;
    final text = tagA ? element.textContent.trim() : '';
    final textMatches =
        hrefNonnull &&
        (text == href || 'http://$text' == href || 'https://$text' == href);
    final embed = textMatches ? detectEmbed(href) : null;
    final embedFound = textMatches && embed != null;
    final tagCodePre =
        active && !tagA && (element.tag == 'code' || element.tag == 'pre');
    final plan = _iemPlan(
      () => rust_iem.iemBareVisit(
        foundLen: found.length,
        isElement: isElement,
        tagA: tagA,
        hrefNonnull: hrefNonnull,
        textMatches: textMatches,
        embedFound: embedFound,
        tagCodePre: tagCodePre,
      ),
      4,
    );
    if (plan == 2) {
      if (seen.add(embed!.id)) found.add(embed);
      return;
    }
    if (plan == 4) {
      for (final child in element!.children ?? const <md.Node>[]) {
        visit(child);
      }
    }
  }

  if (scan == 2) {
    final nodes = md.Document(
      extensionSet: md.ExtensionSet.gitHubFlavored,
      encodeHtml: false,
    ).parse(markdown);
    for (final node in nodes) {
      visit(node);
    }
  }
  final result = List<EmbedDescriptor>.unmodifiable(found);
  _bareLinks[markdown] = result;
  if (_bareLinks.length > 128) _bareLinks.remove(_bareLinks.keys.first);
  return result.take(max).toList();
}

const _maxScannedMarkdown = 64 * 1024;
final _bareLinks = <String, List<EmbedDescriptor>>{};
const _providerHints = [
  'youtu',
  'vimeo',
  'instagram',
  'pinterest',
  'tiktok',
  'twitter',
  'x.com',
  'spotify',
  'google',
  'openstreetmap',
];

// --------------------------------------------------------------- network --

const _imageMaxBytes = 8 * 1024 * 1024;
const _thumbnailMaxBytes = 2 * 1024 * 1024;
const _oembedMaxBytes = 64 * 1024;
const _maxDecodedEdge = 2048;

/// One https GET with no cookies, at most [maxBytes], following up to three
/// redirects only to https URLs [allowed] accepts (the first request is
/// checked too). A fourth redirect is refused. Every request goes through
/// dart:io's [HttpClient], so [HttpOverrides] sees it.
@visibleForTesting
Future<Uint8List> fetchCappedHttps(
  Uri uri, {
  required int maxBytes,
  required bool Function(Uri uri) allowed,
  String? accept,
}) async {
  final client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 10)
    ..idleTimeout = const Duration(seconds: 5)
    ..findProxy = ((_) => 'DIRECT')
    ..connectionFactory = pinnedPublicConnectionFactory
    ..autoUncompress = true;
  try {
    var target = uri;
    for (var hop = 0; ; hop++) {
      final schemeHttps = target.scheme == 'https';
      final hostEmpty = target.host.isEmpty;
      final userinfoNonempty = target.userInfo.isNotEmpty;
      final allowedOk =
          schemeHttps &&
          !hostEmpty &&
          !userinfoNonempty &&
          !isPrivateHost(target.host) &&
          allowed(target);
      final targetPlan = _iemPlan(
        () => rust_iem.iemFetchTargetGate(
          schemeHttps: schemeHttps,
          hostEmpty: hostEmpty,
          userinfoNonempty: userinfoNonempty,
          allowedOk: allowedOk,
        ),
        1,
      );
      if (targetPlan == 0) {
        throw StateError('Embed request not allowed.');
      }
      final request = await client.getUrl(target);
      request.followRedirects = false;
      request.persistentConnection = false;
      if (accept != null) request.headers.set(HttpHeaders.acceptHeader, accept);
      final response = await request.close().timeout(
        const Duration(seconds: 20),
      );
      final status = response.statusCode;
      final isRedirect = status >= 300 && status < 400;
      String? location;
      if (isRedirect) {
        location = response.headers.value(HttpHeaders.locationHeader);
        await response.drain<void>().catchError((_) {});
      } else if (status != HttpStatus.ok) {
        await response.drain<void>().catchError((_) {});
      }
      final hasLocation = isRedirect && location != null;
      final statusPlan = _iemPlan(
        () => rust_iem.iemFetchStatus(
          status: status,
          hasLocation: hasLocation,
          hop: hop,
          contentLength: status == HttpStatus.ok ? response.contentLength : -1,
          maxBytes: maxBytes,
        ),
        4,
      );
      if (statusPlan == 0) {
        target = target.resolve(location!);
        continue;
      }
      if (statusPlan == 1) {
        throw StateError('Embed redirect refused.');
      }
      if (statusPlan == 2) {
        throw StateError('Embed request failed ($status).');
      }
      if (statusPlan == 3) {
        throw StateError('Embed response too large.');
      }
      return await _readCapped(
        response,
        maxBytes,
      ).timeout(const Duration(seconds: 20));
    }
  } finally {
    client.close(force: true);
  }
}

/// The body, refused as soon as it passes [maxBytes] whatever the declared
/// length said.
Future<Uint8List> _readCapped(Stream<List<int>> body, int maxBytes) async {
  final bytes = BytesBuilder(copy: false);
  await for (final chunk in body) {
    bytes.add(chunk);
    if (bytes.length > maxBytes) {
      throw StateError('Embed response too large.');
    }
  }
  return bytes.takeBytes();
}

/// A remote https image, downloaded with a byte cap and decoded no larger
/// than [maxEdge] pixels on its longer side. Redirects stay on [uri]'s host
/// unless [allowed] says otherwise.
@immutable
class CappedHttpsImage extends ImageProvider<CappedHttpsImage> {
  const CappedHttpsImage(
    this.uri, {
    this.maxBytes = _imageMaxBytes,
    this.maxEdge = _maxDecodedEdge,
    this.allowed,
  });

  final Uri uri;
  final int maxBytes;
  final int maxEdge;

  /// Where a request may go: a provider thumbnail's CDN, or the hosts the
  /// reader allows for a Markdown image. Only [uri]'s own host otherwise.
  final bool Function(Uri uri)? allowed;

  @override
  Future<CappedHttpsImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture<CappedHttpsImage>(this);

  @override
  ImageStreamCompleter loadImage(
    CappedHttpsImage key,
    ImageDecoderCallback decode,
  ) => MultiFrameImageStreamCompleter(
    codec: key._load(),
    scale: 1,
    debugLabel: key.uri.toString(),
  );

  Future<ui.Codec> _load() async {
    final bytes = await fetchCappedHttps(
      uri,
      maxBytes: maxBytes,
      allowed: allowed ?? (target) => target.host == uri.host,
      accept: 'image/*',
    );
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    try {
      final descriptor = await ui.ImageDescriptor.encoded(buffer);
      final width = descriptor.width;
      final height = descriptor.height;
      final dimsPlan = _iemPlan(
        () => rust_iem.iemImageDims(width: width, height: height),
        1,
      );
      if (dimsPlan == 0) {
        descriptor.dispose();
        throw StateError('Embed image too large.');
      }
      final scale = math.min(1.0, maxEdge / math.max(width, height));
      return descriptor.instantiateCodec(
        targetWidth: math.max(1, (width * scale).round()),
        targetHeight: math.max(1, (height * scale).round()),
      );
    } finally {
      buffer.dispose();
    }
  }

  @override
  bool operator ==(Object other) =>
      other is CappedHttpsImage &&
      other.uri == uri &&
      other.maxBytes == maxBytes &&
      other.maxEdge == maxEdge;

  @override
  int get hashCode => Object.hash(uri, maxBytes, maxEdge);
}

/// What a provider says about one of its links.
@immutable
final class EmbedPreview {
  const EmbedPreview({this.title, this.byline, this.thumbnail});

  final String? title;
  final String? byline;
  final Uri? thumbnail;
}

final class _Endpoint {
  const _Endpoint(this.host, this.path, this.query, this.thumbnailDomains);

  final String host;
  final String path;
  final Map<String, String> Function(String detail) query;

  Uri oembed(EmbedDescriptor embed) => Uri(
    scheme: 'https',
    host: host,
    path: path,
    queryParameters: query(embed.detail ?? ''),
  );

  /// Where an oEmbed `thumbnail_url` may point. Anything else is dropped.
  final List<String> thumbnailDomains;
}

// Documented oEmbed endpoints (YouTube, Vimeo, X, TikTok and Spotify each
// publish one). The canonical link is rebuilt from the parsed id, so the
// reply's own URL text never reaches the provider.
final _endpoints = <EmbedProvider, _Endpoint>{
  EmbedProvider.youtube: _Endpoint(
    'www.youtube.com',
    '/oembed',
    (id) => {'format': 'json', 'url': 'https://www.youtube.com/watch?v=$id'},
    const ['ytimg.com'],
  ),
  EmbedProvider.vimeo: _Endpoint(
    'vimeo.com',
    '/api/oembed.json',
    (id) => {'url': 'https://vimeo.com/$id'},
    const ['vimeocdn.com'],
  ),
  EmbedProvider.twitter: _Endpoint(
    'publish.twitter.com',
    '/oembed',
    (id) => {
      'url': 'https://twitter.com/i/status/$id',
      'omit_script': '1',
      'dnt': 'true',
    },
    const [],
  ),
  EmbedProvider.tiktok: _Endpoint(
    'www.tiktok.com',
    '/oembed',
    (id) => {'url': 'https://www.tiktok.com/video/$id'},
    const ['tiktokcdn.com', 'tiktokcdn-us.com', 'tiktokcdn-eu.com'],
  ),
  EmbedProvider.spotify: _Endpoint(
    'open.spotify.com',
    '/oembed',
    (id) => {'url': 'https://open.spotify.com/$id'},
    const ['scdn.co', 'spotifycdn.com'],
  ),
};

/// Every host a provider preview may contact: its oEmbed host and its
/// thumbnail CDN, over https.
bool embedRequestAllowed(EmbedProvider provider, Uri uri) {
  final endpoint = _endpoints[provider];
  final hasEndpoint = endpoint != null;
  final schemeHttps = hasEndpoint && uri.scheme == 'https';
  final host = schemeHttps ? uri.host.toLowerCase() : '';
  final hostEqEndpoint = hasEndpoint && schemeHttps && host == endpoint.host;
  final thumbnailDomainMatch =
      hasEndpoint &&
      schemeHttps &&
      !hostEqEndpoint &&
      endpoint.thumbnailDomains.any((domain) => hostIs(host, domain));
  final plan = _iemPlan(
    () => rust_iem.iemRequestAllowed(
      hasEndpoint: hasEndpoint,
      schemeHttps: schemeHttps,
      hostEqEndpoint: hostEqEndpoint,
      thumbnailDomainMatch: thumbnailDomainMatch,
    ),
    1,
  );
  return plan == 1;
}

/// Previews already fetched, most recent last, and fetches in flight. A
/// result is kept as a value, not a future, so a later visit (or a widget
/// in another zone) never waits on a completed fetch's callbacks.
final _previews = <String, EmbedPreview>{};
final _inFlight = <String, Future<EmbedPreview>>{};

/// The preview fetched earlier for [embed], if any.
EmbedPreview? cachedEmbedPreview(EmbedDescriptor embed) {
  final done = _previews.remove(embed.id);
  if (done != null) _previews[embed.id] = done;
  return done;
}

/// The provider's title and thumbnail for [embed], fetched once per link.
/// A failure is not remembered: it may be transient.
Future<EmbedPreview> loadEmbedPreview(EmbedDescriptor embed) {
  final done = cachedEmbedPreview(embed);
  final hasDone = done != null;
  final hasInflight = !hasDone && _inFlight.containsKey(embed.id);
  final plan = _iemPlan(
    () => rust_iem.iemPreviewRoute(hasDone: hasDone, hasInflight: hasInflight),
    2,
  );
  if (plan == 0) return Future<EmbedPreview>.value(done);
  if (plan == 1) return _inFlight[embed.id]!;
  return _inFlight[embed.id] = _fetchPreview(embed)
      .then((preview) {
        _previews[embed.id] = preview;
        if (_previews.length > 64) _previews.remove(_previews.keys.first);
        return preview;
      })
      .whenComplete(() {
        _inFlight.remove(embed.id);
      });
}

@visibleForTesting
void debugResetEmbedPreviews() {
  _previews.clear();
  _inFlight.clear();
  _bareLinks.clear();
}

Future<EmbedPreview> _fetchPreview(EmbedDescriptor embed) async {
  final endpoint = _endpoints[embed.provider];
  final hasEndpoint = endpoint != null;
  final providerTwitter =
      hasEndpoint && embed.provider == EmbedProvider.twitter;
  final providerYoutube =
      hasEndpoint && embed.provider == EmbedProvider.youtube;
  if (!hasEndpoint) {
    _iemPlan(
      () => rust_iem.iemFetchPreview(
        hasEndpoint: false,
        providerTwitter: false,
        providerYoutube: false,
        thumbIsString: false,
        thumbUriOk: false,
        thumbAllowed: false,
      ),
      7,
    );
    return EmbedPreview(title: embed.detail);
  }
  final bytes = await fetchCappedHttps(
    endpoint.oembed(embed),
    maxBytes: _oembedMaxBytes,
    allowed: (uri) => embedRequestAllowed(embed.provider, uri),
    accept: 'application/json',
  );
  final json = jsonDecode(utf8.decode(bytes, allowMalformed: true));
  if (json is! Map) throw const FormatException('oEmbed is not an object.');
  String? text(Object? value) {
    if (value is! String) return null;
    final trimmed = value.trim();
    if (trimmed.isEmpty) return null;
    return trimmed.length > 200 ? '${trimmed.substring(0, 199)}…' : trimmed;
  }

  var title = text(json['title']);
  final thumbIsString = !providerYoutube && json['thumbnail_url'] is String;
  Uri? thumbUri;
  if (thumbIsString) {
    thumbUri = _webUri(json['thumbnail_url'] as String);
  }
  final thumbUriOk = thumbIsString && thumbUri != null;
  final thumbAllowed =
      thumbUriOk && embedRequestAllowed(embed.provider, thumbUri);
  final mask = _iemPlan(
    () => rust_iem.iemFetchPreview(
      hasEndpoint: true,
      providerTwitter: providerTwitter,
      providerYoutube: providerYoutube,
      thumbIsString: thumbIsString,
      thumbUriOk: thumbUriOk,
      thumbAllowed: thumbAllowed,
    ),
    7,
  );
  if (mask & 1 != 0) {
    title = text(_postText(json['html']));
  }
  Uri? thumbnail;
  if (mask & 2 != 0) {
    // YouTube's documented still for every public video.
    thumbnail = Uri.parse(
      'https://i.ytimg.com/vi/${embed.detail}/hqdefault.jpg',
    );
  } else if (mask & 4 != 0) {
    thumbnail = thumbUri;
  }
  return EmbedPreview(
    title: title,
    byline: text(json['author_name']),
    thumbnail: thumbnail,
  );
}

/// The words of a post from X's oEmbed blockquote: the first paragraph with
/// its tags removed. A single bounded pass, no regular expressions.
String? _postText(Object? html) {
  if (html is! String || html.length > _oembedMaxBytes) return null;
  final start = html.indexOf('<p');
  if (start < 0) return null;
  final open = html.indexOf('>', start);
  final end = html.indexOf('</p>', open < 0 ? start : open);
  if (open < 0 || end < 0) return null;
  final out = StringBuffer();
  var inTag = false;
  for (var i = open + 1; i < end; i++) {
    final ch = html[i];
    if (ch == '<') {
      inTag = true;
    } else if (ch == '>') {
      inTag = false;
    } else if (!inTag) {
      out.write(ch);
    }
  }
  return out
      .toString()
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&nbsp;', ' ');
}

// --------------------------------------------------------------- widgets --

Future<void> _open(Uri uri) async {
  try {
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  } on _IemPlanError {
    rethrow;
  } catch (_) {
    // No browser or a refused intent: nothing else to do from a preview.
  }
}

/// The reading controls' embed choice. Without a reading scope (a bare
/// widget test or preview) nothing is fetched.
InlineEmbedMode _modeOf(ReadingControls? reading) =>
    reading?.embedMode ?? InlineEmbedMode.off;

/// The layout's link ink on its own surfaces: NextGen's `accentText` (its
/// `colorScheme.primary` is the accent fill, which is not a text colour)
/// and Classic's accent, as their Markdown links use.
Color embedLinkColor(BuildContext context) {
  final theme = Theme.of(context);
  return theme.extension<NgColors>()?.accentText ??
      theme.extension<HermesTokens>()?.accent ??
      theme.colorScheme.primary;
}

/// A Markdown image. Off: a link to the image. Ask: a placeholder naming
/// the host until Load or Always allow. Always (or allowed): the image.
/// Only https is ever downloaded; anything else stays [blocked].
///
/// [linkColor] is the surrounding prose's link colour (a user bubble's
/// differs from the page's); the links drawn in the reply use it.
Widget inlineImageEmbed(
  BuildContext context, {
  required String? uri,
  required String? alt,
  required Widget blocked,
  Color? linkColor,
}) {
  final parsed = uri == null ? null : _webUri(uri);
  if (parsed == null) return blocked;
  final label = (alt == null || alt.trim().isEmpty) ? null : alt.trim();
  return _ImageEmbed(uri: parsed, alt: label, linkColor: linkColor);
}

class _ImageEmbed extends StatelessWidget {
  const _ImageEmbed({required this.uri, required this.alt, this.linkColor});

  final Uri uri;
  final String? alt;
  final Color? linkColor;

  @override
  Widget build(BuildContext context) {
    final reading = ReadingControls.maybeOf(context);
    final host = uri.host;
    final link = _EmbedLink(
      uri: uri,
      label: alt ?? uri.toString(),
      color: linkColor,
    );
    // Plain http is never fetched; neither is anything in Off.
    if (uri.scheme != 'https' || _modeOf(reading) == InlineEmbedMode.off) {
      return link;
    }
    return EmbedGate(
      key: ValueKey('embed-image-$uri'),
      service: imageEmbedService(host),
      serviceLabel: host,
      host: host,
      caption: alt,
      openUri: uri,
      linkColor: linkColor,
      loaded: (context) =>
          _RemoteImage(uri: uri, alt: alt, linkColor: linkColor),
    );
  }
}

/// A tappable link for an embed that is not shown inline, in [color] or
/// else the layout's link colour. One semantics node (container +
/// link + label + onTap); the visual text is excluded so it is never
/// announced twice. The tap target is always at least 48x48dp —
/// width included, so a standalone one-character alt is still a full
/// target — standalone or inside the consent placeholder.
class _EmbedLink extends StatelessWidget {
  const _EmbedLink({required this.uri, required this.label, this.color});

  final Uri uri;
  final String label;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final ink = color ?? embedLinkColor(context);
    final text = Text(
      label,
      style: TextStyle(
        color: ink,
        decoration: TextDecoration.underline,
        decorationColor: ink,
      ),
    );
    return Semantics(
      container: true,
      link: true,
      label: label,
      onTap: () => _open(uri),
      child: ExcludeSemantics(
        child: InkWell(
          key: ValueKey('embed-link-$uri'),
          onTap: () => _open(uri),
          // The hit area itself is 48x48dp, not just the semantics
          // rect — also inside the consent placeholder (where the
          // Expanded host link already exceeds the minimum width).
          child: Container(
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            alignment: AlignmentDirectional.centerStart,
            child: text,
          ),
        ),
      ),
    );
  }
}

class _RemoteImage extends StatefulWidget {
  const _RemoteImage({required this.uri, required this.alt, this.linkColor});

  final Uri uri;
  final String? alt;
  final Color? linkColor;

  @override
  State<_RemoteImage> createState() => _RemoteImageState();
}

class _RemoteImageState extends State<_RemoteImage> {
  var _failed = false;

  @override
  void didUpdateWidget(_RemoteImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.uri != widget.uri) _failed = false;
  }

  @override
  Widget build(BuildContext context) {
    final l = context.sharedL10n;
    final uri = widget.uri;
    // The reader chose this host (Load, Always allow, or Always). A redirect
    // may stay on it or go to a host that is itself allowed, never to an
    // unknown one: Always allow for one image host is not consent to the
    // tracker it forwards to.
    final reading = ReadingControls.maybeOf(context);
    final always = _modeOf(reading) == InlineEmbedMode.always;
    final allowedHosts = {...?reading?.allowedEmbeds};
    bool follows(Uri target) =>
        target.host == uri.host ||
        always ||
        allowedHosts.contains(imageEmbedService(target.host));
    final ink = widget.linkColor ?? embedLinkColor(context);
    // One semantics node for the whole image link (container + link +
    // label + onTap), including the error state: the failed label
    // replaces the alt text on the same node instead of adding a
    // second link node from the error builder. Everything visual is
    // excluded so nothing is announced twice.
    return Semantics(
      container: true,
      link: true,
      label: _failed
          ? l.appearance_embed_image_failed(uri.host)
          : widget.alt ?? l.appearance_embed_image_link(uri.host),
      onTap: () => _open(uri),
      child: ExcludeSemantics(
        child: GestureDetector(
          onTap: () => _open(uri),
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minWidth: 48,
              minHeight: 48,
              maxHeight: 320,
            ),
            child: Image(
              key: ValueKey('embed-remote-image-$uri'),
              image: CappedHttpsImage(uri, allowed: follows),
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              gaplessPlayback: true,
              frameBuilder: (context, child, frame, sync) =>
                  frame == null && !sync
                  ? _EmbedNote(text: l.appearance_embed_loading)
                  : child,
              errorBuilder: (context, _, _) {
                if (!_failed) {
                  // Relabel the single node after this frame; the
                  // visual fallback is plain text, not a second link.
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted && !_failed) {
                      setState(() => _failed = true);
                    }
                  });
                }
                return Align(
                  // Same key the old error link carried, so finders and
                  // styling checks still locate the fallback; it is
                  // plain excluded text under the one semantics node.
                  key: ValueKey('embed-link-$uri'),
                  alignment: AlignmentDirectional.centerStart,
                  widthFactor: 1,
                  child: Text(
                    l.appearance_embed_image_failed(uri.host),
                    style: TextStyle(
                      color: ink,
                      decoration: TextDecoration.underline,
                      decorationColor: ink,
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _EmbedNote extends StatelessWidget {
  const _EmbedNote({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Text(
      text,
      style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
    ),
  );
}

/// Previews for the reply's bare provider links, under its text. Off keeps
/// only the links (still tappable in the text above). Streaming text shows
/// none: a half-written link could name the wrong video.
Widget withProviderEmbeds(
  BuildContext context,
  String markdown,
  Widget body, {
  required bool complete,
}) {
  final reading = ReadingControls.maybeOf(context);
  if (!complete || _modeOf(reading) == InlineEmbedMode.off) return body;
  final embeds = bareProviderLinks(markdown);
  if (embeds.isEmpty) return body;
  return Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: [
      body,
      for (final embed in embeds)
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: _ProviderEmbed(embed: embed),
        ),
    ],
  );
}

/// One provider preview behind the reader's consent.
class _ProviderEmbed extends StatelessWidget {
  _ProviderEmbed({required this.embed}) : super(key: ValueKey(embed.id));

  final EmbedDescriptor embed;

  @override
  Widget build(BuildContext context) {
    final card = _ProviderCard(embed: embed);
    if (!embed.provider.fetches) return card;
    return EmbedGate(
      service: embed.provider.id,
      serviceLabel: embed.provider.label,
      host: embed.host,
      openUri: embed.source,
      loaded: (_) => card,
    );
  }
}

/// The consent step: nothing inside [loaded] is built, so nothing is
/// fetched, until the mode, a saved allowance or "Load" permits it.
class EmbedGate extends StatefulWidget {
  const EmbedGate({
    super.key,
    required this.service,
    required this.serviceLabel,
    required this.host,
    required this.openUri,
    required this.loaded,
    this.caption,
    this.linkColor,
  });

  final String service;
  final String serviceLabel;
  final String host;
  final Uri openUri;
  final String? caption;
  final WidgetBuilder loaded;

  /// The surrounding prose's link colour, for Off's link. The placeholder
  /// draws on its own surface, in the layout's link colour.
  final Color? linkColor;

  @override
  State<EmbedGate> createState() => _EmbedGateState();
}

class _EmbedGateState extends State<EmbedGate> {
  var _once = false;

  @override
  Widget build(BuildContext context) {
    final reading = ReadingControls.maybeOf(context);
    final mode = _modeOf(reading);
    final modeCode = mode.index;
    final once = modeCode == 0 && _once;
    final savedAllowed =
        modeCode == 0 &&
        !once &&
        (reading?.allowedEmbeds.contains(widget.service) ?? false);
    final hasReading = reading != null;
    final placeholder = modeCode == 0 && !once && !savedAllowed;
    var serviceKeyOk = false;
    if (placeholder && hasReading) {
      try {
        serviceKeyOk = ReadingControls.isEmbedServiceKey(widget.service);
      } on ReadingControlsPlanError {
        serviceKeyOk = false;
      }
    }
    final gatePlan = _iemPlan(
      () => rust_iem.iemGateRoute(
        modeCode: modeCode,
        once: once,
        savedAllowed: savedAllowed,
        hasReading: hasReading,
        serviceKeyOk: serviceKeyOk,
      ),
      3,
    );
    if (gatePlan == 0) {
      return _EmbedLink(
        uri: widget.openUri,
        label: widget.caption ?? widget.openUri.toString(),
        color: widget.linkColor,
      );
    }
    if (gatePlan == 1) return widget.loaded(context);
    final l = context.sharedL10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      key: ValueKey('embed-placeholder-${widget.service}'),
      margin: const EdgeInsets.symmetric(vertical: 6),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(Icons.public, size: 16, color: scheme.onSurfaceVariant),
              const SizedBox(width: 6),
              Expanded(
                child: _EmbedLink(uri: widget.openUri, label: widget.host),
              ),
            ],
          ),
          if (widget.caption case final caption?)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                caption,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall,
              ),
            ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              Semantics(
                container: true,
                button: true,
                enabled: true,
                label:
                    '${l.appearance_embed_load} · ${widget.serviceLabel} '
                    '· ${widget.host}',
                onTap: () => setState(() => _once = true),
                child: ExcludeSemantics(
                  child: FilledButton.tonalIcon(
                    key: ValueKey('embed-load-${widget.service}'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(48, 48),
                    ),
                    onPressed: () => setState(() => _once = true),
                    icon: const Icon(Icons.play_arrow, size: 18),
                    label: Text(l.appearance_embed_load),
                  ),
                ),
              ),
              if (gatePlan == 3)
                Semantics(
                  container: true,
                  button: true,
                  enabled: true,
                  label:
                      '${l.appearance_embed_always_allow(widget.serviceLabel)} '
                      '· ${widget.host}',
                  onTap: () => unawaited(
                    reading!.allowEmbedService(widget.service).catchError((
                      Object e,
                    ) {
                      if (e is! ReadingControlsPlanError) throw e;
                    }),
                  ),
                  child: ExcludeSemantics(
                    child: OutlinedButton(
                      key: ValueKey('embed-allow-${widget.service}'),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(48, 48),
                      ),
                      onPressed: () => unawaited(
                        reading!.allowEmbedService(widget.service).catchError((
                          Object e,
                        ) {
                          if (e is! ReadingControlsPlanError) throw e;
                        }),
                      ),
                      child: Text(
                        l.appearance_embed_always_allow(widget.serviceLabel),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ProviderCard extends StatefulWidget {
  const _ProviderCard({required this.embed});

  final EmbedDescriptor embed;

  @override
  State<_ProviderCard> createState() => _ProviderCardState();
}

class _ProviderCardState extends State<_ProviderCard> {
  late Future<EmbedPreview> _preview = loadEmbedPreview(widget.embed);

  @override
  void didUpdateWidget(_ProviderCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.embed != widget.embed) {
      _preview = loadEmbedPreview(widget.embed);
    }
  }

  @override
  Widget build(BuildContext context) {
    final embed = widget.embed;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final l = context.sharedL10n;
    return FutureBuilder<EmbedPreview>(
      future: _preview,
      initialData: cachedEmbedPreview(embed),
      builder: (context, snapshot) {
        final preview = snapshot.data;
        final title = preview != null
            ? preview.title ?? embed.detail ?? embed.source.toString()
            : snapshot.hasError
            ? l.appearance_embed_preview_unavailable
            : l.appearance_embed_loading;
        final thumbnail = preview?.thumbnail;
        final provider = embed.provider;
        return Semantics(
          container: true,
          link: true,
          // Once the preview settles (title or honest failure), the
          // label change from "Loading…" is announced as a live
          // region instead of silently replacing the loading title.
          liveRegion: preview != null || snapshot.hasError,
          label: '${provider.label}: $title',
          onTap: () => _open(embed.source),
          child: ExcludeSemantics(
            child: Card(
              key: ValueKey('embed-card-${embed.id}'),
              margin: const EdgeInsets.symmetric(vertical: 6),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => _open(embed.source),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 480),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (thumbnail != null)
                        AspectRatio(
                          aspectRatio: provider == EmbedProvider.spotify
                              ? 1
                              : provider == EmbedProvider.tiktok
                              ? 3 / 4
                              : 16 / 9,
                          child: Image(
                            image: CappedHttpsImage(
                              thumbnail,
                              maxBytes: _thumbnailMaxBytes,
                              maxEdge: 960,
                              allowed: (uri) =>
                                  embedRequestAllowed(provider, uri),
                            ),
                            fit: BoxFit.cover,
                            errorBuilder: (context, _, _) =>
                                ColoredBox(color: scheme.surfaceContainerHigh),
                          ),
                        ),
                      Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleSmall,
                            ),
                            const SizedBox(height: 2),
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    [
                                      provider.label,
                                      ?preview?.byline,
                                      embed.host,
                                    ].join(' · '),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.bodySmall,
                                  ),
                                ),
                                Icon(
                                  Icons.open_in_new,
                                  size: 16,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
