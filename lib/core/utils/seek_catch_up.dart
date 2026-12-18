/// Direction-aware release test for a retained scrub fraction.
///
/// After a committed seek settles as applied, the thumb stays at the
/// scrub target until the native position demonstrably catches up;
/// releasing on settle alone flickers back to the pre-seek position
/// whenever the player has not emitted the new position yet (paused
/// players may not emit at all). [originMs] is the native position
/// when the committed seek was submitted, [targetMs] the scrub
/// target, [positionMs] the latest native position.
///
/// - Within the threshold (5% of duration, capped at 250 ms so short
///   media does not catch up from most of the clip away) always
///   releases: the position is the target, paused or not.
/// - Forward seek: any position at/past `target - threshold`
///   releases, including playing overshoot past the target.
/// - Backward seek: any position at/before `target + threshold`
///   releases, including landing below the target. A position still
///   above the target is ambiguous — a stale pre-seek emit near the
///   origin, or playing overshoot after landing — so while playing
///   it releases only once it has clearly left the origin's
///   neighbourhood (moved toward the target, or played past where
///   the seek started); the retained thumb can therefore never stick
///   forever while playback moves on. Paused above-target positions
///   keep the retained target (the correct display) until playback
///   or a new scrub takes over.
bool seekCatchUpReached({
  required int positionMs,
  required int targetMs,
  required int originMs,
  required int durationMs,
  required bool playing,
}) {
  if (durationMs <= 0) return false;
  final relative = durationMs ~/ 20;
  final threshold = relative > 250 ? 250 : relative;
  if ((positionMs - targetMs).abs() <= threshold) return true;
  if (targetMs >= originMs) {
    // Forward (or stationary) seek: overshoot past the target is
    // catch-up, a position still short of it is not.
    return positionMs > targetMs;
  }
  // Backward seek.
  if (positionMs < targetMs) return true;
  if (!playing) return false;
  return positionMs < originMs - threshold || positionMs > originMs + threshold;
}
