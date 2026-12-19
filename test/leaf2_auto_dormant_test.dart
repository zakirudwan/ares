// Dormant leaf coverage for Android Auto / Play gate (cluster G).
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/play_build.dart';
import 'package:hermes_android/core/services/phone_use_platform.dart';

void main() {
  test('play build drops screen categories only', () {
    final play = PhoneUsePlatform.supportedCategoriesFor(
      platform: TargetPlatform.android,
      playBuild: true,
    );
    expect(play, PhoneCategories.playSupportedSet);
    expect(play.contains(PhoneCategories.screenRead), isFalse);
    expect(play.contains(PhoneCategories.screenControl), isFalse);
    final full = PhoneUsePlatform.supportedCategoriesFor(
      platform: TargetPlatform.android,
      playBuild: false,
    );
    expect(full, PhoneCategories.allSet);
    expect(isPlayBuild, isFalse);
  });
}
