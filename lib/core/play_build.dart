/// True in the Google Play bundle (`--dart-define=ARES_PLAY_BUILD=true`;
/// the define name is kept for build-script compatibility).
///
/// Build-time distribution policy: the Play bundle ships without the
/// accessibility service, so Phone use has no screen categories there.
const isPlayBuild = bool.fromEnvironment('ARES_PLAY_BUILD');
