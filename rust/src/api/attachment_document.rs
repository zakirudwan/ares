//! Pre-flight input plan from `attachment_document_service.dart`.
//!
//! Only flags and counts cross the bridge; bytes, extension, paths and
//! content stay in Dart. This runs on the main isolate in `preview()`
//! only; the worker-isolate parser keeps the original Dart validation.

/// Input plan: 1 = snapshot and parse, 0 = failed preview.
///
/// Mirrors `_validInput`: every limit positive, a supported Office
/// extension (equality flags computed in Dart), non-empty bytes within
/// the compressed-size limit.
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn ad_input_plan(
    is_docx: bool,
    is_xlsx: bool,
    is_pptx: bool,
    byte_count: i64,
    max_compressed_bytes: i64,
    max_entries: i64,
    max_entry_bytes: i64,
    max_inflated_bytes: i64,
    max_text_characters: i64,
    max_xml_events: i64,
    max_xml_depth: i64,
    max_shared_strings: i64,
    max_sections: i64,
) -> i64 {
    let limits_valid = max_compressed_bytes > 0
        && max_entries > 0
        && max_entry_bytes > 0
        && max_inflated_bytes > 0
        && max_text_characters > 0
        && max_xml_events > 0
        && max_xml_depth > 0
        && max_shared_strings > 0
        && max_sections > 0;
    if limits_valid
        && (is_docx || is_xlsx || is_pptx)
        && byte_count > 0
        && byte_count <= max_compressed_bytes
    {
        1
    } else {
        0
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn plan(is_docx: bool, is_xlsx: bool, is_pptx: bool, byte_count: i64) -> i64 {
        ad_input_plan(
            is_docx, is_xlsx, is_pptx, byte_count, 100, 10, 10, 10, 10, 10, 10, 10, 10,
        )
    }

    #[test]
    fn accepts_supported_nonempty_within_limit() {
        assert_eq!(plan(true, false, false, 1), 1);
        assert_eq!(plan(false, true, false, 100), 1);
        assert_eq!(plan(false, false, true, 50), 1);
    }

    #[test]
    fn rejects_unsupported_empty_and_oversized() {
        assert_eq!(plan(false, false, false, 50), 0);
        assert_eq!(plan(true, false, false, 0), 0);
        assert_eq!(plan(true, false, false, 101), 0);
    }

    #[test]
    fn rejects_any_nonpositive_limit() {
        for bad in 0..9 {
            let mut limits = [100i64, 10, 10, 10, 10, 10, 10, 10, 10];
            limits[bad] = 0;
            assert_eq!(
                ad_input_plan(
                    true, false, false, 1, limits[0], limits[1], limits[2], limits[3],
                    limits[4], limits[5], limits[6], limits[7], limits[8],
                ),
                0
            );
            limits[bad] = -1;
            assert_eq!(
                ad_input_plan(
                    true, false, false, 1, limits[0], limits[1], limits[2], limits[3],
                    limits[4], limits[5], limits[6], limits[7], limits[8],
                ),
                0
            );
        }
    }
}
