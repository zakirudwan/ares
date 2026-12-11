//! Pure decisions from `core/widgets/gateway_approval_dialog.dart`.
//! Only flags/codes/counts cross; description/command/path/host/l10n stay Dart.
//! Choice index contract (GatewayApprovalChoice order, do not reorder):
//! once=0 session=1 always=2 deny=3.
//! Kind index contract (GatewayApprovalKind order, do not reorder):
//! command=0 access=1 network=2.

#[flutter_rust_bridge::frb(sync)]
pub fn gad_respond_code(busy: bool, choice_idx: i64, confirm_always: bool) -> i64 {
    if busy {
        0
    } else if choice_idx == 2 && !confirm_always {
        1
    } else {
        2
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn gad_after_success_code(mounted: bool, route_active: bool, route_current: bool) -> i64 {
    if !mounted || !route_active {
        0
    } else if route_current {
        1
    } else {
        2
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn gad_after_error_code(mounted: bool) -> i64 {
    if mounted {
        1
    } else {
        0
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn gad_label_code(choice_idx: i64, confirm_always: bool) -> i64 {
    match choice_idx {
        0 => 0,
        1 => 1,
        2 => {
            if confirm_always {
                3
            } else {
                2
            }
        }
        _ => 4,
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn gad_scope_code(kind_idx: i64, choice_idx: i64) -> i64 {
    let base = match kind_idx {
        1 => 0,
        2 => 4,
        _ => 8,
    };
    base + choice_idx.clamp(0, 3)
}
#[flutter_rust_bridge::frb(sync)]
pub fn gad_icon_code(choice_idx: i64) -> i64 {
    choice_idx.clamp(0, 3)
}
#[flutter_rust_bridge::frb(sync)]
pub fn gad_title_code(kind_idx: i64) -> i64 {
    match kind_idx {
        1 => 0,
        2 => 1,
        _ => 2,
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn gad_access_label_code(folder_access_code: i64) -> i64 {
    folder_access_code.clamp(0, 2)
}
#[flutter_rust_bridge::frb(sync)]
pub fn gad_can_pop_code(busy: bool) -> i64 {
    if busy {
        0
    } else {
        1
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn gad_header_icon_code(kind_idx: i64) -> i64 {
    if kind_idx == 0 {
        0
    } else {
        1
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn gad_access_section_code(kind_idx: i64) -> i64 {
    if kind_idx == 1 {
        1
    } else {
        0
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn gad_network_section_code(kind_idx: i64) -> i64 {
    if kind_idx == 2 {
        1
    } else {
        0
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn gad_command_section_code(kind_idx: i64, command_nonempty: bool) -> i64 {
    if kind_idx == 0 && command_nonempty {
        1
    } else {
        0
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn gad_folder_path_code(path_nonempty: bool) -> i64 {
    if path_nonempty {
        1
    } else {
        0
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn gad_host_code(host_nonempty: bool) -> i64 {
    if host_nonempty {
        1
    } else {
        0
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn gad_confirm_warning_code(confirm_always: bool) -> i64 {
    if confirm_always {
        1
    } else {
        0
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn gad_error_code(has_error: bool) -> i64 {
    if has_error {
        1
    } else {
        0
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn gad_button_enabled_code(busy: bool) -> i64 {
    if busy {
        0
    } else {
        1
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn gad_button_spinner_code(submitting_is_choice: bool) -> i64 {
    if submitting_is_choice {
        1
    } else {
        0
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn gad_button_style_code(choice_idx: i64) -> i64 {
    if choice_idx == 3 {
        1
    } else {
        0
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn gad_busy_code(has_submitting: bool) -> i64 {
    if has_submitting {
        1
    } else {
        0
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn gateway_approval_dialog_decisions() {
        assert_eq!(gad_respond_code(true, 2, false), 0);
        assert_eq!(gad_respond_code(false, 2, false), 1);
        assert_eq!(gad_respond_code(false, 2, true), 2);
        assert_eq!(gad_respond_code(false, 0, false), 2);
        assert_eq!(gad_after_success_code(false, true, true), 0);
        assert_eq!(gad_after_success_code(true, false, true), 0);
        assert_eq!(gad_after_success_code(true, true, true), 1);
        assert_eq!(gad_after_success_code(true, true, false), 2);
        assert_eq!(gad_after_error_code(true), 1);
        assert_eq!(gad_after_error_code(false), 0);
        assert_eq!(gad_label_code(2, false), 2);
        assert_eq!(gad_label_code(2, true), 3);
        assert_eq!(gad_label_code(3, true), 4);
        assert_eq!(gad_scope_code(1, 0), 0);
        assert_eq!(gad_scope_code(2, 3), 7);
        assert_eq!(gad_scope_code(0, 2), 10);
        assert_eq!(gad_icon_code(1), 1);
        assert_eq!(gad_title_code(1), 0);
        assert_eq!(gad_title_code(2), 1);
        assert_eq!(gad_title_code(0), 2);
        assert_eq!(gad_access_label_code(2), 2);
        assert_eq!(gad_can_pop_code(true), 0);
        assert_eq!(gad_can_pop_code(false), 1);
        assert_eq!(gad_header_icon_code(0), 0);
        assert_eq!(gad_header_icon_code(1), 1);
        assert_eq!(gad_access_section_code(1), 1);
        assert_eq!(gad_network_section_code(1), 0);
        assert_eq!(gad_command_section_code(0, true), 1);
        assert_eq!(gad_command_section_code(0, false), 0);
        assert_eq!(gad_folder_path_code(false), 0);
        assert_eq!(gad_host_code(true), 1);
        assert_eq!(gad_confirm_warning_code(true), 1);
        assert_eq!(gad_error_code(false), 0);
        assert_eq!(gad_button_enabled_code(true), 0);
        assert_eq!(gad_button_spinner_code(true), 1);
        assert_eq!(gad_button_style_code(3), 1);
        assert_eq!(gad_button_style_code(0), 0);
        assert_eq!(gad_busy_code(true), 1);
    }
}
