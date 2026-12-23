import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../composer/composer_commands.dart';
import '../utils/session_sources.dart' show SessionSourcesPlanError;
import '../../src/rust/api/resume_session_picker.dart' as rust_rsp;

final class _RspPlanError extends StateError {
  _RspPlanError(super.message);
}

int _rspCode(int Function() c, int max) {
  final int v;
  try {
    v = c();
  } on _RspPlanError {
    rethrow;
  } catch (e) {
    throw _RspPlanError('rsp plan native failure: $e');
  }
  if (v < 0 || v > max) {
    throw _RspPlanError('rsp plan code out of range: $v (max $max)');
  }
  return v;
}

Future<ResumeCandidate?> showResumePicker({
  required BuildContext context,
  required String initialQuery,
  required bool listAvailable,
  required Future<List<ResumeCandidate>> Function(String query) load,
}) {
  return showModalBottomSheet<ResumeCandidate>(
    context: context,
    isScrollControlled:
        _rspCode(() => rust_rsp.rspSheetScrollControlledCode(), 1) == 1,
    builder: (context) => _ResumePicker(
      initialQuery: initialQuery,
      listAvailable: listAvailable,
      load: load,
    ),
  );
}

class _ResumePicker extends StatefulWidget {
  const _ResumePicker({
    required this.initialQuery,
    required this.listAvailable,
    required this.load,
  });

  final String initialQuery;
  final bool listAvailable;
  final Future<List<ResumeCandidate>> Function(String query) load;

  @override
  State<_ResumePicker> createState() => _ResumePickerState();
}

class _ResumePickerState extends State<_ResumePicker> {
  late final TextEditingController _query = TextEditingController(
    text: widget.initialQuery,
  );
  List<ResumeCandidate> _rows = const [];
  Object? _error;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    if (_rspCode(
          () =>
              rust_rsp.rspInitSearchRoute(listAvailable: widget.listAvailable),
          1,
        ) ==
        1) {
      _search(_query.text);
    }
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _search(String query) async {
    final startLoading =
        _rspCode(() => rust_rsp.rspSearchStartLoadingCode(), 1) == 1;
    final clearsError =
        _rspCode(() => rust_rsp.rspSearchClearsErrorCode(), 1) == 1;
    setState(() {
      _loading = startLoading;
      _error = clearsError ? null : _error;
    });
    try {
      final rows = filterResume(await widget.load(query), query);
      if (!mounted) return;
      if (_rspCode(() => rust_rsp.rspSearchSuccessRoute(mounted: mounted), 1) !=
          1) {
        return;
      }
      setState(() {
        _rows = rows;
        _loading = false;
      });
    } on _RspPlanError {
      if (mounted) {
        setState(() => _loading = false);
      }
      rethrow;
    } on SessionSourcesPlanError {
      if (mounted) {
        setState(() => _loading = false);
      }
      rethrow;
    } catch (error) {
      final int errorRoute;
      try {
        errorRoute = _rspCode(
          () => rust_rsp.rspSearchErrorRoute(mounted: mounted),
          1,
        );
      } on _RspPlanError {
        if (mounted) {
          setState(() => _loading = false);
        }
        rethrow;
      }
      if (errorRoute != 1) {
        return;
      }
      setState(() {
        _rows = const [];
        _error = error;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.sharedL10n;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(title: Text(l10n.composer_resume_title)),
            if (_rspCode(
                  () => rust_rsp.rspBodyRoute(
                    listAvailable: widget.listAvailable,
                  ),
                  1,
                ) ==
                0)
              Padding(
                padding: EdgeInsets.all(
                  _rspCode(() => rust_rsp.rspPaddingCode(), 16).toDouble(),
                ),
                child: Text(l10n.composer_resume_unavailable),
              )
            else ...[
              Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: _rspCode(
                    () => rust_rsp.rspPaddingCode(),
                    16,
                  ).toDouble(),
                ),
                child: TextField(
                  key: const ValueKey('resume-search'),
                  controller: _query,
                  decoration: InputDecoration(
                    hintText: l10n.composer_resume_search,
                  ),
                  onChanged: _search,
                ),
              ),
              if (_rspCode(
                    () => rust_rsp.rspLoadingIndicatorRoute(loading: _loading),
                    1,
                  ) ==
                  1)
                LinearProgressIndicator(
                  semanticsLabel: context.sharedL10n.loading,
                ),
              if (_rspCode(
                    () => rust_rsp.rspErrorRoute(hasError: _error != null),
                    1,
                  ) ==
                  1)
                Padding(
                  padding: EdgeInsets.all(
                    _rspCode(() => rust_rsp.rspPaddingCode(), 16).toDouble(),
                  ),
                  child: Semantics(liveRegion: true, child: Text('$_error')),
                ),
              if (_rspCode(
                    () => rust_rsp.rspEmptyRoute(
                      loading: _loading,
                      hasError: _error != null,
                      rowCount: _rows.length,
                    ),
                    1,
                  ) ==
                  1)
                Padding(
                  padding: EdgeInsets.all(
                    _rspCode(() => rust_rsp.rspPaddingCode(), 16).toDouble(),
                  ),
                  child: Text(l10n.composer_resume_empty),
                ),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final row in _rows)
                      ListTile(
                        key: ValueKey('resume-${row.id}'),
                        title: Text(
                          _rspCode(
                                    () => rust_rsp.rspTitleRoute(
                                      titleEmpty: row.title.isEmpty,
                                    ),
                                    1,
                                  ) ==
                                  1
                              ? row.id
                              : row.title,
                        ),
                        subtitle: Text(row.id),
                        onTap: () => Navigator.pop(context, row),
                      ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
