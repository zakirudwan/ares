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
