// Dormant leaf coverage for Discover/genui models (no production wiring).
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/capabilities/discover_operation_models.dart';
import 'package:hermes_android/nextgen/data/discover/discover_categories.dart';
import 'package:hermes_android/nextgen/data/discover/discover_models.dart';
import 'package:hermes_android/nextgen/data/discover/discover_ranking.dart';
import 'package:hermes_android/nextgen/ui/install_progress_bar.dart';

DiscoverItem _item(DiscoverDirectoryKind kind) => DiscoverItem(
  id: 'x',
  name: 'x',
  title: 'X',
  summary: '',
  description: '',
  kind: kind,
  directory: DiscoverDirectory.hermesCatalogue,
  tier: DiscoverTier.unknown,
  installRequest: const DiscoverPluginInstallRequest('x'),
  categories: const {DiscoverCategory.coding},
);

void main() {
  test('humaniseDiscoverName takes last segment and title-cases', () {
    expect(humaniseDiscoverName('owner/my-cool_skill'), 'My Cool Skill');
    expect(humaniseDiscoverName('  '), '');
  });

  test('DiscoverOperation.fromJson fails closed to outcomeUnknown', () {
    final op = DiscoverOperation.fromJson({'stage': 'bogus', 'keyId': 'k'});
    expect(op.stage, DiscoverOperationStage.outcomeUnknown);
    expect(op.keyId, 'k');
    expect(op.missingEnv, isEmpty);
  });

  test('DiscoverOperation.fromJson caps and fails closed on bad types', () {
    final op = DiscoverOperation.fromJson({
      'keyId': 'k' * 5000,
      'itemName': {'nested': 'map'},
      'verb': 'rm-rf',
      'stage': 'ready',
      'updatedAtMs': 'not-a-number',
      'source': ['list'],
      'error': 42,
      'enabled': 'yes',
      'missingEnv': 'not-a-list',
      'missingDependencies': [
        for (var i = 0; i < 200; i++) 'dep-$i-${'x' * 500}',
        7,
        null,
      ],
    });
    expect(op.keyId.length, 256);
    expect(op.itemName, isEmpty, reason: 'maps are not stringified');
    expect(
      op.verb,
      '',
      reason: 'unknown verb decodes neutral, never a real action',
    );
    expect(op.updatedAtMs, 0);
    expect(op.source, isEmpty);
    expect(op.error, isNull);
    expect(op.enabled, isFalse);
    expect(op.missingEnv, isEmpty);
    expect(op.missingDependencies.length, 64);
    expect(op.missingDependencies.first.length, 256);

    final clamped = DiscoverOperation.fromJson({
      'stage': 'installing',
      'updatedAtMs': -5,
      'error': 'e' * 5000,
    });
    expect(clamped.updatedAtMs, 0);
    expect(clamped.error!.length, 1024);
    expect(clamped.blocksMutation, isTrue);
    final huge = DiscoverOperation.fromJson({'updatedAtMs': 99999999999999});
    expect(huge.updatedAtMs, 4102444800000);
    expect(huge.stage, DiscoverOperationStage.outcomeUnknown);
    expect(huge.blocksMutation, isTrue);
  });

  test('DiscoverOperation verb: only install/update/uninstall survive', () {
    for (final verb in ['install', 'update', 'uninstall']) {
      expect(DiscoverOperation.fromJson({'verb': verb}).verb, verb);
    }
    for (final bad in <Map<String, dynamic>>[
      {'verb': 'rm-rf'},
      {'verb': 'INSTALL'},
      {'verb': ''},
      {'verb': 42},
      {},
    ]) {
      expect(
        DiscoverOperation.fromJson(bad).verb,
        '',
        reason: 'unknown verb must stay neutral: $bad',
      );
    }
  });

  test('filter and classify are pure leaf logic', () {
    expect(
      matchesDiscoverFilter(
        _item(DiscoverDirectoryKind.skill),
        kind: DiscoverDirectoryKind.skill,
      ),
      isTrue,
    );
    expect(
      matchesDiscoverFilter(
        _item(DiscoverDirectoryKind.skill),
        kind: DiscoverDirectoryKind.plugin,
      ),
      isFalse,
    );
    expect(
      classifyDiscoverCategories(directory: DiscoverDirectory.browseSh),
      contains(DiscoverCategory.browser),
    );
    expect(const NgInstallBar(label: 'x', fraction: 0.5), isA<NgInstallBar>());
  });
}
