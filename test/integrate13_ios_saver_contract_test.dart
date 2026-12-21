// Integrate13 iOS saver contract pin (apple/AresApple.swift).
// Swift is not compiled on this VM, so this pins the contract
// structurally: swipe-dismiss settles through the single funnel,
// the fallback filename keeps the source extension, and the
// mimeType decision is explicit. Behaviour proof needs an iOS
// build/device, which stays unproven here.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final swift = File('apple/AresApple.swift').readAsStringSync();

  test('presentationControllerDidDismiss settles via the funnel', () {
    expect(swift, contains('UIAdaptivePresentationControllerDelegate'));
    expect(swift, contains('picker.presentationController?.delegate = self'));
    final start = swift.indexOf('func presentationControllerDidDismiss');
    expect(start, greaterThanOrEqualTo(0));
    final body = swift.substring(start, start + 600);
    expect(body, contains('presentedViewController === pendingPicker'));
    expect(body, contains('settle(nil, id: saveID)'));
  });

  test('settle is the single funnel clearing pending state', () {
    // Only settle() may clear pendingResult/pendingSaveID or invoke
    // the parked callback: pick, cancel and swipe-dismiss all
    // route through it, so the Dart future completes exactly once.
    expect('pendingResult = nil'.allMatches(swift).length, 1);
    expect('pendingSaveID = nil'.allMatches(swift).length, 1);
    expect('callback?(value)'.allMatches(swift).length, 1);
    expect(swift, contains('settle(urls.first?.path, id: saveID)'));
    expect(swift, contains('settle(nil, id: saveID)'));
  });

  test('fallback filename keeps source extension attachment.<ext>', () {
    expect(swift, contains('static func stagedFilename'));
    expect(swift, contains('return "attachment." + ext'));
    expect(swift, contains('source.pathExtension.lowercased()'));
    expect(
      swift,
      contains('Self.stagedFilename(filename, source: source)'),
    );
    // Empty filename reaches the saver empty so the fallback can
    // trigger; it is not pre-replaced with bare "attachment".
    expect(swift, isNot(contains('filename.isEmpty ? "attachment"')));
  });

  test('mimeType decision is an explicit contract comment', () {
    expect(swift, contains('Apple deliberately ignores it'));
    expect(swift, contains('must never override that extension'));
    final dart = File(
      'lib/core/services/attachment_controller.dart',
    ).readAsStringSync();
    expect(dart, contains("'mimeType': mimeType ?? 'application/octet-stream'"));
  });
}
