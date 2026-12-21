// Ares native Apple layer (iOS + macOS).
//
// Implements the cross-platform MethodChannels the Dart app speaks on Android:
//   com.hermesagent.hermes_android/attachment_pdf    open / render / close
//   com.hermesagent.hermes_android/attachment_save   saveFile (cached file export)
//   com.hermesagent.hermes_android/voice_draft       duration / join (AAC M4A)
//
// Channel callbacks run on utility queues and reply on the main thread.

import Foundation
import AVFoundation
import PDFKit

#if os(iOS)
import UIKit
import Flutter
#elseif os(macOS)
import Cocoa
import FlutterMacOS
#endif

// MARK: - Bounds & Helpers

private enum AresPdfBounds {
  static let maxBytes = 25 * 1024 * 1024
  static let maxDimension = 2048
  static let maxPixels = 4 * 1024 * 1024
  static let maxPages = 1000
  static let maxDocuments = 3

  static func dimensions(
    width: Int,
    height: Int,
    maxWidth: Int,
    maxHeight: Int
  ) throws -> (Int, Int) {
    guard (1...100_000).contains(width), (1...100_000).contains(height) else {
      throw NSError(domain: "AresPdf", code: 1)
    }
    guard (1...maxDimension).contains(maxWidth), (1...maxDimension).contains(maxHeight) else {
      throw NSError(domain: "AresPdf", code: 2)
    }
    let scale = min(Double(maxWidth) / Double(width), Double(maxHeight) / Double(height))
    let targetW = min(max(Int((Double(width) * scale).rounded(.down)), 1), maxWidth)
    let targetH = min(max(Int((Double(height) * scale).rounded(.down)), 1), maxHeight)
    guard Int64(targetW) * Int64(targetH) <= Int64(maxPixels) else {
      throw NSError(domain: "AresPdf", code: 3)
    }
    return (targetW, targetH)
  }
}

private final class AresPdfStore {
  private var documents: [String: PDFDocument] = [:]

  func open(bytes: Data) throws -> [String: Any] {
    guard (5...AresPdfBounds.maxBytes).contains(bytes.count) else {
      throw NSError(domain: "AresPdf", code: 10)
    }
    let header = [UInt8](bytes.prefix(5))
    guard header == Array("%PDF-".utf8) else {
      throw NSError(domain: "AresPdf", code: 11)
    }
    guard documents.count < AresPdfBounds.maxDocuments else {
      throw NSError(domain: "AresPdf", code: 12)
    }
    guard let doc = PDFDocument(data: bytes), !doc.isLocked else {
      throw NSError(domain: "AresPdf", code: 13)
    }
    let count = doc.pageCount
    guard (1...AresPdfBounds.maxPages).contains(count) else {
      throw NSError(domain: "AresPdf", code: 14)
    }
    let id = UUID().uuidString
    documents[id] = doc
    return ["id": id, "pageCount": count]
  }

  func render(id: String, pageIndex: Int, maxWidth: Int, maxHeight: Int) throws -> [String: Any] {
    guard let doc = documents[id],
          pageIndex >= 0,
          pageIndex < doc.pageCount,
          let page = doc.page(at: pageIndex)
    else {
      throw NSError(domain: "AresPdf", code: 20)
    }
    let bounds = page.bounds(for: .mediaBox)
    let rotation = ((page.rotation % 360) + 360) % 360
    let pageW = (rotation == 90 || rotation == 270) ? Int(bounds.height.rounded()) : Int(bounds.width.rounded())
    let pageH = (rotation == 90 || rotation == 270) ? Int(bounds.width.rounded()) : Int(bounds.height.rounded())
    let (width, height) = try AresPdfBounds.dimensions(
      width: max(pageW, 1),
      height: max(pageH, 1),
      maxWidth: maxWidth,
      maxHeight: maxHeight
    )

    guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
          let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
          )
    else {
      throw NSError(domain: "AresPdf", code: 21)
    }

    context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    context.saveGState()
    let scaleX = CGFloat(width) / max(bounds.width, 1)
    let scaleY = CGFloat(height) / max(bounds.height, 1)
    let scale = min(scaleX, scaleY)
    context.scaleBy(x: scale, y: scale)
    page.draw(with: .mediaBox, to: context)
    context.restoreGState()

    guard let cgImage = context.makeImage() else {
      throw NSError(domain: "AresPdf", code: 22)
    }

    let pngData: Data?
    #if os(iOS)
    pngData = UIImage(cgImage: cgImage).pngData()
    #elseif os(macOS)
    let rep = NSBitmapImageRep(cgImage: cgImage)
    pngData = rep.representation(using: .png, properties: [:])
    #endif

    guard let data = pngData, !data.isEmpty, data.count <= 16 * 1024 * 1024 else {
      throw NSError(domain: "AresPdf", code: 23)
    }

    return [
      "bytes": FlutterStandardTypedData(bytes: data),
      "width": width,
      "height": height,
    ]
  }

  func close(id: String) {
    documents.removeValue(forKey: id)
  }
}

// MARK: - Voice Draft Media

private enum AresVoiceDraftMedia {
  static let maxBytes: Int64 = 6 * 1024 * 1024
  static let maxDurationMs: Int = 600_000

  private static func voiceDraftsRoot() throws -> URL {
    let urls = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)
    guard let support = urls.first else {
      throw NSError(domain: "AresVoice", code: 1)
    }
    return support.appendingPathComponent("voice_drafts", isDirectory: true).standardizedFileURL
  }

  static func ownedFile(_ rawPath: String, existing: Bool = true) throws -> URL {
    let url = URL(fileURLWithPath: rawPath).standardizedFileURL
    let root = try voiceDraftsRoot().resolvingSymlinksInPath()
    let parent = url.deletingLastPathComponent().resolvingSymlinksInPath()
    guard parent.path == root.path, url.pathExtension.lowercased() == "m4a" else {
      throw NSError(domain: "AresVoice", code: 2)
    }
    if existing {
      var isDir: ObjCBool = false
      guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), !isDir.boolValue else {
        throw NSError(domain: "AresVoice", code: 3)
      }
      let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
      let size = (attrs[.size] as? NSNumber)?.int64Value ?? 0
      guard size >= 1 && size <= maxBytes else {
        throw NSError(domain: "AresVoice", code: 4)
      }
    }
    return url
  }

  static func durationMs(of url: URL) -> Int {
    let asset = AVURLAsset(url: url)
    let seconds = CMTimeGetSeconds(asset.duration)
    guard seconds.isFinite && seconds >= 0 else { return 0 }
    return Int((seconds * 1000.0).rounded())
  }

  static func join(files: [URL], output: URL) throws {
    let totalDuration = files.reduce(0) { $0 + durationMs(of: $1) }
    guard totalDuration <= maxDurationMs else {
      throw NSError(domain: "AresVoice", code: 10)
    }
    let composition = AVMutableComposition()
    guard let track = composition.addMutableTrack(
      withMediaType: .audio,
      preferredTrackID: kCMPersistentTrackID_Invalid
    ) else {
      throw NSError(domain: "AresVoice", code: 11)
    }

    var cursor = CMTime.zero
    for file in files {
      let asset = AVURLAsset(url: file)
      guard let sourceTrack = asset.tracks(withMediaType: .audio).first else {
        throw NSError(domain: "AresVoice", code: 12)
      }
      let range = CMTimeRange(start: .zero, duration: asset.duration)
      try track.insertTimeRange(range, of: sourceTrack, at: cursor)
      cursor = CMTimeAdd(cursor, asset.duration)
    }

    guard let session = AVAssetExportSession(
      asset: composition,
      presetName: AVAssetExportPresetAppleM4A
    ) else {
      throw NSError(domain: "AresVoice", code: 13)
    }
    session.outputURL = output
    session.outputFileType = .m4a

    let sema = DispatchSemaphore(value: 0)
    session.exportAsynchronously {
      sema.signal()
    }
    sema.wait()

    if session.status != .completed {
      try? FileManager.default.removeItem(at: output)
      throw session.error ?? NSError(domain: "AresVoice", code: 14)
    }
    let attrs = try FileManager.default.attributesOfItem(atPath: output.path)
    let size = (attrs[.size] as? NSNumber)?.int64Value ?? 0
    guard size >= 1 && size <= maxBytes else {
      try? FileManager.default.removeItem(at: output)
      throw NSError(domain: "AresVoice", code: 15)
    }
  }
}

// MARK: - Attachment File Saver

private final class AresAttachmentSaver: NSObject {
  private var busy = false

  /// The one filename sanitizer both platforms use: a caller-supplied
  /// name must never become a path or spoof one. Separators, colons
  /// and control characters become "-"; bidi controls and zero-width
  /// characters (extension spoofing, e.g. U+202E) are removed;
  /// leading dots (hidden files, "."/"..") are stripped; an empty
  /// result falls back to "attachment"; and the name is capped at
  /// 180 UTF-8 bytes (filesystem limit is bytes, not characters)
  /// keeping its extension, never splitting a unicode scalar.
  static func safeFilename(_ filename: String) -> String {
    let bidiAndZeroWidth = CharacterSet(
      charactersIn:
        "\u{00AD}\u{061C}\u{180E}\u{200B}\u{200C}\u{200D}\u{200E}\u{200F}"
        + "\u{202A}\u{202B}\u{202C}\u{202D}\u{202E}"
        + "\u{2060}\u{2061}\u{2062}\u{2063}\u{2064}"
        + "\u{2066}\u{2067}\u{2068}\u{2069}\u{FEFF}")
    let visible = String(
      String.UnicodeScalarView(
        filename.unicodeScalars.filter { !bidiAndZeroWidth.contains($0) }))
    let invalid = CharacterSet(charactersIn: "/\\:")
      .union(.controlCharacters)
      .union(.newlines)
    var name = visible
      .components(separatedBy: invalid)
      .joined(separator: "-")
      .trimmingCharacters(in: .whitespacesAndNewlines)
    // Trim and strip leading dots until stable: one pass turns
    // ". .hidden" into ".hidden" (dot-space-dot) and ". . ." into
    // a dotted name instead of the empty fallback.
    var previous: String
    repeat {
      previous = name
      name = name.trimmingCharacters(in: .whitespacesAndNewlines)
      while name.hasPrefix(".") {
        name.removeFirst()
      }
      name = name.trimmingCharacters(in: .whitespacesAndNewlines)
    } while name != previous
    if name.isEmpty {
      return "attachment"
    }
    if name.utf8.count > 180 {
      let ext = (name as NSString).pathExtension
      if ext.isEmpty || ext.utf8.count > 16 {
        name = truncatingUTF8(name, maxBytes: 180)
      } else {
        var base = truncatingUTF8(name, maxBytes: 179 - ext.utf8.count)
        while base.hasSuffix(".") {
          base.removeLast()
        }
        name = base + "." + ext
      }
      while name.hasSuffix(".") {
        name.removeLast()
      }
      if name.isEmpty {
        return "attachment"
      }
    }
    return name
  }

  /// The name the file is staged/exported under. When the caller
  /// filename sanitizes to the bare fallback ("attachment" from an
  /// empty/dots-only name), the source file's extension is kept:
  /// "attachment.<ext>", so the exported file still opens as its
  /// real type. A caller who literally named it "attachment"
  /// keeps exactly that. The extension is taken from the cached
  /// source path only, alphanumerics, at most 16 characters.
  static func stagedFilename(_ filename: String, source: URL) -> String {
    let safe = safeFilename(filename)
    if safe != "attachment" || filename == "attachment" {
      return safe
    }
    let ext = source.pathExtension.lowercased()
    guard !ext.isEmpty, ext.count <= 16,
      ext.allSatisfy({ $0.isLetter || $0.isNumber })
    else {
      return safe
    }
    return "attachment." + ext
  }

  private static func truncatingUTF8(_ value: String, maxBytes: Int) -> String {
    var result = ""
    var bytes = 0
    for scalar in value.unicodeScalars {
      let width = String(scalar).utf8.count
      if bytes + width > maxBytes {
        break
      }
      result.unicodeScalars.append(scalar)
      bytes += width
    }
    return result
  }

  private static func isCachedFile(_ url: URL) -> Bool {
    var isDir: ObjCBool = false
    guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), !isDir.boolValue else {
      return false
    }
    let resolved = url.resolvingSymlinksInPath().path
    var roots: [String] = [URL(fileURLWithPath: NSTemporaryDirectory()).resolvingSymlinksInPath().path]
    if let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first {
      roots.append(caches.resolvingSymlinksInPath().path)
    }
    return roots.contains { root in
      resolved.hasPrefix(root.hasSuffix("/") ? root : root + "/")
    }
  }

  #if os(macOS)
  func saveFile(path: String, filename: String, result: @escaping FlutterResult) {
    guard !busy else {
      result(FlutterError(code: "busy", message: "Another save is in progress", details: nil))
      return
    }
    let source = URL(fileURLWithPath: path)
    guard Self.isCachedFile(source) else {
      result(FlutterError(code: "invalid_source", message: "Only downloaded cache files can be saved", details: nil))
      return
    }
    busy = true
    // Settle funnel: every exit below clears busy exactly once,
    // through this closure, before replying.
    let settle: (Any?) -> Void = { [weak self] value in
      self?.busy = false
      result(value)
    }
    let panel = NSSavePanel()
    panel.nameFieldStringValue = Self.stagedFilename(filename, source: source)
    panel.canCreateDirectories = true
    let response = panel.runModal()
    guard response == .OK, let dest = panel.url else {
      settle(nil)
      return
    }
    DispatchQueue.global(qos: .userInitiated).async {
      do {
        if FileManager.default.fileExists(atPath: dest.path) {
          try FileManager.default.removeItem(at: dest)
        }
        try FileManager.default.copyItem(at: source, to: dest)
        DispatchQueue.main.async {
          settle(dest.path)
        }
      } catch {
        DispatchQueue.main.async {
          settle(FlutterError(code: "write_failed", message: error.localizedDescription, details: nil))
        }
      }
    }
  }
  #elseif os(iOS)
  private var pendingResult: FlutterResult?
  private var stagingDirectory: URL?
  private var pendingSaveID: UUID?
  private weak var pendingPicker: UIDocumentPickerViewController?

  /// Settle funnel: the only place busy/pendingResult/staging are
  /// cleared. Delegate pick/cancel and the presentation-failure
  /// check all settle here, so the Dart future completes exactly
  /// once and the staging hardlink never outlives the save. Removing
  /// the staging directory removes only the link, never the cached
  /// source file.
  private func settle(_ value: Any?, id: UUID) {
    // Identity: a stale picker/completion from an earlier save must
    // never settle the save that replaced it.
    guard pendingSaveID == id else { return }
    pendingSaveID = nil
    pendingPicker = nil
    let callback = pendingResult
    pendingResult = nil
    busy = false
    if let staging = stagingDirectory {
      stagingDirectory = nil
      try? FileManager.default.removeItem(at: staging)
    }
    callback?(value)
  }

  func saveFile(path: String, filename: String, result: @escaping FlutterResult) {
    guard !busy else {
      result(FlutterError(code: "busy", message: "Another save is in progress", details: nil))
      return
    }
    let source = URL(fileURLWithPath: path)
    guard Self.isCachedFile(source) else {
      result(FlutterError(code: "invalid_source", message: "Only downloaded cache files can be saved", details: nil))
      return
    }
    // Presenter pre-check, before busy/staging: a presenter with no
    // window or already being dismissed cannot present, and parking
    // busy on it would wedge every later save behind "busy".
    guard let presenter = Self.topViewController(),
      presenter.view.window != nil,
      !presenter.isBeingDismissed
    else {
      result(FlutterError(code: "unavailable", message: "No view controller available", details: nil))
      return
    }
    // The picker exports the file under its own name, so stage the
    // cached file under the sanitized caller filename first. A
    // hardlink keeps a 1 GiB export copy-free; fall back to a copy
    // when the cache and temp directories are different volumes.
    let staging = FileManager.default.temporaryDirectory
      .appendingPathComponent(
        "ares-attachment-save-\(UUID().uuidString)", isDirectory: true)
    let staged = staging.appendingPathComponent(Self.stagedFilename(filename, source: source))
    do {
      try FileManager.default.createDirectory(
        at: staging, withIntermediateDirectories: true)
      do {
        try FileManager.default.linkItem(at: source, to: staged)
      } catch {
        try FileManager.default.copyItem(at: source, to: staged)
      }
    } catch {
      try? FileManager.default.removeItem(at: staging)
      result(FlutterError(code: "write_failed", message: error.localizedDescription, details: nil))
      return
    }
    let saveID = UUID()
    busy = true
    pendingResult = result
    stagingDirectory = staging
    pendingSaveID = saveID
    let picker = UIDocumentPickerViewController(forExporting: [staged], asCopy: true)
    pendingPicker = picker
    picker.delegate = self
    // Swipe-to-dismiss does not reliably call
    // documentPickerWasCancelled; the presentation delegate is
    // the dismissal signal that settles the parked result.
    picker.presentationController?.delegate = self
    presenter.present(picker, animated: true) { [weak self, weak picker] in
      // Completion check: presentation silently no-ops when the
      // presenter left the hierarchy mid-flight; without this the
      // parked result (and busy) would never settle.
      guard let self = self, self.pendingSaveID == saveID else { return }
      if picker?.presentingViewController == nil {
        self.settle(
          FlutterError(
            code: "unavailable",
            message: "Document picker could not be presented",
            details: nil),
          id: saveID)
      }
    }
  }

  private static func topViewController() -> UIViewController? {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    let window = scenes.flatMap { $0.windows }.first { $0.isKeyWindow } ?? scenes.flatMap { $0.windows }.first
    var top = window?.rootViewController
    while let presented = top?.presentedViewController {
      top = presented
    }
    return top
  }
  #endif
}

#if os(iOS)
extension AresAttachmentSaver: UIDocumentPickerDelegate,
  UIAdaptivePresentationControllerDelegate
{
  /// Swipe-dismissed picker: settle through the same single
  /// funnel as pick/cancel (nil = Cancel). If
  /// documentPickerWasCancelled also fires, the funnel's identity
  /// guard makes the second settle a no-op, so the Dart future
  /// completes exactly once and busy/staging are cleared.
  func presentationControllerDidDismiss(
    _ presentationController: UIPresentationController
  ) {
    guard
      presentationController.presentedViewController === pendingPicker,
      let saveID = pendingSaveID
    else { return }
    settle(nil, id: saveID)
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    guard controller === pendingPicker, let saveID = pendingSaveID else { return }
    settle(urls.first?.path, id: saveID)
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    guard controller === pendingPicker, let saveID = pendingSaveID else { return }
    settle(nil, id: saveID)
  }
}
#endif

// MARK: - Channel Registration

final class AresAppleChannels {
  private let pdfChannel: FlutterMethodChannel
  private let voiceDraftChannel: FlutterMethodChannel
  private let attachmentSaveChannel: FlutterMethodChannel
  private let pdfQueue = DispatchQueue(label: "com.hermesagent.hermes_android.pdf", qos: .userInitiated)
  private let voiceQueue = DispatchQueue(label: "com.hermesagent.hermes_android.voice_draft", qos: .userInitiated)
  private let pdfStore = AresPdfStore()
  private let saver = AresAttachmentSaver()

  init(messenger: FlutterBinaryMessenger) {
    pdfChannel = FlutterMethodChannel(
      name: "com.hermesagent.hermes_android/attachment_pdf",
      binaryMessenger: messenger
    )
    voiceDraftChannel = FlutterMethodChannel(
      name: "com.hermesagent.hermes_android/voice_draft",
      binaryMessenger: messenger
    )
    attachmentSaveChannel = FlutterMethodChannel(
      name: "com.hermesagent.hermes_android/attachment_save",
      binaryMessenger: messenger
    )

    pdfChannel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { return }
      guard ["open", "render", "close"].contains(call.method) else {
        result(FlutterMethodNotImplemented)
        return
      }
      let args = call.arguments as? [String: Any]
      self.pdfQueue.async {
        do {
          let value: Any?
          switch call.method {
          case "open":
            guard let typed = args?["bytes"] as? FlutterStandardTypedData else {
              throw NSError(domain: "AresPdf", code: 30)
            }
            value = try self.pdfStore.open(bytes: typed.data)
          case "render":
            guard let id = args?["id"] as? String,
                  let page = args?["page"] as? Int,
                  let maxWidth = args?["maxWidth"] as? Int,
                  let maxHeight = args?["maxHeight"] as? Int
            else {
              throw NSError(domain: "AresPdf", code: 31)
            }
            value = try self.pdfStore.render(
              id: id,
              pageIndex: page,
              maxWidth: maxWidth,
              maxHeight: maxHeight
            )
          case "close":
            if let id = args?["id"] as? String {
              self.pdfStore.close(id: id)
            }
            value = nil
          default:
            value = nil
          }
          DispatchQueue.main.async { result(value) }
        } catch {
          DispatchQueue.main.async {
            result(FlutterError(code: "pdf_preview", message: "Could not preview this PDF", details: nil))
          }
        }
      }
    }

    voiceDraftChannel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { return }
      let args = call.arguments as? [String: Any]
      self.voiceQueue.async {
        do {
          let value: Any
          switch call.method {
          case "duration":
            let raw = (args?["path"] as? String) ?? ""
            let file = try AresVoiceDraftMedia.ownedFile(raw)
            value = AresVoiceDraftMedia.durationMs(of: file)
          case "join":
            guard let paths = args?["paths"] as? [String], paths.count == 2 else {
              throw NSError(domain: "AresVoice", code: 20)
            }
            let files = try paths.map { try AresVoiceDraftMedia.ownedFile($0) }
            let outRaw = (args?["output"] as? String) ?? ""
            let output = try AresVoiceDraftMedia.ownedFile(outRaw, existing: false)
            guard !files.contains(output), !FileManager.default.fileExists(atPath: output.path) else {
              throw NSError(domain: "AresVoice", code: 21)
            }
            try AresVoiceDraftMedia.join(files: files, output: output)
            value = true
          default:
            DispatchQueue.main.async { result(FlutterMethodNotImplemented) }
            return
          }
          DispatchQueue.main.async { result(value) }
        } catch {
          DispatchQueue.main.async {
            result(
              FlutterError(
                code: "voice_draft",
                message: "Could not process voice recording; fragments retained.",
                details: nil
              )
            )
          }
        }
      }
    }

    attachmentSaveChannel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { return }
      guard call.method == "saveFile" else {
        result(FlutterMethodNotImplemented)
        return
      }
      let args = call.arguments as? [String: Any]
      let path = (args?["path"] as? String) ?? ""
      // Contract: Dart also sends "mimeType" (the Android channel
      // needs it); Apple deliberately ignores it. UIDocumentPicker
      // (asCopy) and NSSavePanel derive the exported type from the
      // staged filename's extension, and a caller-supplied MIME
      // must never override that extension (type spoofing). When
      // the filename falls back to bare "attachment", the source
      // extension is restored instead (stagedFilename). An empty
      // filename stays empty here so that fallback can trigger.
      let filename = (args?["filename"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
      self.saver.saveFile(path: path, filename: filename, result: result)
    }
  }
}

// MARK: - hermes:// deep links

/// Primary-window inbox for `hermes://` links on `com.hermesagent.ares/deeplink`
/// (iOS SceneDelegate, macOS AppDelegate). The runner never interprets a link:
/// it only bounds it and hands the whole string to Dart's validated router
/// (`lib/core/services/hermes_deeplink.dart`), which can navigate and prefill
/// but never sends, approves or installs anything. A link that arrives before
/// Dart asks for the initial one waits (the latest wins).
final class AresDeepLinkInbox {
  static let maxBytes = 16 * 1024

  private var channel: FlutterMethodChannel?
  private var pending: String?
  private var dartReady = false

  /// Accepts a link from the OS, cold or warm. Returns whether it was one.
  @discardableResult
  func receive(_ url: URL) -> Bool {
    guard url.scheme?.lowercased() == "hermes" else { return false }
    let link = url.absoluteString
    guard link.utf8.count <= AresDeepLinkInbox.maxBytes,
          !link.unicodeScalars.contains(where: { $0.value < 0x20 || $0.value == 0x7f })
    else { return false }
    if let channel = channel, dartReady {
      channel.invokeMethod("onDeepLink", arguments: link)
    } else {
      pending = link
    }
    return true
  }

  func attach(messenger: FlutterBinaryMessenger) {
    guard channel == nil else { return }
    let channel = FlutterMethodChannel(
      name: "com.hermesagent.ares/deeplink",
      binaryMessenger: messenger
    )
    channel.setMethodCallHandler { [weak self] call, result in
      guard call.method == "getInitialLink" else {
        result(FlutterMethodNotImplemented)
        return
      }
      // Dart listens from here on: later links go straight to it.
      self?.dartReady = true
      let link = self?.pending
      self?.pending = nil
      result(link)
    }
    self.channel = channel
  }

  func detach() {
    channel?.setMethodCallHandler(nil)
    channel = nil
    dartReady = false
  }
}
