import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../composer/composer_commands.dart';
import '../../src/rust/api/resume_session_picker.dart' as rust_rsp;
import '../../src/rust/frb_generated.dart' show RustLib;

int _rspInt(int Function() c, int Function() f) {
  try {
    return c();
  } catch (_) {
    _noteRsp();
    return f();
  }
}

bool _rspInit = false;
void _noteRsp() {
  if (!_rspInit) {
    _rspInit = true;
    RustLib.init().catchError((_) {});
  }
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
        _rspInt(() => rust_rsp.rspSheetScrollControlledCode(), () => 1) == 1,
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
    if (_rspInt(
          () =>
              rust_rsp.rspInitSearchRoute(listAvailable: widget.listAvailable),
          () => widget.listAvailable ? 1 : 0,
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
    setState(() {
      _loading =
          _rspInt(() => rust_rsp.rspSearchStartLoadingCode(), () => 1) == 1;
      _error = _rspInt(() => rust_rsp.rspSearchClearsErrorCode(), () => 1) == 1
          ? null
          : _error;
    });
    try {
      final rows = filterResume(await widget.load(query), query);
      if (_rspInt(
            () => rust_rsp.rspSearchSuccessRoute(mounted: mounted),
            () => mounted ? 1 : 0,
          ) !=
          1) {
        return;
      }
      setState(() {
        _rows = rows;
        _loading = false;
      });
    } catch (error) {
      if (_rspInt(
            () => rust_rsp.rspSearchErrorRoute(mounted: mounted),
            () => mounted ? 1 : 0,
          ) !=
          1) {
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
            if (_rspInt(
                  () => rust_rsp.rspBodyRoute(
                    listAvailable: widget.listAvailable,
                  ),
                  () => widget.listAvailable ? 1 : 0,
                ) ==
                0)
              Padding(
                padding: EdgeInsets.all(
                  _rspInt(() => rust_rsp.rspPaddingCode(), () => 16).toDouble(),
                ),
                child: Text(l10n.composer_resume_unavailable),
              )
            else ...[
              Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: _rspInt(
                    () => rust_rsp.rspPaddingCode(),
                    () => 16,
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
              if (_rspInt(
                    () => rust_rsp.rspLoadingIndicatorRoute(loading: _loading),
                    () => _loading ? 1 : 0,
                  ) ==
                  1)
                const LinearProgressIndicator(),
              if (_rspInt(
                    () => rust_rsp.rspErrorRoute(hasError: _error != null),
                    () => _error != null ? 1 : 0,
                  ) ==
                  1)
                Padding(
                  padding: EdgeInsets.all(
                    _rspInt(
                      () => rust_rsp.rspPaddingCode(),
                      () => 16,
                    ).toDouble(),
                  ),
                  child: Text('$_error'),
                ),
              if (_rspInt(
                    () => rust_rsp.rspEmptyRoute(
                      loading: _loading,
                      hasError: _error != null,
                      rowCount: _rows.length,
                    ),
                    () => !_loading && _error == null && _rows.isEmpty ? 1 : 0,
                  ) ==
                  1)
                Padding(
                  padding: EdgeInsets.all(
                    _rspInt(
                      () => rust_rsp.rspPaddingCode(),
                      () => 16,
                    ).toDouble(),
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
                          _rspInt(
                                    () => rust_rsp.rspTitleRoute(
                                      titleEmpty: row.title.isEmpty,
                                    ),
                                    () => row.title.isEmpty ? 1 : 0,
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
