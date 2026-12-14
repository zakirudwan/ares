import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import '../../src/rust/api/bundle_registry.dart' as rust_br;

/// Rust portable-bundle plan failed/malformed. Fail-loud, fence callers.
final class PortableProfileBundlePlanError extends StateError {
  PortableProfileBundlePlanError(super.message);
}

T _brPlan<T>(T Function() call) {
  try {
    return call();
  } on PortableProfileBundlePlanError {
    rethrow;
  } catch (_) {
    throw PortableProfileBundlePlanError('portable bundle plan failed');
  }
}

bool _hasUnpairedSurrogate(String s) {
  final units = s.codeUnits;
  for (var i = 0; i < units.length; i++) {
    final c = units[i];
    if (c >= 0xd800 && c <= 0xdbff) {
      if (i + 1 >= units.length ||
          units[i + 1] < 0xdc00 ||
          units[i + 1] > 0xdfff) {
        return true;
      }
      i++;
    } else if (c >= 0xdc00 && c <= 0xdfff) {
      return true;
    }
  }
  return false;
}

int? _octal(String field) {
  final twin = int.tryParse(field.trim(), radix: 8);
  if (_hasUnpairedSurrogate(field)) return twin;
  final v = _brPlan(() => rust_br.bundleOctalPlan(field: field));
  if (v.isNaN) {
    // Decline sah hanya trim unicode/invalid/overflow.
    if (twin != null && !field.codeUnits.any((c) => c > 127)) {
      throw PortableProfileBundlePlanError('bundleOctalPlan decline');
    }
    return twin;
  }
  if (!v.isFinite || v != v.truncate() || v.abs() > 9007199254740992) {
    throw PortableProfileBundlePlanError('bundleOctalPlan payload');
  }
  if (v.toInt() != twin) {
    throw PortableProfileBundlePlanError('bundleOctalPlan payload');
  }
  return twin;
}

/// Portable sharing never forwards an opaque host archive to another operator.
/// Rebuild a new tar from explicitly reviewed, bounded regular text files.
/// In particular .env, auth, databases, logs, links, scripts and uploads do not
/// hitch a ride. Configuration and prose can still contain private information.
class PortableProfileBundle {
  const PortableProfileBundle._(this.profile, this.files, this.omitted);
  final String profile;
  final Map<String, String> files;
  final int omitted;

  /// Replace rather than append: review exactly one overlay, not an old
  /// desktop.json alongside the newly generated one.
  PortableProfileBundle withDesktop(String? desktop) {
    final next = Map.of(files)..remove('desktop.json');
    if (desktop != null) next['desktop.json'] = desktop;
    return PortableProfileBundle._(
      profile,
      Map.unmodifiable(next),
      omitted + (desktop == null && files.containsKey('desktop.json') ? 1 : 0),
    );
  }

  static const compressedLimit = 16 * 1024 * 1024,
      expandedLimit = 32 * 1024 * 1024;
  static Future<Uint8List> bounded(Stream<List<int>> input, int limit) async {
    final out = BytesBuilder(copy: false);
    await for (final chunk in input) {
      final over = out.length + chunk.length > limit;
      if (limit.abs() <= 9007199254740992) {
        final code = _brPlan(
          () => rust_br.bundleBoundedCode(
            current: out.length.toDouble(),
            chunk: chunk.length.toDouble(),
            limit: limit.toDouble(),
          ),
        );
        if (code != (over ? 1 : 0)) {
          throw PortableProfileBundlePlanError('bundleBoundedCode payload');
        }
      }
      if (over) {
        throw const FormatException('Archive exceeds limit');
      }
      out.add(chunk);
    }
    return out.takeBytes();
  }

  static bool _shareable(String rel) {
    final twin =
        const {
          'SOUL.md',
          'config.yaml',
          'profile.yaml',
          'desktop.json',
          'cron/jobs.json',
        }.contains(rel) ||
        rel.startsWith('skills/') && rel.endsWith('.md');
    if (_hasUnpairedSurrogate(rel)) return twin;
    final code = _brPlan(() => rust_br.bundleShareableCode(rel: rel));
    if (code != (twin ? 1 : 0)) {
      throw PortableProfileBundlePlanError('bundleShareableCode payload');
    }
    return twin;
  }

  static Future<PortableProfileBundle> inspect(Uint8List bytes) async {
    if (bytes.isEmpty || bytes.length > compressedLimit) {
      throw const FormatException('Archive exceeds limit');
    }
    Stream<List<int>> chunks() async* {
      for (var offset = 0; offset < bytes.length; offset += 4096) {
        yield Uint8List.sublistView(
          bytes,
          offset,
          (offset + 4096).clamp(0, bytes.length),
        );
      }
    }

    final tar = await bounded(gzip.decoder.bind(chunks()), expandedLimit);
    var pos = 0, headers = 0, omitted = 0, skipNext = false, ended = false;
    String? root;
    final files = <String, String>{};
    while (pos + 512 <= tar.length) {
      final start = pos;
      final header = Uint8List.sublistView(tar, start, start + 512);
      pos += 512;
      if (header.every((b) => b == 0)) {
        ended = true;
        break;
      }
      if (++headers > 4096) {
        throw const FormatException('Too many archive members');
      }
      String field(int at, int length) => latin1.decode(
        header.sublist(at, at + length).takeWhile((b) => b != 0).toList(),
      );
      final expected = _octal(field(148, 8));
      final twinSum = header.indexed.fold<int>(
        0,
        (s, p) => s + (p.$1 >= 148 && p.$1 < 156 ? 32 : p.$2),
      );
      final sum = _brPlan(() => rust_br.bundleHeaderSum(header: header));
      if (sum != twinSum) {
        throw PortableProfileBundlePlanError('bundleHeaderSum payload');
      }
      if (sum != expected) {
        throw const FormatException('Invalid archive header');
      }
      final size = _octal(field(124, 12));
      if (size == null || size < 0 || pos + size > tar.length) {
        throw const FormatException('Invalid member length');
      }
      final content = Uint8List.sublistView(tar, pos, pos + size);
      pos += ((size + 511) ~/ 512) * 512;
      final kind = field(156, 1);
      final kindTwin = switch (kind) {
        'x' => 1,
        'g' => 2,
        'L' || 'K' => 3,
        '5' => 4,
        _ => 0,
      };
      final kindCode = _brPlan(() => rust_br.bundleKindCode(kind: kind));
      if (kindCode != kindTwin) {
        throw PortableProfileBundlePlanError('bundleKindCode payload');
      }
      if (kindCode == 1) {
        // Python tarfile emits a per-member PAX timestamp. Refuse attributes
        // that could change path/size/type interpretation instead of passing on
        // the header to another tar implementation.
        final paxText = latin1.decode(content);
        final paxBad =
            size > 4096 ||
            !RegExp(
              r'^(?:[0-9]+ (?:mtime|atime|ctime)=-?[0-9]+(?:\.[0-9]+)?\n)+$',
            ).hasMatch(paxText);
        final paxCode = _brPlan(
          () => rust_br.bundlePaxCode(size: size.toDouble(), content: paxText),
        );
        if (paxCode != (paxBad ? 0 : 1)) {
          throw PortableProfileBundlePlanError('bundlePaxCode payload');
        }
        if (paxBad) {
          throw const FormatException('Unsupported archive metadata');
        }
        continue;
      }
      if (kindCode == 2) {
        throw const FormatException('Unsupported global metadata');
      }
      if (kindCode == 3) {
        skipNext = true;
        continue;
      }
      if (skipNext) {
        omitted++;
        skipNext = false;
        continue;
      }
      if (kindCode == 4) continue;
      final prefix = field(345, 155);
      final name = '${prefix.isEmpty ? '' : '$prefix/'}${field(0, 100)}';
      final parts = name.split('/');
      final pathValid =
          parts.length >= 2 &&
          RegExp(r'^[a-z0-9][a-z0-9_-]{0,63}$').hasMatch(parts.first) &&
          parts
              .skip(1)
              .every(
                (p) => RegExp(r'^[A-Za-z0-9_-][A-Za-z0-9_.-]*$').hasMatch(p),
              );
      if (!pathValid) {
        // Plan tetap divalidasi exact sebelum omit.
        if (!_hasUnpairedSurrogate(name)) {
          final plan = _brPlan(
            () => rust_br.bundlePathPlan(
              name: name,
              kind: kind,
              size: size.toDouble(),
            ),
          );
          final decline =
              plan.length == 1 &&
              plan[0] == '-1' &&
              name.codeUnits.any((c) => c > 127);
          if (!decline && !(plan.length == 1 && plan[0] == '0')) {
            throw PortableProfileBundlePlanError('bundlePathPlan payload');
          }
        }
        omitted++;
        continue;
      }
      final rootCandidate = parts.first;
      final relative = parts.skip(1).join('/');
      final accept =
          {'', '0'}.contains(kind) &&
          _shareable(relative) &&
          name.length < 100 &&
          size <= 1024 * 1024;
      if (!_hasUnpairedSurrogate(name)) {
        final plan = _brPlan(
          () => rust_br.bundlePathPlan(
            name: name,
            kind: kind,
            size: size.toDouble(),
          ),
        );
        if (plan.length == 1 && plan[0] == '-1') {
          if (!name.codeUnits.any((c) => c > 127)) {
            throw PortableProfileBundlePlanError('bundlePathPlan decline');
          }
        } else if (plan.length != 4 ||
            plan[0] != '1' ||
            plan[1] != rootCandidate ||
            plan[2] != relative ||
            plan[3] != (accept ? '1' : '0')) {
          throw PortableProfileBundlePlanError('bundlePathPlan payload');
        }
      }
      root ??= rootCandidate;
      if (rootCandidate != root) {
        throw const FormatException('Mixed profile roots');
      }
      if (!accept) {
        omitted++;
        continue;
      }
      if (files.containsKey(relative)) {
        throw const FormatException('Duplicate member');
      }
      final value = utf8.decode(content);
      if (value.contains('\x00')) {
        omitted++;
        continue;
      }
      files[relative] = value;
    }
    if (!ended || root == null || files.isEmpty) {
      throw const FormatException('No portable profile files');
    }
    return PortableProfileBundle._(root, Map.unmodifiable(files), omitted);
  }

  Uint8List encode(Set<String> reviewed) {
    if (reviewed.isEmpty || !files.keys.toSet().containsAll(reviewed)) {
      throw const FormatException('Select reviewed files');
    }
    final archive = Archive();
    for (final rel in reviewed) {
      archive.addFile(ArchiveFile.string('$profile/$rel', files[rel]!));
    }
    final bytes = Uint8List.fromList(
      gzip.encode(TarEncoder().encodeBytes(archive)),
    );
    if (bytes.length > compressedLimit) {
      throw const FormatException('Archive exceeds limit');
    }
    return bytes;
  }
}
