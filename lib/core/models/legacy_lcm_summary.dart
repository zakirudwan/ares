import '../../src/rust/api/legacy_lcm.dart' as rust_lcm;

/// Rust plan disagreed with the exact Dart twin or native call failed.
final class LegacyLcmPlanError extends StateError {
  LegacyLcmPlanError(super.message);
}

bool _lcmLoneSurrogate(String value) {
  final units = value.codeUnits;
  for (var i = 0; i < units.length; i++) {
    final unit = units[i];
    if (unit >= 0xD800 && unit <= 0xDBFF) {
      if (i + 1 >= units.length ||
          units[i + 1] < 0xDC00 ||
          units[i + 1] > 0xDFFF) {
        return true;
      }
      i++;
    } else if (unit >= 0xDC00 && unit <= 0xDFFF) {
      return true;
    }
  }
  return false;
}

T _lcmPlan<T>(T Function() call) {
  try {
    return call();
  } on LegacyLcmPlanError {
    rethrow;
  } catch (_) {
    throw LegacyLcmPlanError('legacy lcm plan failed');
  }
}

bool _lcmNonAscii(String body) => body.codeUnits.any((unit) => unit >= 128);

/// Compatibility recognition for unannotated LCM context-assembly rows.
/// This is a display heuristic, not proof of authorship. Match the complete
/// producer envelope, never an arbitrary summary-looking prefix or long reply.
abstract final class LegacyLcmSummary {
  static const _objective =
      '[Current user objective preserved from compacted history]';
  static final _header = RegExp(
    r'^\[(Recent|Session Arc|Durable|Depth-[0-9]+) Summary '
    r'\(d(0|[1-9][0-9]*), node [1-9][0-9]*\)\]$',
  );

  static bool _isHeader(String line) {
    final match = _header.firstMatch(line);
    if (match == null) return false;
    final depth = match.group(2)!;
    final label = switch (depth) {
      '0' => 'Recent',
      '1' => 'Session Arc',
      '2' => 'Durable',
      _ => 'Depth-$depth',
    };
    return match.group(1) == label;
  }

  static bool _isSeparator(List<String> lines, int index) =>
      index + 2 < lines.length &&
      lines[index].isEmpty &&
      lines[index + 1] == '---' &&
      lines[index + 2].isEmpty;

  /// When the body starts with a complete summary envelope followed by
  /// non-summary content (a merged assistant tail), returns (envelope, tail).
  /// Returns null for pure envelopes (use [matches]) or non-summary bodies.
  static (String, String)? splitEnvelope(String body) {
    final want = _splitDart(body);
    if (_lcmLoneSurrogate(body)) return want;
    final plan = _lcmPlan(() => rust_lcm.legacyLcmSplitPlan(body: body));
    if (plan.length == 1 && plan.first.isEmpty) {
      if (!_lcmNonAscii(body)) {
        throw LegacyLcmPlanError('split decline without trigger');
      }
      return want;
    }
    if (plan.isEmpty) {
      if (want != null) {
        throw LegacyLcmPlanError('split plan mismatch');
      }
      return null;
    }
    if (plan.length != 2 ||
        want == null ||
        plan[0] != want.$1 ||
        plan[1] != want.$2) {
      throw LegacyLcmPlanError('split plan mismatch');
    }
    return want;
  }

  static (String, String)? _splitDart(String body) {
    if (!body.startsWith('[Recent Summary (') &&
        !body.startsWith('[Session Arc Summary (') &&
        !body.startsWith('[Durable Summary (') &&
        !body.startsWith('[Depth-') &&
        !body.startsWith('$_objective\n') &&
        !body.startsWith('$_objective\r\n')) {
      return null;
    }
    if (_matchesDart(body)) return null; // pure envelope, no split needed
    final normalized = body.replaceAll('\r\n', '\n');
    final lines = normalized.split('\n');
    var index = 0;
    if (lines.first == _objective) {
      index = 2;
      while (index + 3 < lines.length &&
          !(_isSeparator(lines, index) && _isHeader(lines[index + 3]))) {
        index++;
      }
      index += 3;
    }
    if (index >= lines.length || !_isHeader(lines[index])) return null;
    var hasContent = false;
    for (index++; index < lines.length; index++) {
      final line = lines[index];
      if (line.startsWith('[Expand for details: ') && line.endsWith(']')) {
        if (!hasContent) return null;
        // If followed by another frame, keep scanning (multi-frame envelope).
        if (_isSeparator(lines, index + 1) &&
            index + 4 < lines.length &&
            _isHeader(lines[index + 4])) {
          index += 4;
          hasContent = false;
          continue;
        }
        // Envelope boundary: everything up to here is the summary.
        final envelope = lines.sublist(0, index + 1).join('\n');
        final tail = lines.sublist(index + 1).join('\n').trim();
        if (tail.isEmpty) return null;
        return (envelope, tail);
      } else if (line.trim().isNotEmpty) {
        hasContent = true;
      }
    }
    return null;
  }

  static bool matches(String body) {
    final want = _matchesDart(body);
    if (_lcmLoneSurrogate(body)) return want;
    final code = _lcmPlan(() => rust_lcm.legacyLcmMatchesCode(body: body));
    if (code == -1) {
      if (!_lcmNonAscii(body)) {
        throw LegacyLcmPlanError('matches decline without trigger');
      }
      return want;
    }
    if (code != (want ? 1 : 0)) {
      throw LegacyLcmPlanError('matches code mismatch');
    }
    return want;
  }

  static bool _matchesDart(String body) {
    // Avoid splitting ordinary large messages. Line-ending normalisation is
    // local to recognition; BackgroundReport retains the exact original body.
    if (!body.startsWith('[Recent Summary (') &&
        !body.startsWith('[Session Arc Summary (') &&
        !body.startsWith('[Durable Summary (') &&
        !body.startsWith('[Depth-') &&
        !body.startsWith('$_objective\n') &&
        !body.startsWith('$_objective\r\n')) {
      return false;
    }
    final lines = body.replaceAll('\r\n', '\n').split('\n');
    var index = 0;
    if (lines.first == _objective) {
      // LCM may prepend the omitted user objective to its summary group. It is
      // scaffolding only when followed by a complete summary envelope.
      index = 2;
      while (index + 3 < lines.length &&
          !(_isSeparator(lines, index) && _isHeader(lines[index + 3]))) {
        index++;
      }
      index += 3;
    }
    if (index >= lines.length || !_isHeader(lines[index])) return false;
    var hasContent = false;
    for (index++; index < lines.length; index++) {
      final line = lines[index];
      if (line.startsWith('[Expand for details: ') && line.endsWith(']')) {
        if (!hasContent) return false;
        if (index == lines.length - 1) return true;
        // Stop at the complete frame: a real human tail must not be swallowed.
        if (!_isSeparator(lines, index + 1) ||
            index + 4 >= lines.length ||
            !_isHeader(lines[index + 4])) {
          return false;
        }
        index += 4;
        hasContent = false;
      } else if (line.trim().isNotEmpty) {
        hasContent = true;
      }
    }
    return false;
  }
}
