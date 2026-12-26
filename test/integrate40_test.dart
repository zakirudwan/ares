import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/services/remote_workspace.dart';

void main() {
  test('integrate40: kanban counts drop fractional/negative per-entry', () {
    final meta = KanbanBoardMeta.fromJson({
      'slug': 'b',
      'counts': {
        'running': -3,
        'ready': 2.9,
        'done': 20.0,
        'review': 0,
        'blocked': 9007199254740992,
        'triage': '3',
      },
    });
    expect(meta.counts, {'done': 20, 'review': 0});
    expect(meta.activeWorkCount, 0);
    final valid = KanbanBoardMeta.fromJson({
      'slug': 'b',
      'counts': {'running': 2, 'ready': 3},
    });
    expect(valid.counts, {'running': 2, 'ready': 3});
    expect(valid.activeWorkCount, 5);
  });

  test('integrate40: room counts drop fractional/negative per-entry', () {
    final status = RoomDriverStatus.fromJson({
      'counts': {
        'running': -3,
        'ready': 2.9,
        'done': 20.0,
        'review': 0,
        'blocked': 9007199254740992,
        'triage': '3',
      },
    });
    expect(status.counts, {'done': 20, 'review': 0});
    final valid = RoomDriverStatus.fromJson({
      'counts': {'running': 2, 'ready': 3},
    });
    expect(valid.counts, {'running': 2, 'ready': 3});
  });
}
