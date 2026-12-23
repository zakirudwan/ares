// Leaf ported from Ares v5.5.2, wired integrate16. MIT, Sam Russell and
// contributors (see upstream LICENSE).
// "Show chats that need you first" (PR #478): whether the sessions sidebar
// lifts chats waiting on an approval or an answer to the top of the default
// recent order and says why each one waits. Default OFF. Stored like the
// other NextGen switches and loaded by NextGenPreferences.load.
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

const ngSidebarAttentionFirstKey = 'nextgen_sidebar_attention_first';

/// Whether waiting chats are listed first with their reason. Default OFF.
final ValueNotifier<bool> nextGenSidebarAttentionFirst = ValueNotifier(false);

bool ngSidebarAttentionFirstEnabled(SharedPreferences prefs) {
  try {
    return prefs.getBool(ngSidebarAttentionFirstKey) ?? false;
  } catch (_) {
    return false;
  }
}

Future<void> ngSetSidebarAttentionFirst(
  SharedPreferences prefs,
  bool value,
) async {
  nextGenSidebarAttentionFirst.value = value;
  await prefs.setBool(ngSidebarAttentionFirstKey, value);
}

/// Stable partition: waiting rows first, relative order preserved in
/// both halves. Disabled (default) returns [rows] order unchanged.
List<T> ngAttentionFirstPartition<T>(
  List<T> rows,
  bool Function(T row) isWaiting, {
  required bool enabled,
}) {
  if (!enabled) return rows;
  final waiting = <T>[];
  final rest = <T>[];
  for (final row in rows) {
    (isWaiting(row) ? waiting : rest).add(row);
  }
  return [...waiting, ...rest];
}
