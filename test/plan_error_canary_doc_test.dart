import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// Source-contract pins (integrate64): with a correct Rust plan these
// canary errors cannot be triggered through the public APIs, so the
// rethrow sites and their documentation are pinned against the source.
// Storage/parse failures degrade; plan errors deliberately propagate.
void main() {
  void pin(String path, String snippet, int count) {
    final source = File(path).readAsStringSync();
    expect(
      snippet.allMatches(source).length,
      count,
      reason: '$path rethrow sites',
    );
    expect(
      source.contains('deliberately propagates') ||
          source.contains('deliberately\n/// propagates'),
      isTrue,
      reason: path,
    );
  }

  test('activity_feed plan error propagates, documented', () {
    pin(
      'lib/core/utils/activity_feed.dart',
      'on ActivityFeedPlanError {\n    rethrow;',
      1,
    );
    final source = File('lib/core/utils/activity_feed.dart').readAsStringSync();
    expect(source, isNot(contains('instead of\n/// throwing')));
  });

  test('model_picker_visibility plan error propagates, documented', () {
    pin(
      'lib/core/services/model_picker_visibility.dart',
      'on _MpvPlanError {\n      rethrow;',
      3,
    );
  });

  test('projects_root_preference plan error propagates, documented', () {
    final source = File(
      'lib/core/services/projects_root_preference.dart',
    ).readAsStringSync();
    expect(
      'on ProjectsRootPlanError {\n    rethrow;'.allMatches(source).length +
          'on ProjectsRootPlanError {\n      rethrow;'
              .allMatches(source)
              .length,
      2,
    );
    expect(source, contains('deliberately propagates'));
  });

  test('provider_oauth_flow_store plan errors propagate, documented', () {
    final source = File(
      'lib/core/services/provider_oauth_flow_store.dart',
    ).readAsStringSync();
    expect(
      'on OAuthFlowPlanError {\n    rethrow;'.allMatches(source).length +
          'on OAuthFlowPlanError {\n      rethrow;'.allMatches(source).length +
          'on OAuthFlowPlanError {\n        rethrow;'.allMatches(source).length,
      3,
    );
    expect(
      source,
      contains(
        'on OAuthUrlPlanError {\n'
        '      // Plan failure must not delete the pending flow as if corrupt.\n'
        '      rethrow;',
      ),
    );
    expect(source, contains('deliberately\n  /// propagate'));
  });

  test('bot_sections plan error propagates, documented', () {
    pin(
      'lib/core/services/bot_sections.dart',
      'on BotSectionsPlanError {\n      rethrow;',
      1,
    );
  });

  test('shortcuts_store plan error propagates, documented', () {
    final source = File(
      'lib/core/services/shortcuts_store.dart',
    ).readAsStringSync();
    expect(
      'on _ScPlanError {\n    rethrow;'.allMatches(source).length +
          'on _ScPlanError {\n      rethrow;'.allMatches(source).length,
      2,
    );
    expect(source, contains('deliberately propagates'));
  });

  test('connection_manager plan error propagates, documented', () {
    final source = File(
      'lib/core/services/connection_manager.dart',
    ).readAsStringSync();
    expect(
      'on _CmPlanError {\n      rethrow;'.allMatches(source).length +
          'on _CmPlanError {\n          rethrow;'.allMatches(source).length,
      3,
    );
    expect(source, contains('deliberately propagates'));
    expect(source, contains('private plan error'));
    expect(
      source,
      contains('cannot\n  /// be caught by name outside this library'),
    );
    expect(source, contains('catching generically\n  /// may still fall back'));
    expect(source, isNot(contains('must stay loud')));
    expect(source, isNot(contains('Any failure means')));
    final rust = File('rust/src/api/connection_manager.rs').readAsStringSync();
    expect(rust, isNot(contains('originals as fallback')));
    expect(rust, isNot(contains('Dart original decides')));
    expect(rust, contains('fail-loud plan error'));
  });

  test('inline_embeds plan error propagates, documented', () {
    final source = File(
      'lib/core/presentation/inline_embeds.dart',
    ).readAsStringSync();
    expect('on _IemPlanError {\n    rethrow;'.allMatches(source).length, 3);
    expect(source, contains('deliberately propagates'));
    expect(source, contains('private plan error'));
    expect(
      source,
      contains('itself plan-gated, not\n/// a plan-free fallback'),
    );
    expect(source, isNot(contains('any native-library failure')));
    final rust = File('rust/src/api/inline_embeds.rs').readAsStringSync();
    expect(rust, isNot(contains('declines to the Dart original')));
    expect(rust, contains('fail-loud plan error'));
  });

  test('speech plan error throws, header documented', () {
    final dart = File('lib/core/utils/speech_text.dart').readAsStringSync();
    expect('throw SpeechTextPlanError('.allMatches(dart).length, 2);
    final rust = File('rust/src/api/speech.rs').readAsStringSync();
    expect(rust, isNot(contains('Any failure falls back')));
    expect(rust, contains('fail-loud plan error'));
    expect(rust, contains('it does not fall back to\n//! the Dart original'));
    expect(rust, contains('catching\n//! generically may still fall back'));
  });

  test('media plan error throws, header documented', () {
    final dart = File('lib/core/utils/media_tags.dart').readAsStringSync();
    expect('throw MediaTagsPlanError('.allMatches(dart).length, 4);
    final rust = File('rust/src/api/media.rs').readAsStringSync();
    expect(rust, isNot(contains('Any failure')));
    expect(rust, isNot(contains('falls back to the Dart original')));
    expect(rust, contains('fail-loud plan error'));
    expect(rust, contains('it\n//! does not fall back to the Dart original'));
    expect(rust, contains('caller catching generically may still fall back'));
  });

  test('model_picker plan error throws, header documented', () {
    final dart = File(
      'lib/core/services/model_picker_visibility.dart',
    ).readAsStringSync();
    expect('throw _MpvPlanError'.allMatches(dart).length, 8);
    final rust = File('rust/src/api/model_picker.rs').readAsStringSync();
    expect(rust, isNot(contains('original expressions as fallback')));
    expect(rust, contains('fail-loud plan error'));
    expect(rust, contains('it does not fall back to\n//! a Dart original'));
    expect(rust, contains('catching\n//! generically may still fall back'));
    expect(rust, contains('legitimate "none" value, not a decline'));
  });

  test('bot_sections plan error throws, header documented', () {
    final dart = File('lib/core/services/bot_sections.dart').readAsStringSync();
    expect('throw BotSectionsPlanError'.allMatches(dart).length, 8);
    final rust = File('rust/src/api/bot_sections.rs').readAsStringSync();
    expect(rust, isNot(contains('original expressions as fallback')));
    expect(rust, isNot(contains('a lone `-1` / `None`')));
    expect(rust, contains('fail-loud plan error'));
    expect(rust, contains('it does not fall back\n//! to the Dart original'));
    expect(rust, contains('catching\n//! generically may still fall back'));
    expect(rust, contains('A lone `-1`\n//! decline'));
  });
}
