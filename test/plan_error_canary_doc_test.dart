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
}
