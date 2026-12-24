import 'dart:io';
import 'tailnet_runtime.dart';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart' show IOClient;

import 'connection_manager.dart';
import 'desktop_gateway_client.dart';
import 'public_host_guard.dart';

/// In-memory budget for previews (images, PDFs, video) of chat deliveries
/// and Assets. Larger files go to disk instead; see [maxLargeAttachmentBytes].
const maxAttachmentDownloadBytes = 25 * 1024 * 1024;

/// Save/Share budget for a gateway file streamed to the phone's cache.
/// Stock Hermes' `/api/fs/download` has no size cap, so 1 GiB is ours.
const maxLargeAttachmentBytes = 1024 * 1024 * 1024;

/// A data source that can write a gateway file straight to disk.
abstract class RemoteFileStreamingSource {
  /// Streams [path] into [target]; returns the server's filename, or null
  /// when this source can't stream that path (e.g. an external URL).
  /// Public https URLs stream under the pinned redirect/private-host
  /// rules. [maxBytes] caps the stream (default
  /// [maxLargeAttachmentBytes] on every platform, iOS included: the
  /// native saver exports the cached file).
  Future<String?> downloadToFile(
    String path,
    File target, {
    void Function(int received, int? total)? onProgress,
    bool Function()? isCancelled,
    int? maxBytes,
  });
}

class RemoteDirectory {
  final String path;
  final String? branch;

  const RemoteDirectory({required this.path, this.branch});
}

/// Tier 13 (integrate27) cast fallback: non-string fields
/// take the absent default instead of throwing a TypeError.
String _remoteStr(Object? value, [String fallback = '']) =>
    value is String ? value : fallback;

class RemoteFileEntry {
  final String name;
  final String path;
  final bool isDirectory;

  const RemoteFileEntry({
    required this.name,
    required this.path,
    required this.isDirectory,
  });

  factory RemoteFileEntry.fromJson(Map<String, dynamic> json) =>
      RemoteFileEntry(
        name: _remoteStr(json['name']),
        path: _remoteStr(json['path']),
        isDirectory: json['isDirectory'] == true,
      );
}

class RemoteTextPreview {
  final String path;
  final String text;
  final String language;
  final String mimeType;
  final int byteSize;
  final bool binary;
  final bool truncated;

  const RemoteTextPreview({
    required this.path,
    required this.text,
    required this.language,
    required this.mimeType,
    required this.byteSize,
    required this.binary,
    required this.truncated,
  });

  factory RemoteTextPreview.fromJson(Map<String, dynamic> json) =>
      RemoteTextPreview(
        path: _remoteStr(json['path']),
        text: _remoteStr(json['text']),
        language: _remoteStr(json['language'], 'text'),
        mimeType: _remoteStr(json['mimeType'], 'text/plain'),
        // Non-finite / non-num byteSize falls back to 0
        // instead of throwing on cast or toInt().
        byteSize: json['byteSize'] is num && (json['byteSize'] as num).isFinite
            ? (json['byteSize'] as num).toInt()
            : 0,
        binary: json['binary'] == true,
        truncated: json['truncated'] == true,
      );
}

class RemoteFileDownload {
  final String filename;
  final Uint8List bytes;

  RemoteFileDownload({required this.filename, required List<int> bytes})
    : bytes = Uint8List.fromList(bytes);
}

abstract class RemoteFilesDataSource {
  Future<RemoteDirectory> defaultDirectory();
  Future<List<RemoteFileEntry>> listDirectory(String path);
  Future<RemoteTextPreview> readText(String path);
  Future<RemoteFileDownload> download(String path);
}

class RemoteFilesClient
    implements RemoteFilesDataSource, RemoteFileStreamingSource {
  final DashboardClient dashboard;
  final String? profile;
  final String? sessionId;
  final int? maxDownloadBytes;
  http.Client? _urlHttpClient;
  bool _closed = false;

  RemoteFilesClient({
    required this.dashboard,
    this.profile,
    this.sessionId,
    this.maxDownloadBytes,
    this._urlHttpClient,
  });

  factory RemoteFilesClient.fromConnection(
    SavedConnection connection, {
    String? sessionId,
    http.Client? httpClient,
    http.Client? urlHttpClient,
    int? maxDownloadBytes,
  }) {
    final baseUri = Uri.parse(
      DesktopGatewayClient.normalizedGatewayBaseUrl(connection),
    );
    return RemoteFilesClient(
      dashboard: DashboardClient(
        host: baseUri.host,
        port: baseUri.port,
        useHttps: baseUri.scheme == 'https',
        pathPrefix: baseUri.path == '/' ? '' : baseUri.path,
        proxied: connection.dashboardProxied,
        username: connection.dashboardUsername,
        password: connection.dashboardPassword,
        gatewayProfile: connection.gatewayProfile,
        clientCertificate: connection.clientCertificate,
        deploymentToken: connection.deploymentToken,
        customHeaders: connection.customHeaders,
        tlsClientFactory: TailnetRuntime.factoryForConnection(connection),
        httpClient: httpClient,
      ),
      profile: connection.gatewayProfile,
      sessionId: sessionId,
      maxDownloadBytes: maxDownloadBytes,
      urlHttpClient: urlHttpClient,
    );
  }

  Map<String, String> _scopedQuery(
    Map<String, String> parameters, {
    bool includeSession = false,
  }) => {
    ...parameters,
    if (profile?.isNotEmpty == true) 'profile': profile!,
    if (includeSession && sessionId?.isNotEmpty == true)
      'session_id': sessionId!,
  };

  @override
  Future<RemoteDirectory> defaultDirectory() async {
    final data = await dashboard.apiGet(
      'fs/default-cwd',
      queryParameters: _scopedQuery(const {}),
    );
    return RemoteDirectory(
      path: _remoteStr(data['cwd'], '/'),
      branch: data['branch'] is String ? data['branch'] as String : null,
    );
  }

  @override
  Future<List<RemoteFileEntry>> listDirectory(String path) async {
    final data = await dashboard.apiGet(
      'fs/list',
      queryParameters: _scopedQuery({'path': path}),
    );
    final error = data['error'] is String ? data['error'] as String : null;
    if (error != null && error.isNotEmpty) {
      throw Exception('Could not read directory: $error');
    }
    final entries =
        (data['entries'] is List
                ? data['entries'] as List<dynamic>
                : const <dynamic>[])
            .whereType<Map<String, dynamic>>()
            .map(RemoteFileEntry.fromJson)
            .toList();
    entries.sort(
      (left, right) => left.isDirectory == right.isDirectory
          ? left.name.toLowerCase().compareTo(right.name.toLowerCase())
          : left.isDirectory
          ? -1
          : 1,
    );
    return entries;
  }

  @override
  Future<RemoteTextPreview> readText(String path) async {
    final data = await dashboard.apiGet(
      'fs/read-text',
      queryParameters: _scopedQuery({'path': path}),
    );
    return RemoteTextPreview.fromJson(data);
  }

  /// Fail-closed: without an explicit [maxDownloadBytes] budget the
  /// in-memory download is capped at the preview budget. Callers that
  /// need more must opt in explicitly (or stream to disk, 1 GiB).
  @override
  Future<RemoteFileDownload> download(String path) =>
      _download(path, maxDownloadBytes ?? maxAttachmentDownloadBytes);

  /// A browser owns this client; previewing must not close it or inherit an
  /// unbounded Save budget. Enforce the preview limit on the HTTP stream.
  Future<RemoteFileDownload> downloadPreview(String path) => _download(
    path,
    maxDownloadBytes != null && maxDownloadBytes! < maxAttachmentDownloadBytes
        ? maxDownloadBytes
        : maxAttachmentDownloadBytes,
  );

  Future<RemoteFileDownload> _download(String path, int? maxBytes) async {
    if (_closed) throw StateError('Remote files client is closed');
    if (RegExp(r'^https?://', caseSensitive: false).hasMatch(path)) {
      return _downloadUrl(Uri.parse(path), maxBytes: maxBytes);
    }
    final response = await dashboard.apiGetBytes(
      'fs/download',
      queryParameters: _scopedQuery({'path': path}, includeSession: true),
      maxBytes: maxBytes,
    );
    final disposition = response.headers['content-disposition'] ?? '';
    final match = RegExp(
      r'''filename\*?=(?:UTF-8''|["'])?([^"';]+)''',
      caseSensitive: false,
    ).firstMatch(disposition);
    return RemoteFileDownload(
      filename: match?.group(1)?.trim() ?? path.split('/').last,
      bytes: response.bodyBytes,
    );
  }

  @override
  Future<String?> downloadToFile(
    String path,
    File target, {
    void Function(int received, int? total)? onProgress,
    bool Function()? isCancelled,
    int? maxBytes,
  }) async {
    if (_closed) throw StateError('Remote files client is closed');
    if (RegExp(r'^https?://', caseSensitive: false).hasMatch(path)) {
      return _downloadUrlToFile(
        Uri.parse(path),
        target,
        onProgress: onProgress,
        isCancelled: isCancelled,
        maxBytes: maxBytes,
      );
    }
    final headers = await dashboard.apiDownloadToFile(
      'fs/download',
      target,
      queryParameters: _scopedQuery({'path': path}, includeSession: true),
      maxBytes: maxBytes ?? maxLargeAttachmentBytes,
      onProgress: onProgress,
      isCancelled: () => _closed || (isCancelled?.call() ?? false),
    );
    return _dispositionFilename(headers) ?? path.split('/').last;
  }

  static String? _dispositionFilename(Map<String, String> headers) {
    final disposition = headers['content-disposition'] ?? '';
    final match = RegExp(
      r'''filename\*?=(?:UTF-8''|["'])?([^"';]+)''',
      caseSensitive: false,
    ).firstMatch(disposition);
    final name = match?.group(1)?.trim();
    if (name == null || name.isEmpty) return null;
    try {
      return Uri.decodeComponent(name);
    } on ArgumentError {
      return name;
    }
  }

  /// URL-only image-generation results are not filesystem paths. Fetch them
  /// only after an explicit tap, on a separate client with no dashboard auth,
  /// cookies or client certificate. Validate every redirect before sending it.
  ///
  /// Redirect pin (shared by in-memory and stream-to-disk): follow only
  /// 301/302/303/307/308 with a non-empty Location, at most 3 follows
  /// (4 requests), success only on 200. Every hop must stay https with a
  /// non-empty host, no userinfo, and no literal private/loopback/
  /// link-local host. Other 3xx (300/304/305/306) are never followed.
  Future<http.StreamedResponse> _openPublicUrl(
    Uri initial, {
    bool Function()? isCancelled,
  }) async {
    final client = _urlHttpClient ??= _pinnedPublicClient();
    var uri = initial;
    for (var redirects = 0; redirects <= 3; redirects++) {
      if (_closed || (isCancelled?.call() ?? false)) {
        throw StateError('Remote files client is closed');
      }
      // Any https port, as upstream: the 443-only fence broke legitimate
      // image results on non-standard ports. Private/loopback hosts,
      // credentials and DNS rebinding stay refused (pinned client below).
      if (uri.scheme != 'https' ||
          uri.host.isEmpty ||
          uri.userInfo.isNotEmpty ||
          isPrivateHost(uri.host)) {
        throw const FormatException(
          'Attachment URLs must use HTTPS without credentials',
        );
      }
      final request = http.Request('GET', uri)..followRedirects = false;
      final response = await client
          .send(request)
          .timeout(ApiClient.requestTimeout);
      if (_closed || (isCancelled?.call() ?? false)) {
        await response.stream.listen((_) {}).cancel();
        throw StateError('Remote files client is closed');
      }
      if (const {301, 302, 303, 307, 308}.contains(response.statusCode)) {
        await response.stream.listen((_) {}).cancel();
        final location = response.headers['location']?.trim();
        if (location == null || location.isEmpty || redirects == 3) {
          throw const FormatException(
            'Attachment redirect limit exceeded or missing destination',
          );
        }
        uri = uri.resolve(location);
        continue;
      }
      if (response.statusCode != 200) {
        await response.stream.listen((_) {}).cancel();
        throw http.ClientException(
          'Attachment download failed: HTTP ${response.statusCode}',
        );
      }
      return response;
    }
    throw const FormatException('Attachment redirect limit exceeded');
  }

  /// Public-URL client with DNS pinned to validated addresses: every
  /// resolved address must be public, and the socket connects to a
  /// validated address while TLS SNI/cert still use the original host.
  /// Injected test clients bypass this (they never open sockets).
  static http.Client _pinnedPublicClient() {
    final inner = HttpClient()
      ..findProxy = ((_) => 'DIRECT')
      ..idleTimeout = Duration.zero
      ..autoUncompress = false
      ..connectionFactory = pinnedPublicConnectionFactory;
    return IOClient(inner);
  }

  static String _urlFilename(Uri initial) =>
      initial.pathSegments.where((segment) => segment.isNotEmpty).lastOrNull ??
      'attachment';

  Future<RemoteFileDownload> _downloadUrl(Uri initial, {int? maxBytes}) async {
    final limit = maxBytes ?? maxDownloadBytes ?? maxAttachmentDownloadBytes;
    if (limit <= 0) throw ArgumentError.value(limit, 'maxDownloadBytes');
    final response = await _openPublicUrl(initial);
    if ((response.contentLength ?? 0) > limit) {
      await response.stream.listen((_) {}).cancel();
      throw const DownloadSizeLimitException();
    }
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in response.stream.timeout(
      ApiClient.requestTimeout,
    )) {
      if (_closed) throw StateError('Remote files client is closed');
      if (bytes.length + chunk.length > limit) {
        throw const DownloadSizeLimitException();
      }
      bytes.add(chunk);
    }
    return RemoteFileDownload(
      filename: _urlFilename(initial),
      bytes: bytes.takeBytes(),
    );
  }

  /// Public URL streamed straight to disk under the same 1 GiB budget as
  /// gateway files. The sink opens only after the final 200 and its
  /// advertised length pass; partial files are deleted on any failure.
  Future<String> _downloadUrlToFile(
    Uri initial,
    File target, {
    void Function(int received, int? total)? onProgress,
    bool Function()? isCancelled,
    int? maxBytes,
  }) async {
    final limit = maxBytes ?? maxLargeAttachmentBytes;
    final response = await _openPublicUrl(initial, isCancelled: isCancelled);
    final total = response.contentLength;
    if ((total ?? 0) > limit) {
      await response.stream.listen((_) {}).cancel();
      throw const DownloadSizeLimitException();
    }
    final sink = target.openWrite();
    var received = 0;
    var sinceFlush = 0;
    var complete = false;
    try {
      await for (final chunk in response.stream.timeout(
        ApiClient.requestTimeout,
      )) {
        if (_closed || (isCancelled?.call() ?? false)) {
          throw StateError('Download cancelled');
        }
        received += chunk.length;
        sinceFlush += chunk.length;
        if (received > limit) {
          throw const DownloadSizeLimitException();
        }
        sink.add(chunk);
        if (sinceFlush >= 8 * 1024 * 1024) {
          await sink.flush();
          sinceFlush = 0;
        }
        onProgress?.call(received, total);
      }
      if (total != null && received != total) {
        throw const FormatException('Attachment download truncated');
      }
      await sink.flush();
      complete = true;
    } finally {
      Object? closeError;
      try {
        await sink.close();
      } catch (error) {
        closeError = error;
        complete = false;
      }
      if (!complete) {
        try {
          if (await target.exists()) await target.delete();
        } catch (_) {}
      }
      if (closeError != null) throw closeError;
    }
    return _urlFilename(initial);
  }

  void close() {
    if (_closed) return;
    _closed = true;
    _urlHttpClient?.close();
    dashboard.close();
  }
}
