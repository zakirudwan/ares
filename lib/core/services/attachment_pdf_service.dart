import 'dart:typed_data';

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb, visibleForTesting;
import 'package:flutter/services.dart' show MethodChannel;
import 'package:pdfx/pdfx.dart';

import 'remote_files_client.dart' show maxAttachmentDownloadBytes;

import '../../src/rust/api/ca_pdf.dart' as rust_cp;

/// Rust-only plan failure: native throw or code outside its valid range.
/// No decline exists in `ca_pdf.rs`; every failure is fail-loud.
final class AttachmentPdfPlanError extends StateError {
  AttachmentPdfPlanError(super.message);
}

int _cp(int Function() f, int min, int max) {
  final int code;
  try {
    code = f();
  } on AttachmentPdfPlanError {
    rethrow;
  } catch (e) {
    throw AttachmentPdfPlanError('attachment pdf plan failed: $e');
  }
  if (code < min || code > max) {
    throw AttachmentPdfPlanError(
      'attachment pdf code out of range: $code ($min..$max)',
    );
  }
  return code;
}

/// Clamp an untrusted Dart int into the i32 crossing; the decision is
/// unchanged (anything past the bound is invalid either way).
int _i32(int value) => value.clamp(-2147483648, 2147483647);

/// Whether this build has a PDF page renderer.
///
/// Android (`attachment_pdf_preview.kt`, installed in `MainActivity`) and
/// iOS/macOS (`apple/AresApple.swift`, installed by the iOS `SceneDelegate`
/// and the macOS `AppDelegate`) answer the native channel. Windows renders
/// in-process with pdfx, whose plugin is in the generated Windows registrant.
/// Linux has neither (pdfx has no Linux implementation) and web has no
/// channel, so those keep the honest "save or share instead" message.
bool attachmentPdfPreviewSupported({TargetPlatform? platform, bool? isWeb}) {
  final web = isWeb ?? kIsWeb;
  final target = platform ?? defaultTargetPlatform;
  final code = _cp(
    () => rust_cp.pdfSupportedCode(isWeb: web, platform: target.index),
    0,
    1,
  );
  return code == 1;
}

/// A native renderer handle, not a filesystem path. Android owns its cache
/// file and descriptor, and serialises open/render/close off the UI thread.
///
/// Windows has no native channel: there the document is rendered in-process
/// by pdfx (PDFium), inside the same bounds.
class AttachmentPdfDocument {
  AttachmentPdfDocument._(this.id, this.pageCount, [this._windows]);

  static const channel = MethodChannel(
    'com.hermesagent.hermes_android/attachment_pdf',
  );
  static const maxPageDimension = 2048;
  static const maxPagePixels = 4 * 1024 * 1024;
  static const maxPages = 1000;
  final String id;
  final int pageCount;

  /// The pdfx document on Windows; null where the native channel renders.
  final PdfDocument? _windows;
  var _closed = false;

  static Future<AttachmentPdfDocument> open(Uint8List bytes) async {
    if (_cp(
          () => rust_cp.pdfOpenRejectCode(
            len: _i32(bytes.length),
            maxLen: maxAttachmentDownloadBytes,
          ),
          0,
          1,
        ) ==
        1) {
      throw const FormatException('PDF exceeds preview bounds');
    }
    if (defaultTargetPlatform == TargetPlatform.windows) {
      return _openWindows(bytes);
    }
    final result = await channel.invokeMapMethod<String, dynamic>('open', {
      'bytes': bytes,
    });
    final id = result?['id'];
    final pages = result?['pageCount'];
    final int handleCode;
    try {
      handleCode = _cp(
        () => rust_cp.pdfHandleCode(
          idIsString: id is String,
          idEmpty: id is! String || id.isEmpty,
          pagesIsInt: pages is int,
          pages: pages is int ? _i32(pages) : 0,
        ),
        0,
        2,
      );
    } on AttachmentPdfPlanError {
      // Fence: the native handle already exists; close it before rethrow
      // so a plan failure never leaks the cache file/descriptor.
      if (id is String && id.isNotEmpty) {
        try {
          await channel.invokeMethod<void>('close', {'id': id});
        } catch (_) {}
      }
      rethrow;
    }
    if (handleCode != 0) {
      if (handleCode == 2) {
        await channel.invokeMethod<void>('close', {'id': id});
      }
      throw const FormatException('Invalid PDF preview handle');
    }
    return AttachmentPdfDocument._(id, pages);
  }

  Future<Uint8List> render(int page) async {
    if (_cp(
          () => rust_cp.pdfRenderRefuseCode(
            closed: _closed,
            page: _i32(page),
            pageCount: pageCount,
          ),
          0,
          1,
        ) ==
        1) {
      throw StateError('PDF preview is closed or page is out of range');
    }
    final windows = _windows;
    if (windows != null) return _renderWindows(windows, page);
    final result = await channel.invokeMapMethod<String, dynamic>('render', {
      'id': id,
      'page': page,
      'maxWidth': 1536,
      'maxHeight': maxPageDimension,
    });
    if (_closed) throw StateError('PDF preview closed during render');
    final bytes = result?['bytes'];
    final width = result?['width'];
    final height = result?['height'];
    if (_cp(
          () => rust_cp.pdfResultInvalidCode(
            bytesPresent: bytes is Uint8List,
            bytesLen: bytes is Uint8List ? _i32(bytes.length) : 0,
            widthPresent: width is int,
            heightPresent: height is int,
            width: width is int ? _i32(width) : 0,
            height: height is int ? _i32(height) : 0,
          ),
          0,
          1,
        ) ==
        1) {
      throw const FormatException('Invalid rendered PDF page');
    }
    return bytes as Uint8List;
  }

  Future<void> close() async {
    final int noop;
    try {
      noop = _cp(() => rust_cp.pdfCloseNoopCode(closed: _closed), 0, 1);
    } on AttachmentPdfPlanError {
      // Fence: teardown plain before rethrow so a plan failure never
      // leaks the native handle / Windows document.
      if (!_closed) {
        _closed = true;
        try {
          final windows = _windows;
          if (windows != null) {
            await windows.close();
          } else {
            await channel.invokeMethod<void>('close', {'id': id});
          }
        } catch (_) {}
      }
      rethrow;
    }
    if (noop == 1) return;
    _closed = true;
    final windows = _windows;
    if (windows != null) {
      await windows.close();
      return;
    }
    await channel.invokeMethod<void>('close', {'id': id});
  }

  /// Replaces pdfx's in-process open on Windows in tests, whose hosts have
  /// no PDFium.
  @visibleForTesting
  static Future<PdfDocument> Function(Uint8List bytes)? debugOpenWindowsData;

  static Future<AttachmentPdfDocument> _openWindows(Uint8List bytes) async {
    final PdfDocument document;
    try {
      document = await (debugOpenWindowsData ?? PdfDocument.openData)(bytes);
    } catch (_) {
      throw const FormatException('Invalid PDF preview handle');
    }
    final pages = document.pagesCount;
    final int pagesInvalid;
    try {
      pagesInvalid = _cp(
        () => rust_cp.pdfWindowsPagesInvalidCode(pages: _i32(pages)),
        0,
        1,
      );
    } on AttachmentPdfPlanError {
      // Fence: close the opened pdfx document before rethrow.
      try {
        await document.close();
      } catch (_) {}
      rethrow;
    }
    if (pagesInvalid == 1) {
      await document.close();
      throw const FormatException('Invalid PDF preview handle');
    }
    return AttachmentPdfDocument._('windows', pages, document);
  }

  Future<Uint8List> _renderWindows(PdfDocument document, int page) async {
    // pdfx numbers pages from 1.
    final source = await document.getPage(page + 1);
    try {
      if (_closed) throw StateError('PDF preview closed during render');
      if (_cp(
            () => rust_cp.pdfWindowsDimInvalidCode(
              width: source.width,
              height: source.height,
            ),
            0,
            1,
          ) ==
          1) {
        throw const FormatException('Invalid rendered PDF page');
      }
      // Fit inside 1536x2048, the box the native renderers are asked for.
      final targetWidth = _cp(
        () =>
            rust_cp.pdfTargetWidth(width: source.width, height: source.height),
        1,
        1536,
      );
      final targetHeight = _cp(
        () =>
            rust_cp.pdfTargetHeight(width: source.width, height: source.height),
        1,
        maxPageDimension,
      );
      // No background is passed: pdfx's Windows renderer fills the page white
      // and encodes without an alpha channel, so the page is opaque white
      // paper, as the native Android and Apple renderers produce.
      final image = await source.render(
        width: targetWidth.toDouble(),
        height: targetHeight.toDouble(),
        format: PdfPageImageFormat.png,
      );
      if (_closed) throw StateError('PDF preview closed during render');
      final bytes = image?.bytes;
      final width = image?.width;
      final height = image?.height;
      if (_cp(
            () => rust_cp.pdfResultInvalidCode(
              bytesPresent: bytes != null,
              bytesLen: _i32(bytes?.length ?? 0),
              widthPresent: width != null,
              heightPresent: height != null,
              width: _i32(width ?? 0),
              height: _i32(height ?? 0),
            ),
            0,
            1,
          ) ==
          1) {
        throw const FormatException('Invalid rendered PDF page');
      }
      return bytes!;
    } finally {
      // The page handle is already gone when the document was closed
      // mid-render; that must not replace the error being reported.
      try {
        await source.close();
      } catch (_) {}
    }
  }
}
