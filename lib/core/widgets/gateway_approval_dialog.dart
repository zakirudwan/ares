import 'package:flutter/material.dart';

import '../models/gateway_approval.dart';

import 'package:hermes_android/core/l10n/l10n.dart';
import '../../src/rust/api/gateway_approval_dialog.dart' as rust_gad;
import '../../src/rust/frb_generated.dart' show RustLib;

int _gadInt(int Function() c, int Function() f) {
  try {
    return c();
  } catch (_) {
    _noteGad();
    return f();
  }
}

bool _gadInit = false;
void _noteGad() {
  if (!_gadInit) {
    _gadInit = true;
    RustLib.init().catchError((_) {});
  }
}

typedef ApprovalResponder = Future<void> Function(GatewayApprovalChoice choice);

class GatewayApprovalDialog extends StatefulWidget {
  final GatewayApprovalRequest request;
  final ApprovalResponder onRespond;

  const GatewayApprovalDialog({
    required this.request,
    required this.onRespond,
    super.key,
  });

  @override
  State<GatewayApprovalDialog> createState() => _GatewayApprovalDialogState();
}

class _GatewayApprovalDialogState extends State<GatewayApprovalDialog> {
  GatewayApprovalChoice? _submitting;
  bool _confirmAlways = false;
  String? _error;

  Future<void> _respond(GatewayApprovalChoice choice) async {
    final respondCode = _gadInt(
      () => rust_gad.gadRespondCode(
        busy: _submitting != null,
        choiceIdx: choice.index,
        confirmAlways: _confirmAlways,
      ),
      () => _submitting != null
          ? 0
          : (choice == GatewayApprovalChoice.always && !_confirmAlways ? 1 : 2),
    );
    if (respondCode == 0) return;
    if (respondCode == 1) {
      setState(() {
        _confirmAlways = true;
        _error = null;
      });
      return;
    }

    final route = ModalRoute.of(context);
    setState(() {
      _submitting = choice;
      _error = null;
    });
    try {
      await widget.onRespond(choice);
      // Normal-owner cleanup may already have removed this dialog's route.
      final afterCode = _gadInt(
        () => rust_gad.gadAfterSuccessCode(
          mounted: mounted,
          routeActive: route?.isActive == true,
          routeCurrent: route?.isCurrent == true,
        ),
        () => (!mounted || route?.isActive != true)
            ? 0
            : (route!.isCurrent ? 1 : 2),
      );
      if (afterCode == 0) return;
      final navigator = route!.navigator;
      if (afterCode == 1) {
        navigator?.pop(true);
      } else {
        // A newer prompt may be above this one; close only our own route.
        navigator?.removeRoute(route, true);
      }
    } catch (error) {
      if (_gadInt(
            () => rust_gad.gadAfterErrorCode(mounted: mounted),
            () => mounted ? 1 : 0,
          ) ==
          0) {
        return;
      }
      setState(() {
        _submitting = null;
        _error = context.sharedL10n.could_not_send_the_approval(error);
      });
    }
  }

  String _labelFor(GatewayApprovalChoice choice) {
    final code = _gadInt(
      () => rust_gad.gadLabelCode(
        choiceIdx: choice.index,
        confirmAlways: _confirmAlways,
      ),
      () => switch (choice) {
        GatewayApprovalChoice.once => 0,
        GatewayApprovalChoice.session => 1,
        GatewayApprovalChoice.always => _confirmAlways ? 3 : 2,
        GatewayApprovalChoice.deny => 4,
      },
    );
    return switch (code) {
      0 => context.sharedL10n.allow_once,
      1 => context.sharedL10n.allow_for_this_session,
      3 => context.sharedL10n.confirm_always_allow,
      2 => context.sharedL10n.always_allow,
      _ => context.sharedL10n.deny,
    };
  }

  String _scopeFor(GatewayApprovalChoice choice) {
    final request = widget.request;
    final l = context.sharedL10n;
    final code = _gadInt(
      () => rust_gad.gadScopeCode(
        kindIdx: request.kind.index,
        choiceIdx: choice.index,
      ),
      () =>
          (request.kind == GatewayApprovalKind.access
              ? 0
              : request.kind == GatewayApprovalKind.network
              ? 4
              : 8) +
          choice.index,
    );
    return switch (code) {
      0 => l.allow_folder_until_sandbox_off,
      1 => l.rel_svc_misc_allow_folder_session,
      2 => l.rel_svc_misc_save_folder_grant,
      3 => l.rel_svc_misc_deny_folder_grant,
      4 => l.allow_website_until_sandbox_off,
      5 => l.rel_svc_misc_allow_website_session,
      6 => l.rel_svc_misc_save_website_grant,
      7 => l.rel_svc_misc_deny_website_grant,
      8 => l.run_only_this_command,
      9 => l.allow_matching_commands_until_this_hermes_session_ends,
      10 => l.save_a_permanent_rule_in_the_hermes_configuration,
      _ => l.do_not_run_this_command,
    };
  }

  IconData _iconFor(GatewayApprovalChoice choice) {
    final code = _gadInt(
      () => rust_gad.gadIconCode(choiceIdx: choice.index),
      () => choice.index,
    );
    return switch (code) {
      0 => Icons.play_arrow_rounded,
      1 => Icons.timer_outlined,
      2 => Icons.verified_user_outlined,
      _ => Icons.block_rounded,
    };
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l = context.sharedL10n;
    final request = widget.request;
    final busy =
        _gadInt(
          () => rust_gad.gadBusyCode(hasSubmitting: _submitting != null),
          () => _submitting != null ? 1 : 0,
        ) ==
        1;

    final titleCode = _gadInt(
      () => rust_gad.gadTitleCode(kindIdx: request.kind.index),
      () => switch (request.kind) {
        GatewayApprovalKind.access => 0,
        GatewayApprovalKind.network => 1,
        GatewayApprovalKind.command => 2,
      },
    );
    final title = switch (titleCode) {
      0 => l.ng_folder_access,
      1 => l.ng_website_access,
      _ => l.approval_needed,
    };
    final folderAccessCode = switch (request.folderAccess) {
      'read' => 0,
      'read_write' => 1,
      _ => 2,
    };
    final accessLabel = switch (_gadInt(
      () => rust_gad.gadAccessLabelCode(folderAccessCode: folderAccessCode),
      () => folderAccessCode,
    )) {
      0 => l.ng_folder_read_only,
      1 => l.ng_folder_read_write,
      _ => l.ng_folder_access_unspecified,
    };

    // Back is a denial only before submission. Once a response is in flight,
    // dismissing would race that response against the route owner's denial.
    return PopScope(
      canPop:
          _gadInt(
            () => rust_gad.gadCanPopCode(busy: busy),
            () => busy ? 0 : 1,
          ) ==
          1,
      child: AlertDialog(
        icon: Icon(
          _gadInt(
                    () =>
                        rust_gad.gadHeaderIconCode(kindIdx: request.kind.index),
                    () => request.kind == GatewayApprovalKind.command ? 0 : 1,
                  ) ==
                  0
              ? Icons.gpp_maybe_outlined
              : Icons.folder_shared_outlined,
        ),
        title: Text(title),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(request.description),
                if (_gadInt(
                      () => rust_gad.gadAccessSectionCode(
                        kindIdx: request.kind.index,
                      ),
                      () => request.kind == GatewayApprovalKind.access ? 1 : 0,
                    ) ==
                    1) ...[
                  const SizedBox(height: 16),
                  Text(
                    l.release_core_project_settings_view_folder,
                    style: theme.textTheme.labelLarge,
                  ),
                  const SizedBox(height: 6),
                  SelectableText(
                    _gadInt(
                              () => rust_gad.gadFolderPathCode(
                                pathNonempty:
                                    request.folderPath?.isNotEmpty == true,
                              ),
                              () => request.folderPath?.isNotEmpty == true
                                  ? 1
                                  : 0,
                            ) ==
                            1
                        ? request.folderPath!
                        : l.rel_svc_misc_gateway_folder_unnamed,
                  ),
                  const SizedBox(height: 8),
                  Text(accessLabel, key: const Key('approval-access')),
                ],
                if (_gadInt(
                      () => rust_gad.gadNetworkSectionCode(
                        kindIdx: request.kind.index,
                      ),
                      () => request.kind == GatewayApprovalKind.network ? 1 : 0,
                    ) ==
                    1) ...[
                  const SizedBox(height: 16),
                  Text(
                    l.rel_svc_misc_website,
                    style: theme.textTheme.labelLarge,
                  ),
                  const SizedBox(height: 6),
                  SelectableText(
                    _gadInt(
                              () => rust_gad.gadHostCode(
                                hostNonempty: request.host?.isNotEmpty == true,
                              ),
                              () => request.host?.isNotEmpty == true ? 1 : 0,
                            ) ==
                            1
                        ? request.host!
                        : l.rel_svc_misc_gateway_website_unnamed,
                    key: const Key('approval-host'),
                  ),
                ],
                if (_gadInt(
                      () => rust_gad.gadCommandSectionCode(
                        kindIdx: request.kind.index,
                        commandNonempty: request.command.isNotEmpty,
                      ),
                      () =>
                          request.kind == GatewayApprovalKind.command &&
                              request.command.isNotEmpty
                          ? 1
                          : 0,
                    ) ==
                    1) ...[
                  const SizedBox(height: 16),
                  Text(l.command, style: theme.textTheme.labelLarge),
                  const SizedBox(height: 6),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: SelectableText(
                      request.command,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontFamily: 'monospace',
                      ),
                    ),
                  ),
                ],
                if (_gadInt(
                      () => rust_gad.gadConfirmWarningCode(
                        confirmAlways: _confirmAlways,
                      ),
                      () => _confirmAlways ? 1 : 0,
                    ) ==
                    1) ...[
                  const SizedBox(height: 14),
                  Text(
                    l.this_creates_a_permanent_rule_in_hermes_review_the_full,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.error,
                    ),
                  ),
                ],
                if (_gadInt(
                      () => rust_gad.gadErrorCode(hasError: _error != null),
                      () => _error != null ? 1 : 0,
                    ) ==
                    1) ...[
                  const SizedBox(height: 14),
                  Text(
                    _error!,
                    key: const Key('approval-error'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.error,
                    ),
                  ),
                ],
                const SizedBox(height: 18),
                for (final choice in request.choices) ...[
                  OutlinedButton.icon(
                    key: Key('approval-${choice.wireValue}'),
                    onPressed:
                        _gadInt(
                              () => rust_gad.gadButtonEnabledCode(busy: busy),
                              () => busy ? 0 : 1,
                            ) ==
                            1
                        ? () => _respond(choice)
                        : null,
                    icon:
                        _gadInt(
                              () => rust_gad.gadButtonSpinnerCode(
                                submittingIsChoice: _submitting == choice,
                              ),
                              () => _submitting == choice ? 1 : 0,
                            ) ==
                            1
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Icon(_iconFor(choice)),
                    label: Align(
                      alignment: Alignment.centerLeft,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(_labelFor(choice)),
                          Text(
                            _scopeFor(choice),
                            style: theme.textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    style:
                        _gadInt(
                              () => rust_gad.gadButtonStyleCode(
                                choiceIdx: choice.index,
                              ),
                              () =>
                                  choice == GatewayApprovalChoice.deny ? 1 : 0,
                            ) ==
                            1
                        ? OutlinedButton.styleFrom(
                            foregroundColor: theme.colorScheme.error,
                          )
                        : null,
                  ),
                  const SizedBox(height: 8),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
