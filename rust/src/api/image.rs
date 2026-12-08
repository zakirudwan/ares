//! Rust sanitizer for still attachment images.
//!
//! The Dart path remains the fallback for animated PNG/WebP (which it
//! preserves as APNG) and for platforms where the native library cannot
//! load. This port decodes JPEG/PNG/WebP, applies EXIF orientation, and
//! re-encodes without metadata: JPEG stays JPEG at quality 85, PNG/WebP
//! become PNG, matching `AttachmentDraftService.prepareImage`.

use std::io::Cursor;

use image::codecs::jpeg::JpegEncoder;
use image::codecs::png::{CompressionType, FilterType, PngEncoder};
use image::{DynamicImage, ImageDecoder, ImageEncoder, ImageFormat, ImageReader, Limits};

/// Keep in sync with `maxAttachmentImagePixels` in Dart.
const MAX_PIXELS: u64 = 50_000_000;
const MAX_DIMENSION: u32 = 32_768;
const MAX_ALLOC: u64 = 256 * 1024 * 1024;

fn detect_format(input: &[u8]) -> Result<ImageFormat, String> {
    if input.len() >= 3 && input[0] == 0xff && input[1] == 0xd8 && input[2] == 0xff {
        Ok(ImageFormat::Jpeg)
    } else if input.len() >= 8 && input[..8] == [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a] {
        Ok(ImageFormat::Png)
    } else if input.len() >= 12 && &input[..4] == b"RIFF" && &input[8..12] == b"WEBP" {
        Ok(ImageFormat::WebP)
    } else {
        Err("unsupported image format".to_string())
    }
}

/// Dimensions from the container header, before any pixel allocation.
/// Decoders do not all stop at the header, so the pixel cap is enforced
/// here first (a tiny file can declare a decompression bomb).
fn header_dimensions(input: &[u8], format: ImageFormat) -> Option<(u32, u32)> {
    match format {
        ImageFormat::Png => {
            if input.len() < 24 || &input[12..16] != b"IHDR" {
                return None;
            }
            Some((
                u32::from_be_bytes(input[16..20].try_into().ok()?),
                u32::from_be_bytes(input[20..24].try_into().ok()?),
            ))
        }
        ImageFormat::Jpeg => {
            let mut offset = 2usize;
            while offset + 4 <= input.len() {
                if input[offset] != 0xff {
                    return None;
                }
                let marker = input[offset + 1];
                offset += 2;
                // Standalone markers carry no length.
                if marker == 0xd8 || marker == 0x01 || (0xd0..=0xd7).contains(&marker) {
                    continue;
                }
                if offset + 2 > input.len() {
                    return None;
                }
                let length = usize::from(u16::from_be_bytes(
                    input[offset..offset + 2].try_into().ok()?,
                ));
                if length < 2 || offset + length > input.len() {
                    return None;
                }
                // SOF0/1/2/3/5/6/7/9/10/11/13/14/15 hold frame dimensions.
                if matches!(
                    marker,
                    0xc0 | 0xc1
                        | 0xc2
                        | 0xc3
                        | 0xc5
                        | 0xc6
                        | 0xc7
                        | 0xc9
                        | 0xca
                        | 0xcb
                        | 0xcd
                        | 0xce
                        | 0xcf
                ) {
                    if length < 7 {
                        return None;
                    }
                    let height = u32::from(u16::from_be_bytes(
                        input[offset + 3..offset + 5].try_into().ok()?,
                    ));
                    let width = u32::from(u16::from_be_bytes(
                        input[offset + 5..offset + 7].try_into().ok()?,
                    ));
                    return Some((width, height));
                }
                if marker == 0xda {
                    return None; // scan data before any frame header
                }
                offset += length;
            }
            None
        }
        ImageFormat::WebP => {
            if input.len() < 21 {
                return None;
            }
            match &input[12..16] {
                b"VP8X" if input.len() >= 30 => {
                    let width = 1
                        + u32::from(input[24])
                        + (u32::from(input[25]) << 8)
                        + (u32::from(input[26]) << 16);
                    let height = 1
                        + u32::from(input[27])
                        + (u32::from(input[28]) << 8)
                        + (u32::from(input[29]) << 16);
                    Some((width, height))
                }
                b"VP8L" if input.len() >= 25 && input[20] == 0x2f => {
                    let bits = u32::from_le_bytes(input[21..25].try_into().ok()?);
                    Some(((bits & 0x3fff) + 1, ((bits >> 14) & 0x3fff) + 1))
                }
                b"VP8 " if input.len() >= 30 => {
                    // Frame tag (3) + start code (3) + scaling/dimensions.
                    let width =
                        u32::from(u16::from_le_bytes(input[26..28].try_into().ok()?) & 0x3fff);
                    let height =
                        u32::from(u16::from_le_bytes(input[28..30].try_into().ok()?) & 0x3fff);
                    Some((width, height))
                }
                _ => None,
            }
        }
        _ => None,
    }
}

fn check_dimensions(width: u32, height: u32) -> Result<(), String> {
    if width == 0
        || height == 0
        || width > MAX_DIMENSION
        || height > MAX_DIMENSION
        || u64::from(width) * u64::from(height) > MAX_PIXELS
    {
        return Err("image dimensions exceed the attachment limit".to_string());
    }
    Ok(())
}

/// Sanitize one still attachment image. Runs on flutter_rust_bridge's
/// thread pool, so the UI isolate never blocks on decode/encode.
pub fn sanitize_attachment_image(input: Vec<u8>, jpeg_output: bool) -> Result<Vec<u8>, String> {
    let format = detect_format(&input)?;
    if jpeg_output != (format == ImageFormat::Jpeg) {
        return Err("output format does not match input format".to_string());
    }
    if let Some((width, height)) = header_dimensions(&input, format) {
        check_dimensions(width, height)?;
    }

    let mut reader = ImageReader::with_format(Cursor::new(&input), format);
    let mut limits = Limits::default();
    limits.max_image_width = Some(MAX_DIMENSION);
    limits.max_image_height = Some(MAX_DIMENSION);
    limits.max_alloc = Some(MAX_ALLOC);
    reader.limits(limits);
    let mut decoder = reader
        .into_decoder()
        .map_err(|error| format!("image decode failed: {error}"))?;
    let (width, height) = decoder.dimensions();
    check_dimensions(width, height)?;
    if decoder.total_bytes() > MAX_ALLOC {
        return Err("image dimensions exceed the attachment limit".to_string());
    }
    let orientation = decoder
        .orientation()
        .unwrap_or(image::metadata::Orientation::NoTransforms);
    let mut image = DynamicImage::from_decoder(decoder)
        .map_err(|error| format!("image decode failed: {error}"))?;
    image.apply_orientation(orientation);

    let mut output = Vec::new();
    if jpeg_output {
        // JPEG has no alpha. Preserve grayscale where possible; otherwise
        // drop alpha exactly like the Dart encoder does.
        match &image {
            DynamicImage::ImageLuma8(buffer) => {
                JpegEncoder::new_with_quality(&mut output, 85)
                    .write_image(
                        buffer.as_raw(),
                        buffer.width(),
                        buffer.height(),
                        image::ExtendedColorType::L8,
                    )
                    .map_err(|error| format!("image encode failed: {error}"))?;
            }
            DynamicImage::ImageLumaA8(buffer) => {
                let luma = DynamicImage::ImageLumaA8(buffer.clone()).to_luma8();
                JpegEncoder::new_with_quality(&mut output, 85)
                    .write_image(
                        luma.as_raw(),
                        luma.width(),
                        luma.height(),
                        image::ExtendedColorType::L8,
                    )
                    .map_err(|error| format!("image encode failed: {error}"))?;
            }
            _ => {
                let rgb = image.to_rgb8();
                JpegEncoder::new_with_quality(&mut output, 85)
                    .write_image(
                        rgb.as_raw(),
                        rgb.width(),
                        rgb.height(),
                        image::ExtendedColorType::Rgb8,
                    )
                    .map_err(|error| format!("image encode failed: {error}"))?;
            }
        }
    } else {
        PngEncoder::new_with_quality(&mut output, CompressionType::Default, FilterType::Adaptive)
            .write_image(
                image.as_bytes(),
                image.width(),
                image.height(),
                image.color().into(),
            )
            .map_err(|error| format!("image encode failed: {error}"))?;
    }
    Ok(output)
}

#[cfg(test)]
mod tests {
    use super::sanitize_attachment_image;
    use image::{DynamicImage, ImageBuffer, ImageEncoder, Rgba};

    fn rgba_png(width: u32, height: u32) -> Vec<u8> {
        let image = DynamicImage::ImageRgba8(ImageBuffer::from_pixel(
            width,
            height,
            Rgba([10, 20, 30, 128]),
        ));
        let mut bytes = Vec::new();
        image
            .write_to(
                &mut std::io::Cursor::new(&mut bytes),
                image::ImageFormat::Png,
            )
            .unwrap();
        bytes
    }

    #[test]
    fn png_round_trips_with_alpha() {
        let output = sanitize_attachment_image(rgba_png(3, 2), false).unwrap();
        let decoded = image::load_from_memory(&output).unwrap();
        assert_eq!((decoded.width(), decoded.height()), (3, 2));
        assert_eq!(decoded.to_rgba8().get_pixel(0, 0).0, [10, 20, 30, 128]);
    }

    #[test]
    fn jpeg_exif_orientation_is_baked_and_metadata_dropped() {
        // 4x2 JPEG with a minimal little-endian TIFF EXIF chunk:
        // orientation (0x0112) = 6 (rotate 90 CW), plus a GPS-ish marker
        // in the image description would need a second IFD entry; the
        // orientation entry alone proves EXIF was present and is gone.
        let image =
            DynamicImage::ImageRgb8(ImageBuffer::from_pixel(4, 2, image::Rgb([200, 30, 30])));
        let mut jpeg = Vec::new();
        let mut encoder = image::codecs::jpeg::JpegEncoder::new_with_quality(&mut jpeg, 90);
        let exif: Vec<u8> = vec![
            0x49, 0x49, 42, 0, 8, 0, 0, 0, // TIFF header, IFD at offset 8
            1, 0, // one entry
            0x12, 0x01, 3, 0, 1, 0, 0, 0, 6, 0, 0, 0, // orientation = 6
            0, 0, 0, 0, // no next IFD
        ];
        encoder.set_exif_metadata(exif).unwrap();
        encoder
            .write_image(image.as_bytes(), 4, 2, image::ExtendedColorType::Rgb8)
            .unwrap();
        assert!(jpeg.windows(4).any(|window| window == b"Exif"));

        let output = sanitize_attachment_image(jpeg, true).unwrap();
        let decoded = image::load_from_memory(&output).unwrap();
        assert_eq!((decoded.width(), decoded.height()), (2, 4));
        assert!(!output.windows(4).any(|window| window == b"Exif"));
    }

    #[test]
    fn oversized_dimensions_are_rejected_before_decode() {
        // PNG signature + IHDR declaring 10000x6000 (60 MP) with no IDAT:
        // the limit must trip on dimensions, not on missing pixel data.
        let mut png = vec![0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a];
        png.extend_from_slice(&13u32.to_be_bytes());
        png.extend_from_slice(b"IHDR");
        png.extend_from_slice(&10_000u32.to_be_bytes());
        png.extend_from_slice(&6_000u32.to_be_bytes());
        png.extend_from_slice(&[8, 6, 0, 0, 0]);
        png.extend_from_slice(&0x1ad9_c82fu32.to_be_bytes()); // IHDR CRC
        let error = sanitize_attachment_image(png, false).unwrap_err();
        assert!(error.contains("limit"), "{error}");
    }

    #[test]
    fn unsupported_and_mismatched_formats_are_rejected() {
        assert!(sanitize_attachment_image(b"GIF89a".to_vec(), false).is_err());
        assert!(sanitize_attachment_image(rgba_png(1, 1), true).is_err());
    }
}
