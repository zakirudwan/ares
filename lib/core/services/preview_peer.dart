import 'dart:convert';

import '../../src/rust/api/preview_barrier.dart' as rust_preview;

/// Rust preview plan failed or was malformed; never answer a preview
/// request from an unvalidated plan.
final class PreviewPeerPlanError extends StateError {
  PreviewPeerPlanError(super.message);
}

String _ffiSafe(String value) {
  final units = value.codeUnits;
  var changed = false;
  final out = <int>[];
  for (var i = 0; i < units.length; i++) {
    final u = units[i];
    if (u >= 0xd800 && u <= 0xdbff) {
      if (i + 1 < units.length &&
          units[i + 1] >= 0xdc00 &&
          units[i + 1] <= 0xdfff) {
        out.add(u);
        out.add(units[++i]);
      } else {
        out.add(0x21);
        changed = true;
      }
    } else if (u >= 0xdc00 && u <= 0xdfff) {
      out.add(0x21);
      changed = true;
    } else {
      out.add(u);
    }
  }
  return changed ? String.fromCharCodes(out) : value;
}

/// Inbound Desktop preview requests only. A page never receives this object
/// or a gateway request/reply callback. All responses are synchronous so a
/// late result cannot be routed onto a replacement socket or document.
class PreviewPeers {
  final _entries =
      <String, ({Object token, String profile, PreviewAnswer answer})>{};

  void Function() attach(String runtime, String profile, PreviewAnswer answer) {
    if (_entries.containsKey(runtime)) {
      throw StateError('Preview already shared');
    }
    final token = Object();
    _entries[runtime] = (token: token, profile: profile, answer: answer);
    return () {
      if (identical(_entries[runtime]?.token, token)) _entries.remove(runtime);
    };
  }

  void clear() => _entries.clear();
  Map<String, dynamic>? answer(
    String method,
    Map<String, dynamic> params, {
    required bool replayed,
  }) {
    final entry = _entries[params['session_id']];
    int number(String name, int fallback, int min, int max) {
      final value = params[name];
      return value is int ? value.clamp(min, max) : fallback;
    }

    final actionCode =
        replayed ||
            entry == null ||
            (params.containsKey('profile') &&
                params['profile'] != entry.profile)
        ? 0
        : method == 'preview.read'
        ? 1
        : method == 'preview.act'
        ? switch (params['action']) {
            'elements' => 2,
            'scroll' => 3,
            _ => 0,
          }
        : 0;
    final want = actionCode == 0
        ? const [0]
        : [
            actionCode,
            number('start', 0, 0, 2000000),
            number('count', 24000, 1, 24000),
            number('amount', 400, -1200, 1200),
          ];
    final List<int> plan;
    try {
      double numValue(String name) {
        final value = params[name];
        return value is int ? value.toDouble() : 0;
      }

      plan = rust_preview.previewAnswerPlan(
        replayed: replayed,
        method: _ffiSafe(method),
        hasEntry: entry != null,
        profilePresent: params.containsKey('profile'),
        profileMatches: entry != null && params['profile'] == entry.profile,
        action: params['action'] is String
            ? _ffiSafe(params['action'] as String)
            : '',
        startIsInt: params['start'] is int,
        start: numValue('start'),
        countIsInt: params['count'] is int,
        count: numValue('count'),
        amountIsInt: params['amount'] is int,
        amount: numValue('amount'),
      );
    } catch (e) {
      throw PreviewPeerPlanError('preview plan native failure: $e');
    }
    if (plan.length != want.length ||
        !List.generate(
          plan.length,
          (i) => plan[i] == want[i],
        ).every((e) => e)) {
      throw PreviewPeerPlanError('preview plan malformed');
    }
    if (actionCode == 0) return null;
    final result = entry!.answer(
      switch (actionCode) {
        1 => PreviewAction.read,
        2 => PreviewAction.elements,
        _ => PreviewAction.scroll,
      },
      start: want[1],
      count: want[2],
      amount: want[3],
      direction: params['to'] is String ? params['to'] as String : 'down',
    );
    return result == null ? null : {'value': jsonEncode(result)};
  }
}

enum PreviewAction { read, elements, scroll }

typedef PreviewAnswer =
    Map<String, dynamic>? Function(
      PreviewAction action, {
      required int start,
      required int count,
      required int amount,
      required String direction,
    });
