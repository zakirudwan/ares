//! Managed SSH registry validation.
//!
//! Dart keeps the dashboard calls, consent re-read, host-key
//! handling and the original logic as fallback. Only the
//! method, kind and port decisions move.

/// Method code: 0 GET, 1 POST, 2 DELETE, -1 invalid.
#[flutter_rust_bridge::frb(sync)]
pub fn managed_ssh_method_code(method: String) -> i32 {
    match method.as_str() {
        "GET" => 0,
        "POST" => 1,
        "DELETE" => 2,
        _ => -1,
    }
}

/// 1 when the registry row kind is an SSH connection.
#[flutter_rust_bridge::frb(sync)]
pub fn managed_ssh_kind_code(kind: String) -> i32 {
    if kind == "ssh" {
        1
    } else {
        0
    }
}

/// The port when it is a valid TCP port, -1 otherwise. Dart
/// passes -1 for non-int values and clamps oversized ints.
#[flutter_rust_bridge::frb(sync)]
pub fn managed_ssh_port_code(port: i32) -> i32 {
    if (1..=65535).contains(&port) {
        port
    } else {
        -1
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn managed_ssh_matches_dart() {
        assert_eq!(managed_ssh_method_code("GET".into()), 0);
        assert_eq!(managed_ssh_method_code("POST".into()), 1);
        assert_eq!(managed_ssh_method_code("DELETE".into()), 2);
        assert_eq!(managed_ssh_method_code("PUT".into()), -1);
        assert_eq!(managed_ssh_method_code("get".into()), -1);
        assert_eq!(managed_ssh_kind_code("ssh".into()), 1);
        assert_eq!(managed_ssh_kind_code("local".into()), 0);
        assert_eq!(managed_ssh_port_code(22), 22);
        assert_eq!(managed_ssh_port_code(65535), 65535);
        assert_eq!(managed_ssh_port_code(0), -1);
        assert_eq!(managed_ssh_port_code(65536), -1);
        assert_eq!(managed_ssh_port_code(-1), -1);
    }
}
