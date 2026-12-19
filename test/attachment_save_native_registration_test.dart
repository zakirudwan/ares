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
}
