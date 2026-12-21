import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Source contract behind removing the iOS 25 MiB save cap (integrate6):
/// iOS/macOS export cached files through the native attachment_save
/// channel, so streaming the full budget is safe only while the Apple
/// saver stays registered in both runners. A mocked channel cannot show
/// this; only the runner sources can.
void main() {
  String read(String path) => File(path).readAsStringSync();
  const channel = 'com.hermesagent.hermes_android/attachment_save';

  /// Bounded slice between two anchors; both must exist exactly once in
  /// the searched region, so a pin cannot drift to another copy elsewhere
  /// in the file (the integrate6 mutant lesson).
  String slice(String source, String start, String end) {
    final from = source.indexOf(start);
    expect(from, isNonNegative, reason: 'anchor missing: $start');
    expect(
      source.indexOf(start, from + 1),
      -1,
      reason: 'anchor not unique: $start',
    );
    final to = source.indexOf(end, from + start.length);
    expect(to, greaterThan(from), reason: 'end anchor missing: $end');
    return source.substring(from, to);
  }

  /// Every needle present, in this order, inside [region].
  void inOrder(String region, List<String> needles) {
    var at = -1;
    for (final needle in needles) {
      final next = region.indexOf(needle, at + 1);
      expect(next, greaterThan(at), reason: 'missing/out of order: $needle');
      at = next;
    }
  }

  test('Apple saver channel is registered in iOS and macOS runners', () {
    final apple = read('apple/AresApple.swift');
    expect(apple, contains('name: "$channel"'));
    expect(apple, contains('AresAttachmentSaver'));
    expect(apple, contains('UIDocumentPickerViewController'));
    expect(
      read('ios/Runner/SceneDelegate.swift'),
      contains('AresAppleChannels(messenger:'),
    );
    expect(
      read('macos/Runner/AppDelegate.swift'),
      contains('AresAppleChannels(messenger:'),
    );
    for (final project in [
      'ios/Runner.xcodeproj/project.pbxproj',
      'macos/Runner.xcodeproj/project.pbxproj',
    ]) {
      expect(read(project), contains('AresApple.swift in Sources'));
    }
  });

  test('Dart save path uses the same channel name', () {
    expect(
      read('lib/core/services/attachment_controller.dart'),
      contains("'$channel'"),
    );
  });

  test('method and argument contract matches Dart invokeMethod', () {
    final apple = read('apple/AresApple.swift');
    // Handler dispatches exactly the method Dart invokes, reading the
    // same argument keys Dart sends.
    expect(apple, contains('guard call.method == "saveFile" else'));
    expect(apple, contains('args?["path"]'));
    expect(apple, contains('args?["filename"]'));
    final dart = read('lib/core/services/attachment_controller.dart');
    expect(dart, contains(".invokeMethod<String>('saveFile', {"));
    expect(dart, contains("'path': file.path"));
    expect(dart, contains("'filename': filename"));
  });

  test('iOS export order: pendingResult, asCopy picker, delegate, present', () {
    final apple = read('apple/AresApple.swift');
    final saver = slice(
      apple,
      'private final class AresAttachmentSaver: NSObject {',
      '// MARK: - Channel Registration',
    );
    final ios = slice(saver, '#elseif os(iOS)', '#endif');
    // asCopy:false would move (not copy) the cached file out of the
    // cache; the export must copy, with the result parked first and the
    // delegate set before presentation so no callback can be missed.
    expect(ios, isNot(contains('asCopy: false')));
    inOrder(ios, [
      'private var pendingResult: FlutterResult?',
      'busy = true',
      'pendingResult = result',
      'stagingDirectory = staging',
      'UIDocumentPickerViewController(forExporting: [staged], asCopy: true)',
      'picker.delegate = self',
      'presenter.present(picker, animated: true) { [weak self, weak picker] in',
    ]);
    // Delegate callbacks settle through the one funnel, in order.
    final delegate = slice(
      apple,
      'extension AresAttachmentSaver: UIDocumentPickerDelegate,',
      '// MARK: - Channel Registration',
    );
    inOrder(delegate, [
      'UIAdaptivePresentationControllerDelegate',
      'presentationControllerDidDismiss(',
      'presentationController.presentedViewController === pendingPicker',
      'settle(nil, id: saveID)',
      'didPickDocumentsAt urls: [URL]',
      'guard controller === pendingPicker, let saveID = pendingSaveID else { return }',
      'settle(urls.first?.path, id: saveID)',
      'documentPickerWasCancelled',
      'guard controller === pendingPicker, let saveID = pendingSaveID else { return }',
      'settle(nil, id: saveID)',
    ]);
  });

  test('shared sanitizer, staging hardlink, settle funnel, presenter checks', () {
    final apple = read('apple/AresApple.swift');
    final saver = slice(
      apple,
      'private final class AresAttachmentSaver: NSObject {',
      '// MARK: - Channel Registration',
    );
    // One sanitizer, defined once, used by both platforms: macOS
    // panel name and iOS staging name. A second copy or a raw
    // filename reaching either surface fails here.
    expect('static func safeFilename'.allMatches(saver).length, 1);
    expect('Self.stagedFilename(filename, source: source)'.allMatches(saver).length, 2);
    expect(saver, isNot(contains('nameFieldStringValue = filename')));
    inOrder(saver, [
      'static func safeFilename(_ filename: String) -> String {',
      // Full bidi/zero-width set, every scalar: dropping any one
      // (e.g. U+200B or U+2060) must fail, not just U+202E.
      r'\u{00AD}\u{061C}\u{180E}\u{200B}\u{200C}\u{200D}\u{200E}\u{200F}',
      r'\u{202A}\u{202B}\u{202C}\u{202D}\u{202E}',
      r'\u{2060}\u{2061}\u{2062}\u{2063}\u{2064}',
      r'\u{2066}\u{2067}\u{2068}\u{2069}\u{FEFF}',
      'filename.unicodeScalars.filter { !bidiAndZeroWidth.contains(\$0) }',
      'CharacterSet(charactersIn: "/\\\\:")',
      '.union(.controlCharacters)',
      // Trim + strip leading dots until stable: a single pass
      // turns ". .hidden" into ".hidden" (dot-space-dot).
      'var previous: String',
      'repeat {',
      'previous = name',
      'name = name.trimmingCharacters(in: .whitespacesAndNewlines)',
      'while name.hasPrefix(".") {',
      'name.removeFirst()',
      'name = name.trimmingCharacters(in: .whitespacesAndNewlines)',
      '} while name != previous',
      'return "attachment"',
      'name.utf8.count > 180',
      'truncatingUTF8(name, maxBytes: 180)',
      '179 - ext.utf8.count',
    ]);
    expect('} while name != previous'.allMatches(saver).length, 1);
    // truncatingUTF8 body, not just its callsites: byte width per
    // scalar, strict > cap, break (never split/skip a scalar).
    final truncating = slice(
      saver,
      'private static func truncatingUTF8(_ value: String, maxBytes: Int) -> String {',
      'private static func isCachedFile',
    );
    inOrder(truncating, [
      'var result = ""',
      'var bytes = 0',
      'for scalar in value.unicodeScalars {',
      'let width = String(scalar).utf8.count',
      'if bytes + width > maxBytes {',
      'break',
      'result.unicodeScalars.append(scalar)',
      'bytes += width',
      'return result',
    ]);
    final mac = slice(saver, '#if os(macOS)', '#elseif os(iOS)');
    inOrder(mac, [
      'busy = true',
      'let settle: (Any?) -> Void = { [weak self] value in',
      'self?.busy = false',
      'panel.nameFieldStringValue = Self.stagedFilename(filename, source: source)',
      'settle(nil)',
      'settle(dest.path)',
      'settle(FlutterError(code: "write_failed"',
    ]);
    // busy is cleared only inside the macOS settle funnel.
    expect('busy = false'.allMatches(mac).length, 1);
    final ios = slice(saver, '#elseif os(iOS)', '#endif');
    // Presenter pre-check before busy/staging, hardlink staging
    // under the sanitized name with copy fallback, then present
    // with a completion check that settles on failure.
    inOrder(ios, [
      'guard let presenter = Self.topViewController(),',
      'presenter.view.window != nil',
      '!presenter.isBeingDismissed',
      'let staged = staging.appendingPathComponent(Self.stagedFilename(filename, source: source))',
      'try FileManager.default.linkItem(at: source, to: staged)',
      'try FileManager.default.copyItem(at: source, to: staged)',
      'let saveID = UUID()',
      'busy = true',
      'pendingResult = result',
      'stagingDirectory = staging',
      'pendingSaveID = saveID',
      'forExporting: [staged], asCopy: true',
      'pendingPicker = picker',
      'picker.presentationController?.delegate = self',
      'presenter.present(picker, animated: true) { [weak self, weak picker] in',
      'guard let self = self, self.pendingSaveID == saveID else { return }',
      'if picker?.presentingViewController == nil {',
      'self.settle(',
      'code: "unavailable"',
    ]);
    // Settle funnel is the only busy/pending/staging clear on iOS.
    final settle = slice(
      ios,
      'private func settle(_ value: Any?, id: UUID) {',
      'func saveFile(',
    );
    inOrder(settle, [
      'guard pendingSaveID == id else { return }',
      'pendingSaveID = nil',
      'pendingPicker = nil',
      'let callback = pendingResult',
      'pendingResult = nil',
      'busy = false',
      'stagingDirectory = nil',
      'try? FileManager.default.removeItem(at: staging)',
      'callback?(value)',
    ]);
    expect('busy = false'.allMatches(ios).length, 1);
    expect('pendingResult = nil'.allMatches(ios).length, 1);
    expect('pendingSaveID = nil'.allMatches(ios).length, 1);
    expect('pendingPicker = nil'.allMatches(ios).length, 1);
  });

  test('handler is bound to the retained saver and channel', () {
    final apple = read('apple/AresApple.swift');
    final channels = slice(
      apple,
      'final class AresAppleChannels {',
      '// MARK: - hermes:// deep links',
    );
    // Retained, not local: a local channel/saver would deallocate and
    // the handler (and pendingResult) would die with it.
    expect(
      channels,
      contains('private let attachmentSaveChannel: FlutterMethodChannel'),
    );
    expect(channels, contains('private let saver = AresAttachmentSaver()'));
    inOrder(channels, [
      'attachmentSaveChannel = FlutterMethodChannel(',
      'name: "$channel",',
      'binaryMessenger: messenger',
      'attachmentSaveChannel.setMethodCallHandler { [weak self] call, result in',
      'guard call.method == "saveFile" else',
      'let path = (args?["path"] as? String) ?? ""',
      'self.saver.saveFile(path: path, filename:',
      'result: result)',
    ]);
  });

  test('runner registration is retained behind a once-only guard', () {
    final scene = read('ios/Runner/SceneDelegate.swift');
    expect(scene, contains('private var aresChannels: AresAppleChannels?'));
    inOrder(scene, [
      'private func registerAresChannels() {',
      'guard aresChannels == nil,',
      'aresChannels = AresAppleChannels(messenger: controller.binaryMessenger)',
    ]);
    final app = read('macos/Runner/AppDelegate.swift');
    expect(app, contains('private var aresChannels: AresAppleChannels?'));
    // Once-only on BOTH paths: the async retry checks before calling,
    // and attachChannels itself guards before assigning (the sync path
    // reaches it unguarded otherwise), in that order, before the
    // tray/hotkey/deep-link attach that must also happen once.
    inOrder(app, [
      'private func registerAresChannels() {',
      'self.aresChannels == nil,',
      'self.attachChannels(controller)',
      'private func attachChannels(_ controller: FlutterViewController) {',
      'guard aresChannels == nil else { return }',
      'aresChannels = AresAppleChannels(messenger: controller.engine.binaryMessenger)',
      'desktopOS = AresDesktopOS(',
      'deepLinks.attach(messenger: controller.engine.binaryMessenger)',
    ]);
  });

  test('pbxproj build-file, file-ref and Sources IDs agree', () {
    for (final project in [
      'ios/Runner.xcodeproj/project.pbxproj',
      'macos/Runner.xcodeproj/project.pbxproj',
    ]) {
      final pbx = read(project);
      final build = RegExp(
        r'(\w{24}) /\* AresApple\.swift in Sources \*/ = \{isa = PBXBuildFile; '
        r'fileRef = (\w{24}) /\* AresApple\.swift \*/; \};',
      ).firstMatch(pbx);
      expect(build, isNotNull, reason: '$project build file');
      final buildId = build!.group(1)!;
      final refId = build.group(2)!;
      expect(
        pbx,
        contains(
          '$refId /* AresApple.swift */ = {isa = PBXFileReference; '
          'fileEncoding = 4; lastKnownFileType = sourcecode.swift; '
          'name = AresApple.swift; path = ../../apple/AresApple.swift;',
        ),
        reason: '$project file ref',
      );
      // Group membership and the Sources build phase use the same IDs.
      expect(pbx, contains('\t\t\t\t$refId /* AresApple.swift */,'));
      expect(
        pbx,
        contains('\t\t\t\t$buildId /* AresApple.swift in Sources */,'),
      );
    }
  });

  test('Dart invoke arguments are adjacent in one map', () {
    final dart = read('lib/core/services/attachment_controller.dart');
    expect(
      dart,
      contains(
        "const _attachmentSaveChannel = MethodChannel(\n  '$channel',\n);",
      ),
    );
    inOrder(dart, [
      '(channel ?? _attachmentSaveChannel)',
      ".invokeMethod<String>('saveFile', {",
      "'path': file.path,\n          'filename': filename,",
      '});',
    ]);
  });
}
