import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/services/phone_use_platform.dart';
import '../../l10n/app_localizations.dart';
import '../nextgen_l10n.dart';
import '../theme/nextgen_theme.dart';
import '../../src/rust/api/phone_use_settings.dart' as rust_pus;
import 'phone_use_remote_guide.dart';
import 'widgets.dart';

final class _PusPlanError extends StateError {
  _PusPlanError(super.message);
}

int _pusRaw(Object Function() call) {
  try {
    final v = call();
    return v is int ? v : (v as dynamic).toInt() as int;
  } catch (e) {
    throw _PusPlanError('phone_use_settings.dart plan failed: $e');
  }
}

int _pusCode(Object Function() call, int max) {
  final code = _pusRaw(call);
  if (code < 0 || code > max) {
    throw _PusPlanError(
      'phone_use_settings.dart plan decline/out-of-range: $code (max $max)',
    );
  }
  return code;
}

bool _pusBool(bool Function() call) {
  try {
    return call();
  } catch (e) {
    throw _PusPlanError('phone_use_settings.dart plan failed: $e');
  }
}

int _pusCategoryCode(String key) => _pusCode(
  () => rust_pus.pusCategoryCode(
    screenRead: key == PhoneCategories.screenRead,
    screenControl: key == PhoneCategories.screenControl,
    apps: key == PhoneCategories.apps,
    calendar: key == PhoneCategories.calendar,
    contacts: key == PhoneCategories.contacts,
    messaging: key == PhoneCategories.messaging,
    alarms: key == PhoneCategories.alarms,
    location: key == PhoneCategories.location,
    notifications: key == PhoneCategories.notifications,
    clipboard: key == PhoneCategories.clipboard,
  ),
  10,
);

int _pusDisclosureCode(String key) => _pusCode(
  () => rust_pus.pusDisclosureCode(
    accessibility: key == PhoneDisclosures.accessibility,
    notifications: key == PhoneDisclosures.notifications,
    calendar: key == PhoneDisclosures.calendar,
    contacts: key == PhoneDisclosures.contacts,
    location: key == PhoneDisclosures.location,
  ),
  5,
);

/// Prominent in-app disclosure copy for each sensitive Android access gate.
@immutable
class _DisclosureCopy {
  const _DisclosureCopy({required this.title, required this.dataAccessed});

  final String title;
  final String dataAccessed;
}

/// Ares → Settings → Phone use.
///
/// Explains what phone use does, holds the master and per-category switches
/// (all off by default), shows a prominent in-app disclosure before any
/// sensitive Android access or runtime permission request, links the
/// remote-server setup guide, and shows the action log. Toggles take effect for
/// new chats (Ares declares phone support when it connects).
class PhoneUseSettingsPage extends StatefulWidget {
  const PhoneUseSettingsPage({super.key, this.platform});

  /// Test seam; defaults to [PhoneUsePlatform.instance].
  final PhoneUsePlatform? platform;

  @override
  State<PhoneUseSettingsPage> createState() => _PhoneUseSettingsPageState();
}

class _PhoneUseSettingsPageState extends State<PhoneUseSettingsPage>
    with WidgetsBindingObserver {
  PhoneUsePlatform get _platform =>
      widget.platform ?? PhoneUsePlatform.instance;
  PhoneUseStatus? _status;
  List<Map<String, Object?>> _audit = const [];
  bool _saving = false;
  int _generation = 0;

  AppLocalizations _l(BuildContext context) =>
      AppLocalizations.of(context) ?? ngL;

  static (String, String, IconData) _categoryInfo(
    AppLocalizations l,
    String key, {
    required bool isIos,
  }) => switch (_pusCategoryCode(key)) {
    1 => (
      l.ng_phone_use_cat_screen_read_title,
      l.ng_phone_use_cat_screen_read_desc,
      Icons.visibility_outlined,
    ),
    2 => (
      l.ng_phone_use_cat_screen_control_title,
      l.ng_phone_use_cat_screen_control_desc,
      Icons.touch_app_outlined,
    ),
    3 => (
      l.ng_phone_use_cat_apps_title,
      _pusBool(
            () => rust_pus.pusCategoryIosDesc(
              isIos: isIos,
              isApps: true,
              isLocation: false,
            ),
          )
          ? l.ng_phone_use_cat_apps_desc_ios
          : l.ng_phone_use_cat_apps_desc,
      Icons.apps_outlined,
    ),
    4 => (
      l.ng_phone_use_cat_calendar_title,
      l.ng_phone_use_cat_calendar_desc,
      Icons.event_outlined,
    ),
    5 => (
      l.ng_phone_use_cat_contacts_title,
      l.ng_phone_use_cat_contacts_desc,
      Icons.contacts_outlined,
    ),
    6 => (
      l.ng_phone_use_cat_messaging_title,
      l.ng_phone_use_cat_messaging_desc,
      Icons.sms_outlined,
    ),
    7 => (
      l.ng_phone_use_cat_alarms_title,
      l.ng_phone_use_cat_alarms_desc,
      Icons.alarm_outlined,
    ),
    8 => (
      l.ng_phone_use_cat_location_title,
      _pusBool(
            () => rust_pus.pusCategoryIosDesc(
              isIos: isIos,
              isApps: false,
              isLocation: true,
            ),
          )
          ? l.ng_phone_use_cat_location_desc_ios
          : l.ng_phone_use_cat_location_desc,
      Icons.place_outlined,
    ),
    9 => (
      l.ng_phone_use_cat_notifications_title,
      l.ng_phone_use_cat_notifications_desc,
      Icons.notifications_outlined,
    ),
    10 => (
      l.ng_phone_use_cat_clipboard_title,
      l.ng_phone_use_cat_clipboard_desc,
      Icons.content_paste_outlined,
    ),
    _ => (key, '', Icons.phone_android_outlined),
  };

  static _DisclosureCopy? _disclosureCopy(
    AppLocalizations l,
    String key, {
    required bool isIos,
  }) => switch (_pusDisclosureCode(key)) {
    1 => _DisclosureCopy(
      title: l.ng_phone_use_disclosure_accessibility_title,
      dataAccessed: l.ng_phone_use_disclosure_accessibility_body,
    ),
    2 => _DisclosureCopy(
      title: l.ng_phone_use_disclosure_notifications_title,
      dataAccessed: l.ng_phone_use_disclosure_notifications_body,
    ),
    3 => _DisclosureCopy(
      title: l.ng_phone_use_disclosure_calendar_title,
      dataAccessed: l.ng_phone_use_disclosure_calendar_body,
    ),
    4 => _DisclosureCopy(
      title: l.ng_phone_use_disclosure_contacts_title,
      dataAccessed: l.ng_phone_use_disclosure_contacts_body,
    ),
    5 => _DisclosureCopy(
      title: l.ng_phone_use_disclosure_location_title,
      dataAccessed:
          _pusBool(
            () => rust_pus.pusDisclosureIosBody(isIos: isIos, isLocation: true),
          )
          ? l.ng_phone_use_disclosure_location_body_ios
          : l.ng_phone_use_disclosure_location_body,
    ),
    _ => null,
  };

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_refresh());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Back from Android Settings or a permission dialog: re-read the truth.
    if (state == AppLifecycleState.resumed) unawaited(_refresh());
  }

  Future<void> _refresh() async {
    final generation = ++_generation;
    final status = await _platform.status();
    var audit = const <Map<String, Object?>>[];
    if (status.supported) {
      audit = await _platform
          .audit(limit: 50)
          .catchError((_) => const <Map<String, Object?>>[]);
    }
    bool applyRefresh;
    try {
      applyRefresh = _pusBool(
        () => rust_pus.pusRefreshApply(
          mounted: mounted,
          generationCurrent: generation == _generation,
        ),
      );
    } on _PusPlanError {
      // Plain fence: fresh status still applies, spinner never sticks.
      if (mounted && generation == _generation) {
        setState(() {
          _status = status;
          _audit = audit;
        });
      }
      rethrow;
    }
    if (!applyRefresh) {
      return;
    }
    setState(() {
      _status = status;
      _audit = audit;
    });
  }

  Future<bool> _save(PhoneUseSettings next) async {
    setState(() => _saving = true);
    try {
      final status = await _platform.saveSettings(next);
      if (!mounted) return false;
      setState(() => _status = status);
      unawaited(_refresh());
      return true;
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(_l(context).ng_phone_use_save_failed)),
        );
      }
      return false;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// Shows the prominent in-app disclosure for [disclosureKey] if the user has
  /// not yet agreed to it. Returns true when consent is already recorded or the
  /// user affirmatively tapped "Agree & continue"; false on "Not now".
  Future<bool> _showDisclosureDialog(String disclosureKey) async {
    final l = _l(context);
    final isIos = Theme.of(context).platform == TargetPlatform.iOS;
    final copy = _disclosureCopy(l, disclosureKey, isIos: isIos);
    if (copy == null) return true;
    final agreed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        key: ValueKey('phone-use-disclosure-dialog-$disclosureKey'),
        title: Text(copy.title),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(copy.dataAccessed),
              const SizedBox(height: 12),
              Text(l.ng_phone_use_disclosure_usage_note),
            ],
          ),
        ),
        actions: [
          TextButton(
            key: const ValueKey('phone-use-disclosure-decline'),
            style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l.ng_phone_use_disclosure_not_now),
          ),
          FilledButton(
            key: const ValueKey('phone-use-disclosure-agree'),
            style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l.ng_phone_use_disclosure_agree),
          ),
        ],
      ),
    );
    return agreed == true;
  }

  Future<void> _openAccessWithDisclosure(
    PhoneUseStatus status,
    String disclosureKey,
    Future<bool> Function() action,
  ) async {
    Object? stepPlanError;
    final openCode = _pusCode(
      () => rust_pus.pusOpenAccessCode(
        saving: _saving,
        disclosureAccepted: status.settings.hasAcceptedDisclosure(
          disclosureKey,
        ),
      ),
      2,
    );
    if (openCode == 0) return;
    if (openCode == 1) {
      final agreed = await _showDisclosureDialog(disclosureKey);
      bool stepContinueAgreed;
      try {
        stepContinueAgreed = _pusBool(
          () => rust_pus.pusStepContinue(ok: agreed, mounted: mounted),
        );
      } on _PusPlanError catch (e) {
        if (!agreed || !mounted) rethrow;
        stepPlanError ??= e;
        stepContinueAgreed = true;
      }
      if (!stepContinueAgreed) {
        return;
      }
      final saved = await _save(
        status.settings.copyWith(
          disclosuresAccepted: {
            ...status.settings.disclosuresAccepted,
            disclosureKey,
          },
        ),
      );
      bool stepContinue;
      try {
        stepContinue = _pusBool(
          () => rust_pus.pusStepContinue(ok: saved, mounted: mounted),
        );
      } on _PusPlanError catch (e) {
        // Plain fence: consent already saved; continue, then fail loud.
        if (!saved || !mounted) rethrow;
        stepPlanError ??= e;
        stepContinue = true;
      }
      if (!stepContinue) {
        if (stepPlanError != null) throw stepPlanError;
        return;
      }
    }
    await action();
    if (stepPlanError != null) throw stepPlanError;
  }

  Future<void> _toggleCategory(
    PhoneUseStatus status,
    String key,
    bool enabled,
  ) async {
    Object? stepPlanError;
    final settings = status.settings;
    final disclosureKey0 = PhoneDisclosures.forCategory(key);
    final toggleCode = _pusCode(
      () => rust_pus.pusToggleCode(
        saving: _saving,
        enabled: enabled,
        hasDisclosure: disclosureKey0 != null,
        disclosureAccepted:
            disclosureKey0 != null &&
            settings.disclosuresAccepted.contains(disclosureKey0),
      ),
      3,
    );
    if (toggleCode == 0) return;
    if (toggleCode == 1) {
      await _save(
        settings.copyWith(
          enabled: {...settings.enabled}..remove(key),
          allowWithoutAsking: {...settings.allowWithoutAsking}..remove(key),
        ),
      );
      return;
    }
    final disclosureKey = disclosureKey0;
    var accepted = settings.disclosuresAccepted;
    if (toggleCode == 2 && disclosureKey != null) {
      final agreed = await _showDisclosureDialog(disclosureKey);
      bool stepContinueAgreed;
      try {
        stepContinueAgreed = _pusBool(
          () => rust_pus.pusStepContinue(ok: agreed, mounted: mounted),
        );
      } on _PusPlanError catch (e) {
        if (!agreed || !mounted) rethrow;
        stepPlanError ??= e;
        stepContinueAgreed = true;
      }
      if (!stepContinueAgreed) {
        return;
      }
      accepted = {...accepted, disclosureKey};
    }
    final saved = await _save(
      settings.copyWith(
        enabled: {...settings.enabled, key},
        disclosuresAccepted: accepted,
      ),
    );
    bool stepContinueSaved;
    try {
      stepContinueSaved = _pusBool(
        () => rust_pus.pusStepContinue(ok: saved, mounted: mounted),
      );
    } on _PusPlanError catch (e) {
      if (!saved || !mounted) rethrow;
      stepPlanError ??= e;
      stepContinueSaved = true;
    }
    if (!stepContinueSaved) {
      if (stepPlanError != null) throw stepPlanError;
      return;
    }
    // Runtime permissions are requested only when the user enables that
    // category, never at startup.
    bool requestPermission;
    try {
      requestPermission = _pusBool(
        () => rust_pus.pusRequestPermission(
          isCalendar: key == PhoneCategories.calendar,
          isContacts: key == PhoneCategories.contacts,
          isLocation: key == PhoneCategories.location,
          permissionGranted: status.permissions[key] == true,
        ),
      );
    } on _PusPlanError {
      // Plain fence: category already saved; request plainly if needed.
      final plain =
          (key == PhoneCategories.calendar ||
              key == PhoneCategories.contacts ||
              key == PhoneCategories.location) &&
          status.permissions[key] != true;
      if (plain) unawaited(_platform.requestPermission(key));
      rethrow;
    }
    if (requestPermission) {
      unawaited(_platform.requestPermission(key));
    }
    if (stepPlanError != null) throw stepPlanError;
  }

  void _openGuide() => Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => const PhoneUseRemoteGuidePage()),
  );

  @override
  Widget build(BuildContext context) {
    final c = NgColors.of(context);
    final l = _l(context);
    final isIos = Theme.of(context).platform == TargetPlatform.iOS;
    final status = _status;
    final supported = status?.supportedCategories ?? const <String>{};
    final visibleCategories = [
      for (final k in PhoneCategories.all)
        if (supported.contains(k)) k,
    ];
    final hasAccessRows = _pusBool(
      () => rust_pus.pusHasAccessRows(
        screenRead: supported.contains(PhoneCategories.screenRead),
        screenControl: supported.contains(PhoneCategories.screenControl),
        notifications: supported.contains(PhoneCategories.notifications),
        calendar: supported.contains(PhoneCategories.calendar),
        contacts: supported.contains(PhoneCategories.contacts),
        location: supported.contains(PhoneCategories.location),
      ),
    );
    return Scaffold(
      backgroundColor: c.background,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        // Header semantics for the page title (WCAG 1.3.1).
        title: Semantics(
          container: true,
          header: true,
          label: l.ng_phone_use_title,
          child: ExcludeSemantics(child: Text(l.ng_phone_use_title)),
        ),
      ),
      body: SafeArea(
        top: false,
        child: status == null
            ? Center(
                // Busy with a name (WCAG 4.1.3).
                child: CircularProgressIndicator(semanticsLabel: l.loading),
              )
            : ListView(
                key: const ValueKey('phone-use-settings-list'),
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                children: [
                  _intro(c, l, isIos: isIos),
                  const SizedBox(height: 12),
                  if (_pusBool(
                    () => rust_pus.pusUnavailable(
                      supported: status.supported,
                      visibleCount: visibleCategories.length,
                    ),
                  ))
                    NgCard(
                      child: Text(
                        l.ng_phone_use_unavailable,
                        style: NgType.body.copyWith(color: c.text2),
                      ),
                    )
                  else ...[
                    _master(c, l, status),
                    if (status.settings.masterEnabled) ...[
                      if (hasAccessRows) ...[
                        const SizedBox(height: 16),
                        NgSectionLabel(
                          isIos
                              ? l.ng_phone_use_section_permissions
                              : l.ng_phone_use_section_android_access,
                          trailing:
                              !_pusBool(
                                () => rust_pus.pusNonempty(
                                  count: status
                                      .settings
                                      .disclosuresAccepted
                                      .length,
                                ),
                              )
                              ? null
                              : TextButton(
                                  key: const ValueKey(
                                    'phone-use-reset-disclosures',
                                  ),
                                  style: TextButton.styleFrom(
                                    minimumSize: const Size(0, 48),
                                  ),
                                  onPressed: _saving
                                      ? null
                                      : () => unawaited(
                                          _save(
                                            status.settings.copyWith(
                                              disclosuresAccepted: const {},
                                            ),
                                          ),
                                        ),
                                  child: Text(l.ng_phone_use_reset_disclosures),
                                ),
                        ),
                        _access(c, l, status, supported),
                      ],
                      const SizedBox(height: 16),
                      NgSectionLabel(l.ng_phone_use_section_categories),
                      _categories(
                        c,
                        l,
                        status,
                        visibleCategories,
                        isIos: isIos,
                      ),
                    ],
                    const SizedBox(height: 16),
                    NgSectionLabel(
                      l.ng_phone_use_section_activity,
                      trailing:
                          !_pusBool(
                            () => rust_pus.pusNonempty(count: _audit.length),
                          )
                          ? null
                          : TextButton(
                              key: const ValueKey('phone-use-clear-audit'),
                              style: TextButton.styleFrom(
                                minimumSize: const Size(0, 48),
                              ),
                              onPressed: () async {
                                await _platform.clearAudit();
                                unawaited(_refresh());
                              },
                              child: Text(l.ng_phone_use_clear_activity),
                            ),
                    ),
                    _auditList(c, l),
                  ],
                ],
              ),
      ),
    );
  }

  Widget _intro(NgColors c, AppLocalizations l, {required bool isIos}) =>
      NgCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              container: true,
              header: true,
              label: l.ng_phone_use_intro_heading,
              child: ExcludeSemantics(
                child: Text(
                  l.ng_phone_use_intro_heading,
                  style: NgType.heading.copyWith(color: c.text),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              isIos ? l.ng_phone_use_intro_body_ios : l.ng_phone_use_intro_body,
              style: NgType.body.copyWith(color: c.text2),
            ),
            const SizedBox(height: 12),
            Text(
              isIos
                  ? l.ng_phone_use_intro_servers_ios
                  : l.ng_phone_use_intro_servers,
              style: NgType.body.copyWith(color: c.text),
            ),
            const SizedBox(height: 4),
            TextButton.icon(
              key: const ValueKey('phone-use-remote-guide-link'),
              // >=48dp target (WCAG 2.5.5); flush left like before.
              style: TextButton.styleFrom(
                padding: EdgeInsets.zero,
                minimumSize: const Size(0, 48),
                alignment: Alignment.centerLeft,
              ),
              onPressed: _openGuide,
              icon: const ExcludeSemantics(
                child: Icon(Icons.menu_book_outlined, size: 18),
              ),
              label: Text(l.ng_phone_use_remote_guide_link),
            ),
          ],
        ),
      );

  Widget _master(
    NgColors c,
    AppLocalizations l,
    PhoneUseStatus status,
  ) => NgCard(
    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
    // Title/subtitle and the toggled state read as one
    // named switch node (WCAG 4.1.2); the tile visual is
    // excluded so its unnamed switch node does not split
    // name from state. Same save handler.
    child: Semantics(
      container: true,
      toggled: status.settings.masterEnabled,
      label:
          '${l.ng_phone_use_title} · '
          '${status.settings.masterEnabled ? l.ng_phone_use_master_on : l.ng_phone_use_master_off}',
      onTap: _saving
          ? null
          : () => _save(
              status.settings.copyWith(
                masterEnabled: !status.settings.masterEnabled,
              ),
            ),
      child: ExcludeSemantics(
        child: SwitchListTile(
          key: const ValueKey('phone-use-master'),
          title: Text(l.ng_phone_use_title),
          subtitle: Text(
            status.settings.masterEnabled
                ? l.ng_phone_use_master_on
                : l.ng_phone_use_master_off,
          ),
          value: status.settings.masterEnabled,
          onChanged: _saving
              ? null
              : (v) => _save(status.settings.copyWith(masterEnabled: v)),
        ),
      ),
    ),
  );

  Widget _access(
    NgColors c,
    AppLocalizations l,
    PhoneUseStatus s,
    Set<String> supported,
  ) {
    Widget row(
      String key,
      String title,
      bool ok,
      String okText,
      String fixText,
      VoidCallback fix,
    ) => NgRow(
      key: ValueKey(key),
      icon: ok ? Icons.check_circle_outline : Icons.error_outline,
      title: title,
      subtitle: ok ? okText : fixText,
      trailing: ok
          ? null
          // Named for the access it opens, not a bare "Open"
          // (WCAG 4.1.2), >=48dp (2.5.5). Same handler as the row;
          // the trailing button keeps its own node (never merged).
          : Semantics(
              button: true,
              label: '${l.ng_phone_use_access_open} · $title',
              onTap: fix,
              child: ExcludeSemantics(
                child: TextButton(
                  style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
                  onPressed: fix,
                  child: Text(l.ng_phone_use_access_open),
                ),
              ),
            ),
      onTap: ok ? null : fix,
    );
    final perms = s.permissions;
    return NgCard(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Column(
        children: [
          if (_pusBool(
            () => rust_pus.pusA11YRowShown(
              screenRead: supported.contains(PhoneCategories.screenRead),
              screenControl: supported.contains(PhoneCategories.screenControl),
            ),
          ))
            row(
              'phone-use-a11y',
              l.ng_phone_use_access_a11y_title,
              s.accessibilityEnabled,
              l.ng_phone_use_status_on,
              l.ng_phone_use_access_a11y_fix,
              () => unawaited(
                _openAccessWithDisclosure(
                  s,
                  PhoneDisclosures.accessibility,
                  _platform.openAccessibilitySettings,
                ),
              ),
            ),
          if (supported.contains(PhoneCategories.notifications))
            row(
              'phone-use-notifications',
              l.ng_phone_use_access_notifications_title,
              s.notificationAccessEnabled,
              l.ng_phone_use_status_on,
              l.ng_phone_use_access_notifications_fix,
              () => unawaited(
                _openAccessWithDisclosure(
                  s,
                  PhoneDisclosures.notifications,
                  _platform.openNotificationAccessSettings,
                ),
              ),
            ),
          if (supported.contains(PhoneCategories.calendar))
            row(
              'phone-use-calendar',
              l.ng_phone_use_access_calendar_title,
              perms['calendar'] == true,
              l.ng_phone_use_status_granted,
              l.ng_phone_use_access_calendar_fix,
              () => unawaited(
                _openAccessWithDisclosure(
                  s,
                  PhoneDisclosures.calendar,
                  () => _platform.requestPermission('calendar'),
                ),
              ),
            ),
          if (supported.contains(PhoneCategories.contacts))
            row(
              'phone-use-contacts',
              l.ng_phone_use_access_contacts_title,
              perms['contacts'] == true,
              l.ng_phone_use_status_granted,
              l.ng_phone_use_access_contacts_fix,
              () => unawaited(
                _openAccessWithDisclosure(
                  s,
                  PhoneDisclosures.contacts,
                  () => _platform.requestPermission('contacts'),
                ),
              ),
            ),
          if (supported.contains(PhoneCategories.location))
            row(
              'phone-use-location',
              l.ng_phone_use_access_location_title,
              perms['location'] == true,
              _pusCode(
                        () => rust_pus.pusLocationPrecisionCode(
                          locationOk: perms['location'] == true,
                          fine: perms['locationFine'] == true,
                        ),
                        2,
                      ) ==
                      2
                  ? l.ng_phone_use_location_precise
                  : l.ng_phone_use_location_approximate,
              l.ng_phone_use_access_location_fix,
              () => unawaited(
                _openAccessWithDisclosure(
                  s,
                  PhoneDisclosures.location,
                  () => _platform.requestPermission('location'),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _categories(
    NgColors c,
    AppLocalizations l,
    PhoneUseStatus status,
    List<String> visibleCategories, {
    required bool isIos,
  }) {
    final settings = status.settings;
    return NgCard(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
      child: Column(
        children: [
          for (final key in visibleCategories) ...[
            Builder(
              builder: (_) {
                final info = _categoryInfo(l, key, isIos: isIos);
                return Semantics(
                  container: true,
                  toggled: settings.enabled.contains(key),
                  label: '${info.$1} · ${info.$2}',
                  onTap: _saving
                      ? null
                      : () => unawaited(
                          _toggleCategory(
                            status,
                            key,
                            !settings.enabled.contains(key),
                          ),
                        ),
                  child: ExcludeSemantics(
                    child: SwitchListTile(
                      key: ValueKey('phone-use-cat-$key'),
                      secondary: ExcludeSemantics(child: Icon(info.$3)),
                      title: Text(info.$1),
                      subtitle: Text(info.$2),
                      value: settings.enabled.contains(key),
                      onChanged: _saving
                          ? null
                          : (v) => unawaited(_toggleCategory(status, key, v)),
                    ),
                  ),
                );
              },
            ),
            if (_pusBool(
              () => rust_pus.pusAllowRowShown(
                categoryEnabled: settings.enabled.contains(key),
                hasActions: PhoneCategories.withActions.contains(key),
              ),
            ))
              Padding(
                padding: const EdgeInsets.only(left: 56),
                // Dense tile, but the touch target stays >=48dp
                // (WCAG 2.5.5).
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Semantics(
                    container: true,
                    checked: settings.allowWithoutAsking.contains(key),
                    label: l.ng_phone_use_allow_without_asking,
                    onTap: _saving
                        ? null
                        : () => _save(
                            settings.copyWith(
                              allowWithoutAsking:
                                  {...settings.allowWithoutAsking}
                                    ..removeWhere((e) => e == key)
                                    ..addAll(
                                      settings.allowWithoutAsking.contains(key)
                                          ? const {}
                                          : {key},
                                    ),
                            ),
                          ),
                    child: ExcludeSemantics(
                      child: CheckboxListTile(
                        key: ValueKey('phone-use-allow-$key'),
                        dense: true,
                        title: Text(l.ng_phone_use_allow_without_asking),
                        value: settings.allowWithoutAsking.contains(key),
                        onChanged: _saving
                            ? null
                            : (v) => _save(
                                settings.copyWith(
                                  allowWithoutAsking:
                                      {...settings.allowWithoutAsking}
                                        ..removeWhere((e) => e == key)
                                        ..addAll(v == true ? {key} : const {}),
                                ),
                              ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _auditList(NgColors c, AppLocalizations l) {
    if (!_pusBool(() => rust_pus.pusNonempty(count: _audit.length))) {
      return NgCard(
        child: Text(
          l.ng_phone_use_no_activity,
          style: NgType.body.copyWith(color: c.text2),
        ),
      );
    }
    return NgCard(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Column(
        children: [
          for (final e in _audit)
            Builder(
              builder: (_) {
                final code = _pusCode(
                  () => rust_pus.pusAuditRowCode(
                    allowed: e['allowed'] == true,
                    resultIsOk: e['result'] == 'ok',
                    hasTarget: e['target_package'] != null,
                  ),
                  7,
                );
                return NgRow(
                  icon: code & 1 != 0 ? Icons.check : Icons.block,
                  // Blocked must not be icon/colour only (WCAG
                  // 1.4.1); allowed rows already say their result
                  // in the subtitle.
                  semanticLabelSuffix: code & 1 != 0 ? null : l.ng_goal_blocked,
                  title: '${e['tool']}',
                  subtitle: [
                    if (code & 2 != 0) '${e['result']}',
                    if (code & 4 != 0) '${e['target_package']}',
                    _time(e['ts']),
                  ].join(' · '),
                );
              },
            ),
        ],
      ),
    );
  }

  static String _time(Object? ts) {
    if (ts is! num) return '';
    final t = DateTime.fromMillisecondsSinceEpoch(ts.toInt());
    String two(int v) => v.toString().padLeft(2, '0');
    return '${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}';
  }
}
