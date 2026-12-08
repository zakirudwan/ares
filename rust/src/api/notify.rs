//! Notification routing decisions from
//! `lib/core/services/turn_notification_service.dart`: stable ids,
//! channel/importance selection, and event identity encoding.
//!
//! Posting, permission, throttle state, and platform plugins stay Dart;
//! Dart keeps the original expressions as fallback when the native
//! library is unavailable.

fn stable_hash(identity: &str) -> u32 {
    // FNV-1a over UTF-8, same as Dart `_stableHash`.
    let mut hash: u32 = 0x811c_9dc5;
    for byte in identity.bytes() {
        hash = (hash ^ u32::from(byte)).wrapping_mul(0x0100_0193);
    }
    hash & 0x0fff_ffff
}

/// Dart `notificationIdFor`.
#[flutter_rust_bridge::frb(sync)]
pub fn notify_turn_id(identity: String) -> i32 {
    (0x1000_0000 | stable_hash(&identity)) as i32
}

/// Dart `ongoingChatNotificationIdFor` (identity is the JSON pair).
#[flutter_rust_bridge::frb(sync)]
pub fn notify_ongoing_chat_id(connection_id: String, local_session_id: String) -> i32 {
    let identity = serde_json::to_string(&[connection_id, local_session_id])
        .unwrap_or_default();
    (0x2000_0000 | stable_hash(&identity)) as i32
}

/// Dart `channelFor`: 0 attention, 1 turn, 2 background, 3 notices,
/// -1 unknown kind (Dart falls back).
#[flutter_rust_bridge::frb(sync)]
pub fn notify_channel_code(kind: String) -> i32 {
    match kind.as_str() {
        "approval" | "input" => 0,
        "turnDone" | "turnError" => 1,
        "backgroundDone" => 2,
        "credits" | "plugin" => 3,
        _ => -1,
    }
}

/// Dart `importanceFor`: 0 low, 1 default, 2 high, -1 unknown kind.
#[flutter_rust_bridge::frb(sync)]
pub fn notify_importance_code(kind: String) -> i32 {
    match kind.as_str() {
        "approval" | "input" => 2,
        "backgroundDone" => 0,
        "turnDone" | "turnError" | "credits" | "plugin" => 1,
        _ => -1,
    }
}

/// Dart `_turnIdentity`: JSON triple of scoped connection, session, turn.
#[flutter_rust_bridge::frb(sync)]
pub fn notify_turn_identity(
    scoped_connection: String,
    session_id: Option<String>,
    turn_id: String,
) -> String {
    serde_json::to_string(&[
        scoped_connection,
        session_id.unwrap_or_default(),
        turn_id,
    ])
    .unwrap_or_default()
}

/// Dart `showKind` identity: JSON quadruple of kind, scoped connection,
/// session, event.
#[flutter_rust_bridge::frb(sync)]
pub fn notify_kind_identity(
    kind: String,
    scoped_connection: String,
    session_id: Option<String>,
    event_id: String,
) -> String {
    serde_json::to_string(&[
        kind,
        scoped_connection,
        session_id.unwrap_or_default(),
        event_id,
    ])
    .unwrap_or_default()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn ids_match_dart_fnv() {
        // Empty identity: hash stays the offset basis masked to 28 bits.
        assert_eq!(notify_turn_id(String::new()), 0x1000_0000 | 0x011c_9dc5);
        assert_eq!(
            notify_ongoing_chat_id("c".into(), "s".into()),
            notify_ongoing_chat_id("c".into(), "s".into())
        );
        assert_ne!(
            notify_ongoing_chat_id("c".into(), "s".into()),
            notify_ongoing_chat_id("s".into(), "c".into())
        );
        assert!(notify_turn_id("turn-1".into()) >= 0x1000_0000);
    }

    #[test]
    fn routing_and_identity() {
        assert_eq!(notify_channel_code("approval".into()), 0);
        assert_eq!(notify_channel_code("turnError".into()), 1);
        assert_eq!(notify_channel_code("backgroundDone".into()), 2);
        assert_eq!(notify_channel_code("plugin".into()), 3);
        assert_eq!(notify_channel_code("nope".into()), -1);
        assert_eq!(notify_importance_code("input".into()), 2);
        assert_eq!(notify_importance_code("backgroundDone".into()), 0);
        assert_eq!(notify_importance_code("credits".into()), 1);
        assert_eq!(
            notify_turn_identity("scope".into(), None, "t".into()),
            "[\"scope\",\"\",\"t\"]"
        );
        assert_eq!(
            notify_kind_identity("turnDone".into(), "".into(), Some("s".into()), "e".into()),
            "[\"turnDone\",\"\",\"s\",\"e\"]"
        );
    }
}
