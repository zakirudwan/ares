import '../../l10n/app_localizations_en.dart';
import '../l10n/l10n.dart';
import 'package:flutter/material.dart';
import '../services/profile_file_save.dart';
import 'package:qr/qr.dart';
import '../services/remote_workspace.dart';
import '../models/connection.dart';
import 'profile_transfer_screen.dart';
import 'profile_bundle_screen.dart';
import '../../src/rust/api/profile_admin_panel.dart' as rust_pap;
import '../../src/rust/frb_generated.dart' show RustLib;

bool _papInit = false;
void _notePap() {
  if (!_papInit) {
    _papInit = true;
    RustLib.init().catchError((_) {});
  }
}

bool _papBool(bool Function() c, bool Function() f) {
  try {
    return c();
  } catch (_) {
    _notePap();
    return f();
  }
}

int _papInt(int Function() c, int Function() f) {
  try {
    return c();
  } catch (_) {
    _notePap();
    return f();
  }
}

/// English default preserves the caller outside this owned screen group.
String profileError(Object e, [AppLocalizations? strings]) {
  final l = strings ?? AppLocalizationsEn();
  final reason = e is WorkspaceException ? e.reason : null;
  final code = _papInt(
    () => rust_pap.papErrorCode(
      unsupported: reason == WorkspaceFailure.unsupported,
      denied: reason == WorkspaceFailure.denied,
      stale: reason == WorkspaceFailure.stale,
      invalid: reason == WorkspaceFailure.invalid,
    ),
    () => reason == WorkspaceFailure.unsupported
        ? 1
        : reason == WorkspaceFailure.denied
        ? 2
        : reason == WorkspaceFailure.stale
        ? 3
        : reason == WorkspaceFailure.invalid
        ? 4
        : 0,
  );
  return switch (code) {
    1 => l.rel_admin_this_operation_is_unavailable_on_this_gateway,
    2 => l.rel_admin_access_denied_by_the_gateway,
    3 => l.rel_admin_connection_changed_reopen_profiles,
    4 => l.rel_admin_invalid_input_or_gateway_response_check_the_target_before,
    _ => l.rel_admin_could_not_verify_the_result_refresh_the_target_before,
  };
}

Future<String?> profileInput(
  BuildContext context,
  String title,
  String field,
  String scope,
) {
  String value = '';
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(scope),
          TextField(
            autofocus: true,
            decoration: InputDecoration(labelText: field),
            onChanged: (v) => value = v,
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: Text(context.sharedL10n.rel_admin_cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, value),
          child: Text(context.sharedL10n.rel_admin_create),
        ),
      ],
    ),
  );
}

class ProfileAdminPanel extends StatefulWidget {
  const ProfileAdminPanel({
    super.key,
    required this.admin,
    required this.label,
    required this.connection,
    required this.nextGen,
    required this.onRosterChanged,
  });
  final RemoteProfileAdmin admin;
  final String label;
  final SavedConnection connection;
  final bool nextGen;
  final VoidCallback onRosterChanged;
  @override
  State<ProfileAdminPanel> createState() => _ProfileAdminPanelState();
}

class _Field {
  const _Field(
    this.label, {
    this.value = '',
    this.secret = false,
    this.lines = 1,
    this.choices,
  });
  final String label, value;
  final bool secret;
  final int lines;
  final List<String>? choices;
}

class _Editor {
  _Editor(this.title, this.warning, this.fields, this.submit);
  final String title, warning;
  final List<_Field> fields;
  final Future<void> Function(List<String>) submit;
}

class _ProfileAdminPanelState extends State<ProfileAdminPanel> {
  RemoteProfileAdmin get a => widget.admin;
  String get scope => '${widget.label} / ${a.name}';
  bool busy = false;
  String message = '';
  _Editor? editor;
  List<String> values = [];
  List<ProfileChannel>? channels;
  List<ProfilePair>? pairs;
  ({bool enabled, List<ProfileHook> entries})? hooks;
  TelegramSetup? setup;
  QrImage? qr;
  ProfileBackup? backup;
  ProfileBackup? completedBackup;
  String? revealedSecret;
  bool showSecret = false;
  List<String> csv(String s) => s
      .split(',')
      .map((v) => v.trim())
      .where((v) => v.isNotEmpty)
      .toSet()
      .toList();
  void edit(
    String title,
    String warning,
    List<_Field> fields,
    Future<void> Function(List<String>) submit,
  ) {
    if (!mounted) return;
    a.check();
    setState(() {
      editor = _Editor(title, warning, fields, submit);
      values = fields.map((f) => f.value).toList();
      message = '';
      revealedSecret = null;
    });
  }

  Future<void> run(Future<void> Function() work) async {
    final l = context.sharedL10n;
    if (_papBool(() => rust_pap.papRunRefused(busy: busy), () => busy)) return;
    setState(() {
      busy = true;
      message = '';
      revealedSecret = null;
      showSecret = false;
    });
    try {
      a.check();
      await work();
    } catch (e) {
      if (mounted) message = profileError(e, l);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget action(String text, Future<void> Function() work, {String? detail}) =>
      ListTile(
        title: Text(text),
        subtitle: detail == null ? null : Text(detail),
        onTap: _papBool(() => rust_pap.papRunRefused(busy: busy), () => busy)
            ? null
            : () => run(work),
      );
  void changeRoster(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    widget.onRosterChanged();
  }

  Future<void> persona() async {
    final l = context.sharedL10n;
    final before = await a.soul();
    edit(
      l.rel_admin_edit_soul_md,
      l.rel_admin_persona_scope(scope),
      [_Field(l.rel_admin_persona, value: before.content, lines: 7)],
      (v) async {
        await a.saveSoul(before, v[0]);
        message = l.rel_admin_persona_saved;
      },
    );
  }

  void channelEditor(ProfileChannel c) {
    final l = context.sharedL10n;
    final inputs = [
      for (final f in c.fields)
        _Field(
          '${f.key} (${f.isSet ? l.rel_admin_configured : l.rel_admin_not_set})',
          value: f.listValue ?? '',
          secret: _papBool(
            () => rust_pap.papChannelFieldSecret(
              hasListValue: f.listValue != null,
            ),
            () => f.listValue == null,
          ),
        ),
    ];
    edit(
      l.rel_admin_configure_channel(c.name),
      l.rel_admin_channel_warning(scope),
      [
        _Field(
          l.rel_admin_enabled,
          value: c.enabled ? 'yes' : 'no',
          choices: const ['yes', 'no'],
        ),
        ...inputs,
        _Field(l.rel_admin_keys_to_remove_comma_separated),
      ],
      (v) async {
        final isYes = v.first == 'yes';
        if (!_papBool(
          () => rust_pap.papYesNoValid(
            isYes: isYes,
            isNo: !isYes && v.first == 'no',
          ),
          () => {'yes', 'no'}.contains(v.first),
        )) {
          throw const WorkspaceException(WorkspaceFailure.invalid);
        }
        final clear = csv(v.last);
        final env = <String, String>{};
        for (var i = 0; i < c.fields.length; i++) {
          final f = c.fields[i];
          final val = v[i + 1].trim();
          if (_papBool(
            () => rust_pap.papEnvInclude(
              nonempty: val.isNotEmpty,
              changed: val != f.listValue,
              inClearList: clear.contains(f.key),
            ),
            () =>
                val.isNotEmpty && val != f.listValue && !clear.contains(f.key),
          )) {
            env[f.key] = val;
          }
        }
        final hot = await a.updateChannel(
          c,
          _papBool(
            () => rust_pap.papYesSelected(isYes: v.first == 'yes'),
            () => v.first == 'yes',
          ),
          env,
          clear,
        );
        channels = await a.channels();
        message =
            _papInt(
                  () => rust_pap.papHotMessageCode(hot: hot),
                  () => hot ? 1 : 0,
                ) ==
                1
            ? l.rel_admin_saved_and_applied_by_the_gateway
            : l.rel_admin_saved_a_gateway_restart_may_be_required;
      },
    );
  }

  void newHook() {
    final l = context.sharedL10n;
    edit(
      l.rel_admin_create_signed_route,
      l.rel_admin_hook_warning(scope),
      [
        _Field(l.rel_admin_route_id),
        _Field(
          l.rel_admin_signature,
          value: 'generic',
          choices: ['generic', 'github', 'gitlab', 'linear'],
        ),
        _Field(l.rel_admin_events_comma_separated),
        _Field(
          l.rel_admin_delivery_target,
          value: 'log',
          choices: [
            'log',
            'telegram',
            'discord',
            'slack',
            'email',
            'github_comment',
          ],
        ),
        _Field(l.rel_admin_prompt, lines: 3),
        _Field(l.rel_admin_skills_comma_separated),
        _Field(
          l.rel_admin_delivery_mode,
          value: 'Agent processes event',
          choices: ['Agent processes event', 'Direct delivery'],
        ),
        _Field(l.rel_admin_delivery_chat_id_optional),
      ],
      (v) async {
        final r = await a.createHook(
          route: v[0],
          signature: v[1],
          events: csv(v[2]),
          delivery: v[3],
          prompt: v[4],
          skills: csv(v[5]),
          direct:
              _papInt(
                () => rust_pap.papDeliveryCode(
                  isAgent: v[6] == 'Agent processes event',
                  isDirect: v[6] == 'Direct delivery',
                ),
                () => v[6] == 'Agent processes event'
                    ? 1
                    : v[6] == 'Direct delivery'
                    ? 2
                    : 0,
              ) ==
              2,
          chatId: v[7],
        );
        hooks = await a.hooks();
        revealedSecret = r.secret;
        message = l.rel_admin_hook_created(r.url);
      },
    );
  }

  String _choiceLabel(String value) {
    final code = _papInt(
      () => rust_pap.papChoiceLabelCode(
        isYes: value == 'yes',
        isNo: value == 'no',
        isGeneric: value == 'generic',
        isLog: value == 'log',
        isEmail: value == 'email',
        isGithubComment: value == 'github_comment',
        isAgent: value == 'Agent processes event',
        isDirect: value == 'Direct delivery',
      ),
      () => value == 'yes'
          ? 1
          : value == 'no'
          ? 2
          : value == 'generic'
          ? 3
          : value == 'log'
          ? 4
          : value == 'email'
          ? 5
          : value == 'github_comment'
          ? 6
          : value == 'Agent processes event'
          ? 7
          : value == 'Direct delivery'
          ? 8
          : 0,
    );
    return switch (code) {
      1 => context.sharedL10n.rel_admin_choice_yes,
      2 => context.sharedL10n.rel_admin_choice_no,
      3 => context.sharedL10n.rel_admin_choice_generic,
      4 => context.sharedL10n.rel_admin_choice_log,
      5 => context.sharedL10n.rel_admin_choice_email,
      6 => context.sharedL10n.rel_admin_choice_github_comment,
      7 => context.sharedL10n.rel_admin_choice_agent,
      8 => context.sharedL10n.rel_admin_choice_direct,
      // Provider names and signature identifiers are stable protocol names.
      _ => value,
    };
  }

  String _channelState(String value) {
    final code = _papInt(
      () => rust_pap.papChannelStateCode(
        pendingRestart: value == 'pending_restart',
        unknown: value == 'unknown',
        connected: value == 'connected',
        disconnected: value == 'disconnected',
        disabled: value == 'disabled',
        enabled: value == 'enabled',
        running: value == 'running',
        stopped: value == 'stopped',
        error: value == 'error',
        notConfigured: value == 'not_configured',
        configured: value == 'configured',
        startupFailed: value == 'startup_failed',
        gatewayStopped: value == 'gateway_stopped',
        connecting: value == 'connecting',
        retrying: value == 'retrying',
        fatal: value == 'fatal',
      ),
      () => value == 'pending_restart'
          ? 1
          : value == 'unknown'
          ? 2
          : value == 'connected'
          ? 3
          : value == 'disconnected'
          ? 4
          : value == 'disabled'
          ? 5
          : value == 'enabled'
          ? 6
          : value == 'running'
          ? 7
          : value == 'stopped'
          ? 8
          : value == 'error'
          ? 9
          : value == 'not_configured'
          ? 10
          : value == 'configured'
          ? 11
          : value == 'startup_failed'
          ? 12
          : value == 'gateway_stopped'
          ? 13
          : value == 'connecting'
          ? 14
          : value == 'retrying'
          ? 15
          : value == 'fatal'
          ? 16
          : 0,
    );
    return switch (code) {
      1 => context.sharedL10n.rel_admin_state_pending_restart,
      2 => context.sharedL10n.rel_admin_state_unknown,
      3 => context.sharedL10n.rel_admin_state_connected,
      4 => context.sharedL10n.rel_admin_state_disconnected,
      5 => context.sharedL10n.rel_admin_state_disabled,
      6 => context.sharedL10n.rel_admin_state_enabled,
      7 => context.sharedL10n.rel_admin_state_running,
      8 => context.sharedL10n.rel_admin_state_stopped,
      9 => context.sharedL10n.rel_admin_state_error,
      10 => context.sharedL10n.rel_admin_state_not_configured,
      11 => context.sharedL10n.rel_admin_configured,
      12 => context.sharedL10n.rel_admin_state_startup_failed,
      13 => context.sharedL10n.rel_admin_state_gateway_stopped,
      14 => context.sharedL10n.rel_admin_state_connecting,
      15 => context.sharedL10n.rel_admin_state_retrying,
      16 => context.sharedL10n.rel_admin_state_fatal,
      _ => value,
    };
  }

  int _pairRowCode(ProfilePair p) => _papInt(
    () => rust_pap.papPairRowCode(
      pending: p.pending,
      requestValid:
          p.pending && RegExp(r'^[a-f0-9]{16}$').hasMatch(p.request ?? ''),
    ),
    () => p.pending && !RegExp(r'^[a-f0-9]{16}$').hasMatch(p.request ?? '')
        ? 0
        : p.pending
        ? 1
        : 2,
  );

  @override
  Widget build(BuildContext context) {
    final l = context.sharedL10n;
    final form = editor;
    final revealed = revealedSecret;
    final secretCode = _papInt(
      () => rust_pap.papSecretRowCode(
        hasSecret: revealed != null,
        show_: revealed != null && showSecret,
      ),
      () => revealed == null ? 0 : (showSecret ? 2 : 1),
    );
    final editorFieldCodes = [
      for (final field in form?.fields ?? <_Field>[])
        _papInt(
          () => rust_pap.papEditorFieldCode(hasChoices: field.choices != null),
          () => field.choices != null ? 1 : 0,
        ),
    ];
    final renameCode = _papInt(
      () => rust_pap.papRenameCode(isDefault: a.name == 'default'),
      () => a.name == 'default' ? 1 : 0,
    );
    final telegramCode = _papInt(
      () => rust_pap.papTelegramCode(hasSetup: setup != null),
      () => setup != null ? 1 : 0,
    );
    final hooksCode = _papInt(
      () => rust_pap.papHooksCode(
        hasHooks: hooks != null,
        enabled: hooks != null && hooks!.enabled,
      ),
      () => hooks == null ? 0 : (hooks!.enabled ? 2 : 1),
    );
    final pairCodes = {
      for (final p in pairs ?? <ProfilePair>[]) p: _pairRowCode(p),
    };
    final backupCode = _papInt(
      () => rust_pap.papBackupCode(
        hasBackup: backup != null,
        hasCompleted: completedBackup != null,
      ),
      () => completedBackup != null ? 2 : (backup != null ? 1 : 0),
    );
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        if (busy) const LinearProgressIndicator(),
        if (message.isNotEmpty) SelectableText(message),
        if (secretCode != 0 && revealed != null) ...[
          TextButton(
            onPressed: () => setState(() => showSecret = !showSecret),
            child: Text(
              secretCode == 2
                  ? l.rel_admin_hide_signing_secret
                  : l.rel_admin_reveal_signing_secret,
            ),
          ),
          if (secretCode == 2) SelectableText(revealed),
        ],
        if (form != null) ...[
          Text(form.title, style: Theme.of(context).textTheme.titleLarge),
          Text(form.warning),
          for (var i = 0; i < form.fields.length; i++)
            if (form.fields[i].choices case final options?
                when editorFieldCodes[i] == 1)
              DropdownButtonFormField<String>(
                key: ValueKey((form, i)),
                initialValue: values[i],
                decoration: InputDecoration(labelText: form.fields[i].label),
                items: [
                  for (final option in options)
                    DropdownMenuItem(
                      value: option,
                      child: Text(_choiceLabel(option)),
                    ),
                ],
                onChanged: busy
                    ? null
                    : (v) {
                        if (v != null) values[i] = v;
                      },
              )
            else
              TextFormField(
                key: ValueKey((form, i)),
                initialValue: values[i],
                enabled: !busy,
                obscureText: form.fields[i].secret,
                autocorrect: false,
                enableSuggestions: false,
                minLines: form.fields[i].lines,
                maxLines: form.fields[i].lines,
                maxLength: _papInt(
                  () => rust_pap.papFieldMaxLength(lines: form.fields[i].lines),
                  () => form.fields[i].lines > 1 ? 131072 : 8192,
                ),
                decoration: InputDecoration(
                  labelText: form.fields[i].label,
                  counterText: '',
                ),
                onChanged: (v) => values[i] = v,
              ),
          Wrap(
            children: [
              TextButton(
                onPressed: busy
                    ? null
                    : () => setState(() {
                        editor = null;
                        values = [];
                      }),
                child: Text(l.rel_admin_cancel),
              ),
              FilledButton(
                onPressed: busy
                    ? null
                    : () => run(() async {
                        final args = [...values];
                        await form.submit(args);
                        if (mounted) {
                          editor = null;
                          values = [];
                        }
                      }),
                child: Text(l.rel_admin_confirm),
              ),
            ],
          ),
        ] else ...[
          action(l.rel_admin_edit_persona, persona, detail: 'SOUL.md'),
          action(l.rel_admin_portable_profile_bundle, () async {
            await Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => ProfileBundleScreen(
                  admin: a,
                  gateway: widget.label,
                  connection: widget.connection,
                  nextGen: widget.nextGen,
                ),
              ),
            );
          }),
          action(
            l.rel_admin_clone_profile,
            () async => edit(
              l.rel_admin_clone_profile,
              l.rel_admin_clone_warning(scope),
              [_Field(l.rel_admin_new_profile_id)],
              (v) async {
                await a.roster.create(v[0], clone: a.name);
                changeRoster(l.rel_admin_cloned(a.name, v[0]));
              },
            ),
          ),
          action(
            renameCode == 1
                ? l.rel_admin_rename_display_label
                : l.rel_admin_rename_profile,
            () async => edit(
              l.rel_admin_rename_target(a.name),
              a.name == 'default'
                  ? l.rel_admin_rename_label_warning(scope)
                  : l.rel_admin_rename_warning(scope),
              [_Field(l.rel_admin_new_name)],
              (v) async {
                await a.rename(v[0]);
                changeRoster(l.rel_admin_rename_verified);
              },
            ),
          ),
          if (_papBool(
            () => rust_pap.papDeleteShown(isDefault: a.name == 'default'),
            () => a.name != 'default',
          ))
            action(
              l.rel_admin_delete_profile,
              () async => edit(
                l.rel_admin_delete_target(a.name),
                l.rel_admin_delete_profile_warning(scope),
                [_Field(l.rel_admin_profile_id_to_delete)],
                (v) async {
                  if (!_papBool(
                    () => rust_pap.papDeleteConfirmOk(matches: v[0] == a.name),
                    () => v[0] == a.name,
                  )) {
                    throw const WorkspaceException(WorkspaceFailure.mismatch);
                  }
                  final settled = await a.remove();
                  changeRoster(
                    settled
                        ? l.rel_admin_profile_deleted
                        : l.rel_admin_profile_deleted_server_identity_cleanup_is_still_pending,
                  );
                },
              ),
            ),
          action(
            l.rel_admin_export_profile_archive,
            () async => edit(
              l.rel_admin_export_target(a.name),
              l.rel_admin_export_warning(scope),
              [],
              (v) async {
                message = l.rel_admin_archive_on(
                  widget.label,
                  await a.exportProfile(),
                );
              },
            ),
          ),
          action(
            l.rel_admin_import_profile_archive,
            () async => edit(
              l.rel_admin_import_a_trusted_profile,
              l.rel_admin_import_warning(widget.label),
              [
                _Field(l.rel_admin_absolute_archive_path_on_gateway),
                _Field(l.rel_admin_new_profile_id),
              ],
              (v) async {
                await a.importProfile(v[0], v[1]);
                changeRoster(l.rel_admin_imported(v[1]));
              },
            ),
          ),
          const Divider(),
          action(l.rel_admin_messaging_channels, () async {
            channels = await a.channels();
          }),
          for (final c in channels ?? <ProfileChannel>[])
            action(
              c.name,
              () async => channelEditor(c),
              detail: '${c.id} · ${_channelState(c.state)}',
            ),
          action(l.rel_admin_dm_pairing_requests, () async {
            pairs = await a.pairs();
            if (_papBool(
              () => rust_pap.papPairsEmpty(count: pairs!.length),
              () => pairs!.isEmpty,
            )) {
              message = l.rel_admin_no_pending_or_approved_users;
            }
          }),
          for (final p in pairs ?? <ProfilePair>[])
            if (pairCodes[p] == 0)
              ListTile(
                title: Text(p.user),
                subtitle: Text(
                  l.rel_admin_legacy_pairing_no_verifiable_request_id_ask_the_user,
                ),
              )
            else
              action(
                pairCodes[p] == 1
                    ? l.rel_admin_approve_user(p.user)
                    : l.rel_admin_revoke_user(p.user),
                () async => edit(
                  pairCodes[p] == 1
                      ? l.rel_admin_approve_user(p.user)
                      : l.rel_admin_revoke_user(p.user),
                  pairCodes[p] == 1
                      ? l.rel_admin_allow_pair(p.platform, scope)
                      : l.rel_admin_remove_pair(p.platform, scope),
                  [],
                  (v) async {
                    await a.changePair(p);
                    pairs = await a.pairs();
                    message = l.rel_admin_pairing_change_verified;
                  },
                ),
                detail: p.platform,
              ),
          if (telegramCode == 0)
            action(
              l.rel_admin_create_telegram_bot_by_qr,
              () async => edit(
                l.rel_admin_create_telegram_bot,
                l.rel_admin_telegram_start(scope),
                [_Field(l.rel_admin_bot_name, value: 'Hermes Agent')],
                (v) async {
                  final result = await a.startTelegram(v[0]);
                  qr = QrImage(
                    QrCode.fromData(
                      data: result.payload,
                      errorCorrectLevel: QrErrorCorrectLevel.M,
                    ),
                  );
                  setup = result;
                },
              ),
            ),
          if (setup case final s? when telegramCode == 1) ...[
            Center(
              child: Semantics(
                label: l.rel_admin_telegram_bot_creation_qr_code,
                child: CustomPaint(
                  size: const Size.square(216),
                  painter: _QR(qr!),
                ),
              ),
            ),
            SelectableText(s.payload),
            Text(l.rel_admin_expires(s.expires.toLocal().toString())),
            action(l.rel_admin_check_telegram_pairing, () async {
              final status = await a.telegramStatus(s);
              if (!status.ready) {
                message = l.rel_admin_waiting_for_telegram;
                return;
              }
              edit(
                l.rel_admin_apply_telegram_bot,
                l.rel_admin_telegram_apply(status.bot, scope),
                [
                  _Field(
                    l.rel_admin_allowed_numeric_user_ids,
                    value: status.user,
                  ),
                ],
                (v) async {
                  final needs = await a.applyTelegram(s, csv(v[0]));
                  setup = null;
                  qr = null;
                  message = needs
                      ? l.rel_admin_saved_restart_still_required
                      : l.rel_admin_saved_gateway_restart_requested;
                },
              );
            }),
            action(l.rel_admin_cancel_telegram_setup, () async {
              await a.cancelTelegram(s);
              setup = null;
              qr = null;
            }),
          ],
          const Divider(),
          action(l.rel_admin_inbound_webhooks, () async {
            hooks = await a.hooks();
          }),
          if (hooks case final h? when hooksCode != 0) ...[
            if (hooksCode == 1)
              action(
                l.rel_admin_enable_webhook_service,
                () async => edit(
                  l.rel_admin_enable_webhooks,
                  l.rel_admin_hooks_enable(scope),
                  [],
                  (v) async {
                    final needs = await a.enableHooks();
                    hooks = await a.hooks();
                    message = needs
                        ? l.rel_admin_enabled_restart_still_required
                        : l.rel_admin_enabled_restart_requested;
                  },
                ),
              )
            else
              action(l.rel_admin_create_signed_route, () async => newHook()),
            for (final route in h.entries) ...[
              ListTile(
                title: Text(route.name),
                subtitle: SelectableText('${route.signature} · ${route.url}'),
              ),
              Wrap(
                children: [
                  for (final del in [false, true])
                    TextButton(
                      onPressed: busy
                          ? null
                          : () => run(
                              () async => edit(
                                del
                                    ? l.rel_admin_delete_target(route.name)
                                    : route.enabled
                                    ? l.rel_admin_disable_target(route.name)
                                    : l.rel_admin_enable_target(route.name),
                                l.rel_admin_hook_change(route.name, scope),
                                [],
                                (v) async {
                                  await a.changeHook(route, delete: del);
                                  hooks = await a.hooks();
                                  message = l.rel_admin_route_change_verified;
                                },
                              ),
                            ),
                      child: Text(switch (_papInt(
                        () => rust_pap.papHookActionCode(
                          delete: del,
                          routeEnabled: !del && route.enabled,
                        ),
                        () => del ? 1 : (route.enabled ? 2 : 3),
                      )) {
                        1 => l.rel_admin_delete_route,
                        2 => l.rel_admin_disable_route,
                        _ => l.rel_admin_enable_route,
                      }),
                    ),
                ],
              ),
            ],
          ],
          const Divider(),
          action(
            l.rel_admin_back_up_entire_agent_home,
            () async => edit(
              l.rel_admin_back_up_entire_agent_home,
              l.rel_admin_backup_warning(widget.label),
              [],
              (v) async {
                completedBackup = null;
                backup = await a.startBackup();
                message = l.rel_admin_backup_started(widget.label);
              },
            ),
          ),
          action(l.rel_admin_transfer_to_a_cloud_agent, () async {
            await Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) =>
                    ProfileTransferScreen(source: a, label: widget.label),
              ),
            );
          }),
          if (backup case final b? when backupCode >= 1)
            action(l.rel_admin_check_backup_progress, () async {
              final done = await a.backupDone(b);
              if (_papInt(
                    () => rust_pap.papBackupDoneCode(done: done),
                    () => done ? 1 : 0,
                  ) ==
                  1) {
                message = l.rel_admin_backup_verified(widget.label, b.archive);
                completedBackup = b;
                backup = null;
              } else {
                message = l.rel_admin_backup_running(widget.label);
              }
            }),
          if (completedBackup case final done? when backupCode == 2)
            action(
              l.rel_admin_save_backup_to_this_device,
              () async {
                final bytes = await a.backupBytes(done);
                if (!mounted) return;
                a.check();
                final path = await saveProfileFile(
                  title: l.rel_admin_save_sensitive_full_home_archive,
                  filename: 'hermes-backup.zip',
                  check: () {
                    if (!mounted || ModalRoute.of(context)?.isCurrent != true) {
                      throw const WorkspaceException(WorkspaceFailure.stale);
                    }
                    a.check();
                  },
                  bytes: bytes,
                );
                message =
                    _papInt(
                          () => rust_pap.papSaveResultCode(saved: path != null),
                          () => path != null ? 1 : 0,
                        ) ==
                        1
                    ? l.rel_admin_backup_saved
                    : l.rel_admin_save_cancelled;
              },
              detail: l
                  .rel_admin_up_to_32_mib_larger_archives_remain_on_the_gateway,
            ),
        ],
      ],
    );
  }
}

class _QR extends CustomPainter {
  _QR(this.image);
  final QrImage image;
  @override
  void paint(Canvas canvas, Size size) {
    final side = _papInt(
      () => rust_pap.papQrSide(moduleCount: image.moduleCount),
      () => image.moduleCount + 8,
    );
    final unit = size.shortestSide / side;
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);
    final pen = Paint()
      ..color = Colors.black
      ..isAntiAlias = false;
    for (var y = 0; y < image.moduleCount; y++) {
      for (var x = 0; x < image.moduleCount; x++) {
        if (image.isDark(y, x)) {
          canvas.drawRect(
            Rect.fromLTWH((x + 4) * unit, (y + 4) * unit, unit, unit),
            pen,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(_QR oldDelegate) => _papBool(
    () => rust_pap.papQrRepaint(sameImage: image == oldDelegate.image),
    () => image != oldDelegate.image,
  );
}
