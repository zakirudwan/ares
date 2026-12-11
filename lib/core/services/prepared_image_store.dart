import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../models/attachment_draft.dart';
import '../models/connection.dart';
import 'attachment_draft_service.dart';
import 'hermes_sign_in.dart';
import 'mobile_push_service.dart';
import '../../src/rust/api/prepared_image_store.dart' as rust_pis;
import '../../src/rust/frb_generated.dart' show RustLib;

bool _pisNativeFailed = false;
void _pisNoteFailure(Object error) {
  if (_pisNativeFailed) return;
  _pisNativeFailed = true;
  if (!error.toString().contains('not been initialized')) return;
  RustLib.init()
      .then((_) {
        _pisNativeFailed = false;
      })
      .catchError((Object e) {
        if (e.toString().contains('twice')) _pisNativeFailed = false;
      });
}

/// Rust plan code validated to 0..max before any side effect; decline (-1),
/// out-of-range, or a native failure runs the verbatim Dart fallback lazily.
int _pisPlan(Object Function() call, int Function() fallback, int max) {
  if (_pisNativeFailed) return fallback();
  try {
    final v = call();
    final code = v is int ? v : (v as dynamic).toInt() as int;
    return code >= 0 && code <= max ? code : fallback();
  } catch (e) {
    _pisNoteFailure(e);
    return fallback();
  }
}

/// Local journal, not an outbox. Nothing here can send to a gateway. Only the
/// exact occurrences installed by Restore may adopt a frozen request.
enum PreparedImageTransport { classicRefs, nextgenCanonical, nextgenPending }

final class PreparedImageTarget {
  PreparedImageTarget(
    SavedConnection connection,
    String session,
    this.transport,
  ) : key = sha256
          .convert(
            utf8.encode(
              jsonEncode([
                MobilePushService.binding(connection),
                _principal(connection),
                session,
                transport.name,
              ]),
            ),
          )
          .toString();
  final String key;
  final PreparedImageTransport transport;

  static String? _principal(SavedConnection connection) {
    final url = connection.singleLoginUrl;
    final session = url == null
        ? null
        : HermesSignInVault.instance.sessionFor(url);
    final plan = _pisPlan(
      () => rust_pis.pisPrincipalPlan(
        hasUrl: url != null,
        hasSession: url != null && session != null,
        userIdNonempty:
            url != null &&
            session != null &&
            session.userId?.isNotEmpty == true,
        includeToken: url != null && session?.userId?.isNotEmpty != true,
      ),
      () => url == null ? 0 : (session?.userId?.isNotEmpty != true ? 2 : 1),
      2,
    );
    if (plan == 0) return null;
    // A rotating unidentifiable login misses an old draft rather than lending
    // it to another principal. Only the outer digest is persisted.
    return jsonEncode([
      session?.provider,
      session?.userId,
      if (plan == 2) session?.accessToken,
    ]);
  }
}

class PreparedImageException implements Exception {
  const PreparedImageException();
  @override
  String toString() => 'Could not verify the prepared image draft.';
}

class PreparedImageEntry {
  PreparedImageEntry._(
    this._dir,
    this.target,
    this.id,
    this.text,
    this.prompt,
    this.wireImages,
    this._images,
    this.created,
    this.copyOnly,
  );
  final Directory _dir;
  final PreparedImageTarget target;
  final String id, text, prompt;
  final List<Map<String, String>> wireImages;
  final List<Map<String, dynamic>> _images;
  final DateTime created;
  final bool copyOnly;
  int get imageCount => _images.length;
}

/// Transport hooks sit at the real RPC boundary. A pending-images gateway
/// holds images as mutable session state; its ID is never reusable. A legacy
/// fallback is marked *before* the identityless call, including on ACK loss.
class PreparedImageAttempt {
  PreparedImageAttempt(this.entry, {this.adopted = false});
  final PreparedImageEntry entry;
  final bool adopted;
  String get id => entry.id;
  bool _legacy = false;

  Future<void> beforeLegacy() async {
    if (_pisPlan(
          () => rust_pis.pisBeforeLegacy(
            adopted: adopted,
            legacy: !adopted && _legacy,
          ),
          () => adopted || _legacy ? 0 : 1,
          1,
        ) ==
        0) {
      throw const PreparedImageException();
    }
    await File('${entry._dir.path}/legacy').writeAsString('1', flush: true);
    _legacy = true;
  }

  Future<void> receipt(Object? result, String sessionId) async {
    // The RPC id correlates this reply to this submission. Canonical Hermes
    // mints a separate admission_id; it does not echo the submission UUID.
    final ref = result is Map ? result['ref'] : null;
    final refMap = ref is Map ? ref : null;
    final resultMap = result is Map ? result : null;
    final sessionEq = refMap != null && refMap['session_id'] == sessionId;
    final profileIsString = sessionEq && refMap['profile_id'] is String;
    final profileNonempty =
        profileIsString && (refMap['profile_id'] as String).isNotEmpty;
    final canonicalResultIsMap = profileNonempty && resultMap != null;
    final admissionIsString =
        canonicalResultIsMap && resultMap['admission_id'] is String;
    final admissionNonempty =
        admissionIsString && (resultMap['admission_id'] as String).isNotEmpty;
    final sequenceIsInt = admissionNonempty && resultMap['sequence'] is int;
    final canonical =
        _pisPlan(
          () => rust_pis.pisCanonical(
            refIsMap: refMap != null,
            sessionEq: sessionEq,
            profileIsString: profileIsString,
            profileNonempty: profileNonempty,
            resultIsMap: canonicalResultIsMap,
            admissionIsString: admissionIsString,
            admissionNonempty: admissionNonempty,
            sequenceIsInt: sequenceIsInt,
            epochIsInt: sequenceIsInt && resultMap['authority_epoch'] is int,
          ),
          () =>
              ref is Map &&
                  ref['session_id'] == sessionId &&
                  ref['profile_id'] is String &&
                  (ref['profile_id'] as String).isNotEmpty &&
                  result is Map &&
                  result['admission_id'] is String &&
                  (result['admission_id'] as String).isNotEmpty &&
                  result['sequence'] is int &&
                  result['authority_epoch'] is int
              ? 1
              : 0,
          1,
        ) ==
        1;
    final hasRef = resultMap != null && ref != null;
    final hasSessionId = resultMap != null && resultMap['session_id'] != null;
    final receiptSessionEq =
        hasSessionId && resultMap['session_id'] == sessionId;
    final submissionEq =
        resultMap != null &&
        !canonical &&
        !_legacy &&
        (resultMap['submission_id'] ?? resultMap['admission_id']) == id;
    final earlierPass =
        resultMap != null &&
        !(hasRef && !canonical) &&
        !(hasSessionId && !receiptSessionEq) &&
        (canonical || _legacy || submissionEq);
    if (_pisPlan(
          () => rust_pis.pisReceiptGate(
            resultIsMap: resultMap != null,
            hasRef: hasRef,
            canonical: canonical,
            hasSessionId: hasSessionId,
            sessionEq: receiptSessionEq,
            legacy: _legacy,
            submissionEq: submissionEq,
            statusKnown:
                earlierPass &&
                const {
                  'queued',
                  'started',
                  'terminal',
                  'unknown',
                  'streaming',
                  'steered',
                  'redirected',
                  'interrupted',
                }.contains(resultMap['status']),
          ),
          () =>
              result is! Map ||
                  (ref != null && !canonical) ||
                  (result['session_id'] != null &&
                      result['session_id'] != sessionId) ||
                  (!canonical &&
                      !_legacy &&
                      (result['submission_id'] ?? result['admission_id']) !=
                          id) ||
                  !const {
                    'queued',
                    'started',
                    'terminal',
                    'unknown',
                    'streaming',
                    'steered',
                    'redirected',
                    'interrupted',
                  }.contains(result['status'])
              ? 0
              : 1,
          1,
        ) ==
        0) {
      throw const PreparedImageException();
    }
    await PreparedImageStore.retire(entry);
  }
}

class PreparedImageCapture {
  PreparedImageCapture._(
    this._staging,
    this.drafts,
    this._metadata,
    this._publishedId,
  );
  final Directory _staging;
  final String? _publishedId;
  final List<AttachmentDraft> drafts;
  final List<Map<String, dynamic>> _metadata;
  Future<void> close() async {
    if (_publishedId != null) {
      PreparedImageStore._preparing.remove(_staging.path);
      PreparedImageStore.changes.value++;
      return; // Recovery owns it until receipt/discard.
    }
    if (await _staging.exists()) await _staging.delete(recursive: true);
  }
}

class PreparedImageStore {
  static bool isRestored(AttachmentDraft draft) => _origin[draft] != null;
  PreparedImageStore({
    this.support = getApplicationSupportDirectory,
    this.cache = getTemporaryDirectory,
  });
  final Future<Directory> Function() support, cache;
  static final shared = PreparedImageStore();
  static final changes = ValueNotifier<int>(0);
  // Fallback fence if storage will neither mark nor unpublish an admitted ID.
  static final _spent = <String>{};
  static final _preparing = <String>{};
  static Future<bool> _available(Directory dir) async {
    final spentContains = _spent.contains(dir.path);
    if (_pisPlan(
          () => rust_pis.pisAvailable(
            phase: 0,
            flagA: spentContains,
            flagB: !spentContains && _preparing.contains(dir.path),
          ),
          () => !_spent.contains(dir.path) && !_preparing.contains(dir.path)
              ? 1
              : 0,
          1,
        ) ==
        0) {
      return false;
    }
    final dirExists = await dir.exists();
    final spentAbsent = dirExists && !await File('${dir.path}/spent').exists();
    return _pisPlan(
          () => rust_pis.pisAvailable(
            phase: 1,
            flagA: dirExists,
            flagB: spentAbsent,
          ),
          () => dirExists && spentAbsent ? 1 : 0,
          1,
        ) ==
        1;
  }

  static final _origin = Expando<({PreparedImageEntry entry, int index})>();
  static final _uuid = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
  );
  static const _maxText = 1024 * 1024;

  static bool supports(String text, List<AttachmentDraft> images) {
    final count = images.length;
    final inRange = count >= 1 && count <= maxRemoteAttachmentDrafts;
    final textSlash = inRange && text.trimLeft().startsWith('/');
    return _pisPlan(
          () => rust_pis.pisSupports(
            count: count,
            textSlash: textSlash,
            allImages: inRange && !textSlash && images.every((d) => d.isImage),
          ),
          () =>
              images.isNotEmpty &&
                  images.length <= maxRemoteAttachmentDrafts &&
                  !text.trimLeft().startsWith('/') &&
                  images.every((d) => d.isImage)
              ? 1
              : 0,
          1,
        ) ==
        1;
  }

  Future<Directory> _scope(PreparedImageTarget t) async =>
      Directory('${(await support()).path}/prepared-images-v1/${t.key}');

  /// Upload these private snapshots, never re-read a picker file after upload
  /// and assume its *current* bytes describe the frozen wire payload.
  Future<PreparedImageCapture> capture(
    List<AttachmentDraft> drafts, {
    ({PreparedImageTarget target, String text})? beforeUpload,
  }) async {
    final supportsOk = supports('', drafts);
    final textLen = supportsOk ? (beforeUpload?.text.length ?? 0) : 0;
    if (_pisPlan(
          () => rust_pis.pisCaptureGate(
            supportsOk: supportsOk,
            textLen: textLen,
            anyBadSize:
                supportsOk &&
                textLen <= _maxText &&
                drafts.any(
                  (d) =>
                      d.byteLength <= 0 ||
                      d.byteLength > maxNextGenAttachmentBytes,
                ),
          ),
          () =>
              !supportsOk ||
                  (beforeUpload?.text.length ?? 0) > _maxText ||
                  drafts.any(
                    (d) =>
                        d.byteLength <= 0 ||
                        d.byteLength > maxNextGenAttachmentBytes,
                  )
              ? 0
              : 1,
          1,
        ) ==
        0) {
      throw const PreparedImageException();
    }
    final root = beforeUpload == null
        ? Directory('${(await support()).path}/prepared-images-v1')
        : await _scope(beforeUpload.target);
    await root.create(recursive: true);
    final staging = await root.createTemp('.capture-');
    final id = beforeUpload == null ? null : const Uuid().v4();
    final published = id == null ? staging : Directory('${root.path}/$id');
    try {
      final images = <Map<String, dynamic>>[];
      final copies = <AttachmentDraft>[];
      for (final draft in drafts) {
        final source = File(draft.cachedPath);
        if (await source.length() != draft.byteLength) {
          throw const PreparedImageException();
        }
        final saved = await source.copy('${staging.path}/${images.length}');
        if (await saved.length() != draft.byteLength) {
          throw const PreparedImageException();
        }
        copies.add(
          AttachmentDraft(
            id: draft.id,
            cachedPath: '${published.path}/${images.length}',
            name: draft.name,
            byteLength: draft.byteLength,
            mediaType: draft.mediaType,
            kind: draft.kind,
            sourceImageFormat: draft.sourceImageFormat,
            sanitized: draft.sanitized,
          ),
        );
        images.add({
          'name': draft.name,
          'mime': draft.mediaType,
          'size': draft.byteLength,
          'sha': (await sha256.bind(saved.openRead()).single).toString(),
          'sanitized': draft.sanitized,
          'format': draft.sourceImageFormat?.name,
        });
      }
      if (beforeUpload != null) {
        // Uploads do not yet give us frozen wire references. A process exit
        // here must leave the original bytes and caption, but no retry identity.
        await File('${staging.path}/before-upload.json').writeAsString(
          jsonEncode({
            'text': beforeUpload.text,
            'prompt': '',
            'wireImages': [],
            'images': images,
            'created': DateTime.now().millisecondsSinceEpoch,
            'copyOnly': true,
          }),
          flush: true,
        );
        await staging.rename(published.path);
        _preparing.add(published.path);
      }
      return PreparedImageCapture._(published, copies, images, id);
    } catch (_) {
      await staging.delete(recursive: true);
      throw const PreparedImageException();
    }
  }

  /// Publish by renaming a complete private directory. Per-intent files avoid
  /// cross-chat read/modify/write races; IDs never come from stored paths.
  Future<PreparedImageAttempt> prepare(
    PreparedImageTarget target,
    String text,
    PreparedImageCapture capture, {
    required String prompt,
    List<Map<String, String>> wireImages = const [],
    bool copyOnly = false,
  }) async {
    if (_pisPlan(
          () => rust_pis.pisPrepareGate(
            textLen: text.length,
            promptLen: prompt.length,
          ),
          () => text.length > _maxText || prompt.length > _maxText ? 0 : 1,
          1,
        ) ==
        0) {
      throw const PreparedImageException();
    }
    final id = capture._publishedId ?? const Uuid().v4();
    final root = await _scope(target);
    await root.create(recursive: true);
    final staging = capture._staging;
    final hasPublishedId = capture._publishedId != null;
    if (_pisPlan(
          () => rust_pis.pisPrepareStaging(
            hasPublishedId: hasPublishedId,
            stagingPathEq: hasPublishedId && staging.path == '${root.path}/$id',
          ),
          () =>
              capture._publishedId != null && staging.path != '${root.path}/$id'
              ? 0
              : 1,
          1,
        ) ==
        0) {
      throw const PreparedImageException();
    }
    final metadata = {
      'text': text,
      'prompt': prompt,
      'wireImages': wireImages,
      'images': capture._metadata,
      'created': DateTime.now().millisecondsSinceEpoch,
      'copyOnly': copyOnly,
    };
    final tmp = File('${staging.path}/entry.pending');
    await tmp.writeAsString(jsonEncode(metadata), flush: true);
    await tmp.rename('${staging.path}/entry.json');
    _preparing.remove(staging.path);
    final dir = hasPublishedId
        ? staging
        : await staging.rename('${root.path}/$id');
    final attempt = PreparedImageAttempt(await _read(target, dir, id));
    changes.value++;
    return attempt;
  }

  Future<PreparedImageEntry> _read(
    PreparedImageTarget target,
    Directory dir,
    String id,
  ) async {
    final prepared = File('${dir.path}/entry.json');
    final manifest = await prepared.exists()
        ? prepared
        : File('${dir.path}/before-upload.json');
    final data = jsonDecode(await manifest.readAsString()) as Map;
    final images = (data['images'] as List).cast<Map<String, dynamic>>();
    if (_pisPlan(
          () => rust_pis.pisReadImages(count: images.length),
          () => images.isEmpty || images.length > maxRemoteAttachmentDrafts
              ? 0
              : 1,
          1,
        ) ==
        0) {
      throw const PreparedImageException();
    }
    final entryText = data['text'] as String;
    final entryPrompt = data['prompt'] as String;
    final wireImages = List<Map<String, String>>.unmodifiable([
      for (final image in data['wireImages'] as List)
        Map<String, String>.unmodifiable(image as Map),
    ]);
    final created = DateTime.fromMillisecondsSinceEpoch(data['created'] as int);
    final copyOnlyData = data['copyOnly'] == true;
    var copyOnly =
        _pisPlan(
          () => rust_pis.pisCopyOnly(phase: 0, flag: copyOnlyData),
          () => copyOnlyData ? 1 : 0,
          1,
        ) ==
        1;
    if (!copyOnly) {
      final legacyExists = await File('${dir.path}/legacy').exists();
      copyOnly =
          _pisPlan(
            () => rust_pis.pisCopyOnly(phase: 1, flag: legacyExists),
            () => legacyExists ? 1 : 0,
            1,
          ) ==
          1;
    }
    return PreparedImageEntry._(
      dir,
      target,
      id,
      entryText,
      entryPrompt,
      wireImages,
      images,
      created,
      copyOnly,
    );
  }

  Future<List<PreparedImageEntry>> list(PreparedImageTarget target) async {
    final root = await _scope(target);
    if (!await root.exists()) return [];
    final entries = <PreparedImageEntry>[];
    await for (final dir in root.list(followLinks: false)) {
      final id = dir.uri.pathSegments.where((s) => s.isNotEmpty).last;
      if (dir is! Directory || !_uuid.hasMatch(id)) continue;
      try {
        if (!await _available(dir)) continue;
        entries.add(await _read(target, dir, id));
      } on FileSystemException {
        if (await dir.exists()) rethrow; // retired during enumeration
      }
    }
    return entries..sort((a, b) => b.created.compareTo(a.created));
  }

  /// A failed journal read would also fail on tap, so do not offer recovery.
  Future<bool> hasRecoverable(PreparedImageTarget target) async {
    try {
      return (await list(target)).isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  /// Restore copies, not the journal's files. An edit, navigation, or receipt
  /// during I/O cancels the install and cleans up its temporary copies.
  Future<List<AttachmentDraft>?> restore(
    PreparedImageEntry entry,
    bool Function() stillEmpty,
  ) async {
    if (!stillEmpty()) return null;
    final root = await cache();
    final out = <AttachmentDraft>[];
    final files = <File>[];
    try {
      for (final (index, image) in entry._images.indexed) {
        if (!stillEmpty()) return null;
        final id = const Uuid().v4();
        final file = File('${root.path}/recovered-$id');
        files.add(file);
        await File('${entry._dir.path}/$index').copy(file.path);
        if (!await _matches(file, image)) throw const PreparedImageException();
        final draft = AttachmentDraft(
          id: id,
          cachedPath: file.path,
          name: image['name'] as String,
          byteLength: image['size'] as int,
          mediaType: image['mime'] as String,
          kind: AttachmentDraftKind.image,
          sanitized: image['sanitized'] == true,
          sourceImageFormat: AttachmentImageFormat.values
              .where((v) => v.name == image['format'])
              .firstOrNull,
        );
        _origin[draft] = (entry: entry, index: index);
        out.add(draft);
      }
      final available = await _available(entry._dir);
      if (_pisPlan(
            () => rust_pis.pisRestoreFinal(
              available: available,
              stillEmpty: available && stillEmpty(),
            ),
            () => !available || !stillEmpty() ? 0 : 1,
            1,
          ) ==
          0) {
        return null;
      }
      files.clear();
      return out;
    } finally {
      for (final file in files) {
        if (await file.exists()) await file.delete();
      }
    }
  }

  static Future<bool> _matches(File file, Map<String, dynamic> image) async {
    final lengthEq = await file.length() == image['size'];
    final hashEq =
        lengthEq &&
        (await sha256.bind(file.openRead()).single).toString() == image['sha'];
    return _pisPlan(
          () => rust_pis.pisMatches(lengthEq: lengthEq, hashEq: hashEq),
          () => lengthEq && hashEq ? 1 : 0,
          1,
        ) ==
        1;
  }

  Future<PreparedImageAttempt?> adopt(
    PreparedImageTarget target,
    String text,
    List<AttachmentDraft> drafts,
  ) async {
    if (drafts.isEmpty) return null;
    for (final draft in drafts) {
      final bound = _origin[draft]?.entry.target.key;
      if (_pisPlan(
            () => rust_pis.pisAdoptBound(
              hasBound: bound != null,
              boundEq: bound != null && bound == target.key,
            ),
            () => bound != null && bound != target.key ? 0 : 1,
            1,
          ) ==
          0) {
        throw const PreparedImageException();
      }
    }
    final prior = _origin[drafts.first]?.entry;
    final targetEq = prior != null && prior.target.key == target.key;
    final textEq = targetEq && text == prior.text;
    final priorCopyOnly = textEq && prior.copyOnly;
    if (_pisPlan(
          () => rust_pis.pisAdoptPrior(
            hasPrior: prior != null,
            targetEq: targetEq,
            textEq: textEq,
            copyOnly: priorCopyOnly,
            countEq:
                textEq && !priorCopyOnly && drafts.length == prior.imageCount,
          ),
          () =>
              prior == null ||
                  prior.target.key != target.key ||
                  text != prior.text ||
                  prior.copyOnly ||
                  drafts.length != prior.imageCount
              ? 0
              : 1,
          1,
        ) ==
        0) {
      return null;
    }
    final priorEntry = prior!;
    for (final (i, draft) in drafts.indexed) {
      final origin = _origin[draft];
      final identicalEntry = identical(priorEntry, origin?.entry);
      final indexEq = identicalEntry && origin?.index == i;
      final matches =
          identicalEntry &&
          indexEq &&
          await _matches(File(draft.cachedPath), priorEntry._images[i]);
      if (_pisPlan(
            () => rust_pis.pisAdoptDraft(
              identicalEntry: identicalEntry,
              indexEq: indexEq,
              matches: matches,
            ),
            () => identicalEntry && indexEq && matches ? 1 : 0,
            1,
          ) ==
          0) {
        return null;
      }
    }
    // An unchanged but already spent retry is never turned into a fresh send.
    final available = await _available(priorEntry._dir);
    if (_pisPlan(
          () => rust_pis.pisAdoptFinal(phase: 0, flag: available),
          () => available ? 1 : 0,
          1,
        ) ==
        0) {
      throw const PreparedImageException();
    }
    final legacyExists = await File('${priorEntry._dir.path}/legacy').exists();
    if (_pisPlan(
          () => rust_pis.pisAdoptFinal(phase: 1, flag: legacyExists),
          () => legacyExists ? 1 : 0,
          1,
        ) ==
        1) {
      throw const PreparedImageException();
    }
    return PreparedImageAttempt(priorEntry, adopted: true);
  }

  static Future<void> retire(PreparedImageEntry entry) async {
    final dir = entry._dir;
    if (!await dir.exists()) return;
    try {
      _spent.add(dir.path);
      // Either marker or rename suffices: a deletion/rename failure must not
      // turn an acknowledged item into another adoptable admission on restart.
      try {
        await File('${dir.path}/spent').writeAsString('1', flush: true);
      } on FileSystemException {
        /* still try to unpublish */
      }
      final Directory gone;
      try {
        gone = await dir.rename('${dir.path}.retired');
      } on FileSystemException {
        final dirExists = await dir.exists();
        final spentExists =
            dirExists && await File('${dir.path}/spent').exists();
        if (_pisPlan(
              () => rust_pis.pisRetireCatch(
                dirExists: dirExists,
                spentExists: spentExists,
              ),
              () => !dirExists || spentExists ? 0 : 1,
              1,
            ) ==
            0) {
          _spent.remove(dir.path);
          return;
        }
        rethrow;
      }
      _spent.remove(dir.path);
      try {
        await gone.delete(recursive: true);
      } on FileSystemException {
        /* already unpublished */
      }
    } finally {
      changes.value++;
    }
  }
}
