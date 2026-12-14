import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../services/remote_files_client.dart';
import '../services/remote_workspace.dart';
import '../theme/hermes_theme.dart';
import '../widgets/hermes_components.dart';
import '../widgets/markdown_file_preview.dart';
import '../widgets/attachment_audio_preview.dart';

import 'package:hermes_android/core/l10n/l10n.dart';

import '../../src/rust/api/files_screen.dart' as rust_fscr;

final class _FscrPlanError extends StateError {
  _FscrPlanError(super.message);
}

/// Rust-only decision; native failure is fail-loud, never a Dart fallback.
bool _fscrBool(bool Function() call) {
  try {
    return call();
  } catch (e) {
    throw _FscrPlanError('files_screen.dart plan failed: $e');
  }
}

/// Rust plan code validated to 0..max; decline/out-of-range throws.
int _fscrCode(Object Function() call, int max) {
  final Object v;
  try {
    v = call();
  } catch (e) {
    throw _FscrPlanError('files_screen.dart plan failed: $e');
  }
  final code = v is int ? v : (v as dynamic).toInt() as int;
  if (code < 0 || code > max) {
    throw _FscrPlanError(
      'files_screen.dart plan decline/out-of-range: $code (max $max)',
    );
  }
  return code;
}

class FilesScreen extends StatefulWidget {
  final RemoteFilesDataSource files;
  final String? initialDirectory;
  final ValueChanged<String>? onAddToChat;
  final Future<void> Function(RemoteFileDownload download)? onSaveDownload;

  const FilesScreen({
    required this.files,
    this.initialDirectory,
    this.onAddToChat,
    this.onSaveDownload,
    super.key,
  });

  /// Each browser owns its connection, including project-folder drill-ins.
  static Future<void> open(
    BuildContext context,
    RemoteFilesClient files, {
    String? directory,
  }) async {
    try {
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) =>
              FilesScreen(files: files, initialDirectory: directory),
        ),
      );
    } finally {
      files.close();
    }
  }

  @override
  State<FilesScreen> createState() => _FilesScreenState();
}

class _FilesScreenState extends State<FilesScreen> {
  RemoteDirectory? _root;
  String? _path;
  final _parents = <String>[];
  int _generation = 0;
  List<RemoteFileEntry> _entries = const [];
  RemoteFileEntry? _selected;
  RemoteTextPreview? _preview;
  Object? _error;
  bool _loading = true;
  bool _downloading = false;

  @override
  void initState() {
    super.initState();
    unawaited(_loadRoot());
  }

  @override
  void didUpdateWidget(FilesScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_fscrBool(
      () => rust_fscr.fscrReloadNeeded(
        identicalFiles: identical(widget.files, oldWidget.files),
        directoryEqual: widget.initialDirectory == oldWidget.initialDirectory,
      ),
    )) {
      unawaited(_loadRoot());
    }
  }

  bool _owns(int generation) => _fscrBool(
    () => rust_fscr.fscrOwns(
      mounted: mounted,
      generationEqual: generation == _generation,
    ),
  );

  Future<void> _loadRoot() async {
    final generation = ++_generation;
    _root = null;
    _selected = null;
    _preview = null;
    _path = null;
    _downloading = false;
    _parents.clear();
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final directory = widget.initialDirectory;
      final root =
          _fscrCode(
                () =>
                    rust_fscr.fscrRootCode(directoryIsNull: directory == null),
                1,
              ) ==
              0
          ? await widget.files.defaultDirectory()
          : RemoteDirectory(path: directory!);
      if (!_owns(generation)) return;
      if (!isSafeWorkspacePath(root.path)) {
        throw const FormatException('Invalid gateway root');
      }
      _root = root;
      await _openDirectory(root.path);
    } catch (error) {
      if (error is _FscrPlanError || error is RemoteWorkspacePlanError) {
        if (mounted && generation == _generation) {
          setState(() {
            _loading = false;
            _downloading = false;
          });
        }
        rethrow;
      }
      if (!_owns(generation)) return;
      setState(() {
        _loading = false;
        _error = error;
      });
    }
  }

  Future<void> _openDirectory(String path) async {
    final generation = ++_generation;
    setState(() {
      _loading = true;
      _error = null;
      _selected = null;
      _preview = null;
    });
    try {
      final entries = await widget.files.listDirectory(path);
      if (!_owns(generation)) return;
      if (!_fscrBool(
        () => rust_fscr.fscrListingOk(
          allChildren: entries.every(
            (e) => isWorkspaceChild(path, e.name, e.path),
          ),
        ),
      )) {
        throw const FormatException('Invalid gateway listing');
      }
      setState(() {
        _path = path;
        _entries = entries;
        _loading = false;
      });
    } catch (error) {
      if (error is _FscrPlanError || error is RemoteWorkspacePlanError) {
        if (mounted && generation == _generation) {
          setState(() {
            _loading = false;
            _downloading = false;
          });
        }
        rethrow;
      }
      if (!_owns(generation)) return;
      setState(() {
        _path = path;
        _loading = false;
        _error = error;
      });
    }
  }

  Future<void> _openFile(RemoteFileEntry entry) async {
    final generation = ++_generation;
    setState(() {
      _downloading = false;
      _selected = entry;
      _preview = null;
      _loading = true;
      _error = null;
    });
    if (_fscrBool(
      () => rust_fscr.fscrAudioSkip(
        extensionNotEmpty: attachmentAudioExtension(entry.name).isNotEmpty,
      ),
    )) {
      setState(() => _loading = false);
      return;
    }
    try {
      final preview = await widget.files.readText(entry.path);
      if (!_owns(generation)) return;
      if (_fscrBool(
        () =>
            rust_fscr.fscrPreviewChanged(pathEqual: preview.path == entry.path),
      )) {
        throw const FormatException('Gateway file changed');
      }
      setState(() {
        _preview = preview;
        _loading = false;
      });
    } catch (error) {
      if (error is _FscrPlanError || error is RemoteWorkspacePlanError) {
        if (mounted && generation == _generation) {
          setState(() {
            _loading = false;
            _downloading = false;
          });
        }
        rethrow;
      }
      if (!_owns(generation)) return;
      setState(() {
        _loading = false;
        _error = error;
      });
    }
  }

  void _enterDirectory(String path) {
    _parents.add(_path!);
    unawaited(_openDirectory(path));
  }

  void _back() {
    final backCode = _fscrCode(
      () => rust_fscr.fscrBackCode(
        selectedPresent: _selected != null,
        parentsNotEmpty: _parents.isNotEmpty,
      ),
      2,
    );
    if (backCode == 0) {
      _generation++;
      setState(() {
        _loading = false;
        _downloading = false;
        _selected = null;
        _preview = null;
        _error = null;
      });
      return;
    }
    if (backCode == 1) {
      unawaited(_openDirectory(_parents.removeLast()));
      return;
    }
    Navigator.maybePop(context);
  }

  Future<void> _download() async {
    final generation = _generation;
    final route = ModalRoute.of(context);
    final selected = _selected;
    if (_fscrBool(
      () => rust_fscr.fscrDownloadBlocked(
        selectedIsNull: selected == null,
        downloading: _downloading,
      ),
    )) {
      return;
    }
    setState(() => _downloading = true);
    try {
      final download = await widget.files.download(selected!.path);
      if (_fscrBool(
        () => rust_fscr.fscrDownloadStale(
          mounted: mounted,
          generationEqual: generation == _generation,
          routeInactive: route?.isActive == false,
        ),
      )) {
        return;
      }
      if (!mounted) return;
      final saver = widget.onSaveDownload;
      if (_fscrCode(
            () => rust_fscr.fscrSaverCode(saverPresent: saver != null),
            1,
          ) ==
          1) {
        await saver!(download);
      } else {
        final destination = await FilePicker.saveFile(
          dialogTitle: context.l10n.save_2(download.filename),
          fileName: download.filename,
          bytes: download.bytes,
        );
        if (_fscrBool(
          () => rust_fscr.fscrDestinationMissing(
            destinationIsNull: destination == null,
            destinationEmpty: destination?.isEmpty ?? false,
          ),
        )) {
          return;
        }
      }
      if (!_fscrBool(
        () => rust_fscr.fscrSnackAllowed(
          mounted: mounted,
          generationEqual: generation == _generation,
        ),
      )) {
        return;
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.l10n.downloaded(download.filename))),
      );
    } catch (error) {
      if (error is _FscrPlanError || error is RemoteWorkspacePlanError) {
        if (mounted && generation == _generation) {
          setState(() {
            _loading = false;
            _downloading = false;
          });
        }
        rethrow;
      }
      if (!_fscrBool(
        () => rust_fscr.fscrSnackAllowed(
          mounted: mounted,
          generationEqual: generation == _generation,
        ),
      )) {
        return;
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.l10n.download_failed(error))),
      );
    } finally {
      if (mounted && generation == _generation) {
        setState(() => _downloading = false);
      }
    }
  }

  Widget _directoryBody() {
    if (_fscrBool(() => rust_fscr.fscrDirectoryEmpty(count: _entries.length))) {
      return Center(
        child: EmptyState(
          icon: Icons.folder_open_outlined,
          title: context.l10n.folder_is_empty,
          message:
              context.l10n.there_are_no_visible_files_in_this_server_folder,
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: () => _openDirectory(_path!),
      child: ListView.separated(
        padding: const EdgeInsets.all(HermesSpacing.lg),
        itemCount: _entries.length,
        separatorBuilder: (_, _) => const SizedBox(height: HermesSpacing.sm),
        itemBuilder: (context, index) {
          final entry = _entries[index];
          return HermesCard(
            padding: const EdgeInsets.symmetric(
              horizontal: HermesSpacing.lg,
              vertical: HermesSpacing.md,
            ),
            onTap: () =>
                _fscrCode(
                      () => rust_fscr.fscrEntryTapCode(
                        isDirectory: entry.isDirectory,
                      ),
                      1,
                    ) ==
                    1
                ? _enterDirectory(entry.path)
                : unawaited(_openFile(entry)),
            child: Row(
              children: [
                Icon(
                  _fscrCode(
                            () => rust_fscr.fscrEntryIconCode(
                              isDirectory: entry.isDirectory,
                            ),
                            1,
                          ) ==
                          1
                      ? Icons.folder_outlined
                      : Icons.description_outlined,
                  color: HermesTokens.of(context).accent,
                ),
                const SizedBox(width: HermesSpacing.md),
                Expanded(child: Text(entry.name)),
                const Icon(Icons.chevron_right),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _fileContents(RemoteFileEntry selected, RemoteTextPreview? preview) {
    final extension = attachmentAudioExtension(
      selected.name,
      preview?.mimeType,
    );
    final contentCode = _fscrCode(
      () => rust_fscr.fscrFileContentCode(
        audioNotEmpty: extension.isNotEmpty,
        errorPresent: _error != null,
        previewPresent: preview != null,
        previewBinary: preview?.binary ?? false,
        markdown: preview != null && !preview.binary
            ? isMarkdownFilename(selected.name)
            : false,
      ),
      3,
    );
    if (contentCode == 0) {
      final source = widget.files;
      return Center(
        child: SingleChildScrollView(
          child: AttachmentAudioPreview(
            sourceIdentity: (source, _generation, selected.path),
            extension: extension,
            loadBytes: () async {
              final result =
                  _fscrCode(
                        () => rust_fscr.fscrAudioSourceCode(
                          isClient: source is RemoteFilesClient,
                        ),
                        1,
                      ) ==
                      1
                  ? await (source as RemoteFilesClient).downloadPreview(
                      selected.path,
                    )
                  : await source.download(selected.path);
              return result.bytes;
            },
          ),
        ),
      );
    }
    if (contentCode == 1) {
      return SingleChildScrollView(
        child: ErrorState(
          title: context.l10n.could_not_preview_file,
          message: context.l10n.check_the_dashboard_connection_and_try_again,
          onRetry: () => unawaited(_openFile(selected)),
        ),
      );
    }
    if (contentCode == 2) {
      return MarkdownFilePreview(
        key: ValueKey(selected.path),
        text: preview!.text,
      );
    }
    final tokens = HermesTokens.of(context);
    return SingleChildScrollView(
      child: SelectableText(
        _fscrCode(
                  () => rust_fscr.fscrTextCode(
                    binaryTrue: preview?.binary == true,
                    textIsNull: preview?.text == null,
                  ),
                  2,
                ) ==
                0
            ? context
                  .l10n
                  .binary_preview_is_unavailable_download_the_file_to_open_it
            : preview?.text ?? context.l10n.preview_unavailable,
        style: tokens.typography.body.copyWith(
          fontFamily: 'monospace',
          color: tokens.onSurface,
        ),
      ),
    );
  }

  Widget _previewBody() {
    final selected = _selected!;
    final preview = _preview;
    final tokens = HermesTokens.of(context);
    return Padding(
      padding: const EdgeInsets.all(HermesSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(selected.name, style: tokens.typography.section),
          const SizedBox(height: HermesSpacing.sm),
          Wrap(
            spacing: HermesSpacing.sm,
            runSpacing: HermesSpacing.sm,
            children: [
              if (_fscrBool(
                () => rust_fscr.fscrLanguageChipShown(
                  previewPresent: preview != null,
                ),
              ))
                StatusChip(status: HermesStatus.idle, label: preview!.language),
              if (_fscrBool(
                () => rust_fscr.fscrTruncatedChipShown(
                  truncatedTrue: preview?.truncated == true,
                ),
              ))
                StatusChip(
                  status: HermesStatus.blocked,
                  label: context.l10n.preview_truncated,
                ),
            ],
          ),
          const SizedBox(height: HermesSpacing.lg),
          Expanded(child: HermesCard(child: _fileContents(selected, preview))),
          const SizedBox(height: HermesSpacing.lg),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed:
                      _fscrBool(
                        () => rust_fscr.fscrDownloadEnabled(
                          downloading: _downloading,
                        ),
                      )
                      ? _download
                      : null,
                  icon: const Icon(Icons.download_outlined),
                  label: Text(context.l10n.download),
                ),
              ),
              if (_fscrBool(
                () => rust_fscr.fscrAddChatShown(
                  callbackPresent: widget.onAddToChat != null,
                ),
              )) ...[
                const SizedBox(width: HermesSpacing.md),
                Expanded(
                  child: FilledButton.icon(
                    onPressed:
                        _fscrBool(
                          () => rust_fscr.fscrAddChatDisabled(
                            previewIsNull: _preview == null,
                            audioEmpty: _preview == null
                                ? attachmentAudioExtension(
                                    selected.name,
                                  ).isEmpty
                                : false,
                          ),
                        )
                        ? null
                        : () {
                            widget.onAddToChat!(selected.path);
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  context.l10n.file_reference_added_to_chat,
                                ),
                              ),
                            );
                          },
                    icon: const Icon(Icons.add_comment_outlined),
                    label: Text(context.l10n.add_to_chat),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _body() {
    final bodyCode = _fscrCode(
      () => rust_fscr.fscrBodyCode(
        loading: _loading,
        errorPresent: _error != null,
        selectedPresent: _selected != null,
      ),
      3,
    );
    if (bodyCode == 0) return const LoadingSkeleton(rows: 6);
    if (bodyCode == 1) {
      return Center(
        child: ErrorState(
          title: context.l10n.could_not_load_files,
          message: context.l10n.check_the_dashboard_connection_and_try_again,
          onRetry: () => unawaited(
            _fscrCode(
                      () => rust_fscr.fscrRetryCode(pathIsNull: _path == null),
                      1,
                    ) ==
                    0
                ? _loadRoot()
                : _openDirectory(_path!),
          ),
        ),
      );
    }
    return bodyCode == 2 ? _directoryBody() : _previewBody();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      leading: IconButton(onPressed: _back, icon: const Icon(Icons.arrow_back)),
      title: Text(context.l10n.files),
      bottom:
          _fscrBool(
            () => rust_fscr.fscrAppbarBottomShown(
              selectedPresent: _selected != null,
              pathPresent: _path != null,
            ),
          )
          ? PreferredSize(
              preferredSize: const Size.fromHeight(42),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  HermesSpacing.lg,
                  0,
                  HermesSpacing.lg,
                  HermesSpacing.sm,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        _path!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (_fscrBool(
                      () => rust_fscr.fscrBranchShown(
                        branchPresent: _root?.branch != null,
                      ),
                    ))
                      StatusChip(
                        status: HermesStatus.idle,
                        label: _root!.branch,
                      ),
                  ],
                ),
              ),
            )
          : null,
    ),
    body: _body(),
  );
}
