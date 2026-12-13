//! `shelf@2`'s whole-file transforms (ADR-0029, decision 4; the spec's
//! "Transform"): a JPEG repacked as JPEG XL that gives back the original
//! bytes, and a PNG's pixels as lossless JPEG XL, only when the person
//! has agreed. Lossless and checked: a transform is kept only when
//! decoding it, with the decoder every platform reads with (`jxl-oxide`,
//! pure Rust, the browser's too), gives back the original exactly, and
//! when it saves at least 2%.
//!
//! Encoding needs libjxl (`dutiva-jxl`, feature `shelf_jxl`, native
//! builds); decoding needs only `jxl-oxide`, so every build reads what any
//! build kept. Nothing here logs.

#[cfg(feature = "shelf_jxl")]
use crate::shelf_pack::saves;
use crate::shelf_pack::{Manifest, PngLayout, Transform};

/// Whether this build makes transforms (has libjxl's encoder).
pub const CAN_ENCODE: bool = cfg!(feature = "shelf_jxl");

/// The original JPEG from a JPEG XL that carries its reconstruction data.
#[must_use]
pub fn jpeg_of(jxl: &[u8]) -> Option<Vec<u8>> {
    let image = jxl_oxide::JxlImage::builder()
        .read(std::io::Cursor::new(jxl))
        .ok()?;
    let mut out = Vec::new();
    image.reconstruct_jpeg(&mut out).ok()?;
    Some(out)
}

/// The pixels of a lossless JPEG XL, as `layout` says: rows top to
/// bottom, channels interleaved, 16-bit samples big-endian.
#[must_use]
pub fn pixels_of(jxl: &[u8], layout: &PngLayout) -> Option<Vec<u8>> {
    let image = jxl_oxide::JxlImage::builder()
        .read(std::io::Cursor::new(jxl))
        .ok()?;
    if image.width() != layout.width || image.height() != layout.height {
        return None;
    }
    let render = image.render_frame(0).ok()?;
    let mut stream = render.stream();
    if stream.channels() != u32::from(layout.channels) {
        return None;
    }
    let n = usize::try_from(layout.samples()).ok()?;
    if layout.bytes == 1 {
        let mut buf = vec![0u8; n];
        (stream.write_to_buffer(&mut buf) == n).then_some(buf)
    } else {
        let mut buf = vec![0u16; n];
        if stream.write_to_buffer(&mut buf) != n {
            return None;
        }
        Some(buf.iter().flat_map(|s| s.to_be_bytes()).collect())
    }
}

/// A PNG of these pixels: what export writes for a `png_jxl_pixels` item.
#[must_use]
pub fn png_of(layout: &PngLayout, pixels: &[u8]) -> Option<Vec<u8>> {
    use image::ExtendedColorType as C;
    use image::ImageEncoder;
    let color = match (layout.channels, layout.bytes) {
        (1, 1) => C::L8,
        (2, 1) => C::La8,
        (3, 1) => C::Rgb8,
        (4, 1) => C::Rgba8,
        (1, 2) => C::L16,
        (2, 2) => C::La16,
        (3, 2) => C::Rgb16,
        (4, 2) => C::Rgba16,
        _ => return None,
    };
    // The encoder takes 16-bit samples in the machine's order.
    let native: Vec<u8>;
    let buf = if layout.bytes == 2 {
        native = pixels
            .as_chunks::<2>()
            .0
            .iter()
            .flat_map(|s| u16::from_be_bytes(*s).to_ne_bytes())
            .collect();
        &native
    } else {
        pixels
    };
    let mut out = Vec::new();
    image::codecs::png::PngEncoder::new(&mut out)
        .write_image(buf, layout.width, layout.height, color)
        .ok()?;
    Some(out)
}

/// sRGB's own gamma as `gAMA` writes it (1/2.2, times 100,000).
const SRGB_GAMMA: u32 = 45_455;

/// Whether a PNG holds only what its pixels say, give or take what the
/// founder allowed to be dropped (2026-11-25): its physical size (`pHYs`,
/// DPI) and a gamma that is sRGB's own (`gAMA` at 1/2.2). No colour
/// profile, other gamma, chromaticities, text or other chunk a fresh PNG of
/// the same pixels would lose, and no animation. Only such a PNG is
/// transformed.
#[must_use]
pub fn plain_png(png: &[u8]) -> bool {
    const SIGNATURE: &[u8] = b"\x89PNG\r\n\x1a\n";
    const KEPT: [&[u8; 4]; 7] = [
        b"IHDR", b"PLTE", b"tRNS", b"IDAT", b"IEND", b"sRGB", b"pHYs",
    ];
    if !png.starts_with(SIGNATURE) {
        return false;
    }
    let mut at = SIGNATURE.len();
    while let Some(head) = png.get(at..at + 8) {
        let len = u32::from_be_bytes([head[0], head[1], head[2], head[3]]) as usize;
        let kind = &head[4..8];
        let allowed = KEPT.iter().any(|k| &k[..] == kind)
            || (kind == b"gAMA"
                && len == 4
                && png
                    .get(at + 8..at + 12)
                    .is_some_and(|g| u32::from_be_bytes([g[0], g[1], g[2], g[3]]) == SRGB_GAMMA));
        if !allowed {
            return false;
        }
        at += 12 + len;
        if kind == b"IEND" {
            return at == png.len();
        }
    }
    false
}

/// A PNG's pixels and their layout (palettes expanded, low bit depths
/// widened to 8 bits).
#[must_use]
pub fn png_pixels(png: &[u8]) -> Option<(PngLayout, Vec<u8>)> {
    use image::DynamicImage as D;
    // As for thumbnails (`shelf.rs`): a compressed bomb stays a file, but
    // decoding it must not exhaust the device just to try a transform.
    let mut limits = image::Limits::default();
    limits.max_image_width = Some(16_384);
    limits.max_image_height = Some(16_384);
    limits.max_alloc = Some(64 << 20);
    let mut reader =
        image::ImageReader::with_format(std::io::Cursor::new(png), image::ImageFormat::Png);
    reader.limits(limits);
    let img = reader.decode().ok()?;
    let (w, h) = (img.width(), img.height());
    let layout = |channels, bytes| PngLayout {
        width: w,
        height: h,
        channels,
        bytes,
    };
    let wide = |s: &[u16]| s.iter().flat_map(|v| v.to_be_bytes()).collect::<Vec<u8>>();
    Some(match img {
        D::ImageLuma8(b) => (layout(1, 1), b.into_raw()),
        D::ImageLumaA8(b) => (layout(2, 1), b.into_raw()),
        D::ImageRgb8(b) => (layout(3, 1), b.into_raw()),
        D::ImageRgba8(b) => (layout(4, 1), b.into_raw()),
        D::ImageLuma16(b) => (layout(1, 2), wide(&b)),
        D::ImageLumaA16(b) => (layout(2, 2), wide(&b)),
        D::ImageRgb16(b) => (layout(3, 2), wide(&b)),
        D::ImageRgba16(b) => (layout(4, 2), wide(&b)),
        _ => return None,
    })
}

/// What a transform keeps: the stored stream, and what the manifest says
/// it rebuilds to.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Transformed {
    /// The JPEG XL to cut into chunks.
    pub stored: Vec<u8>,
    /// Which transform.
    pub transform: Transform,
    /// The length of what the item rebuilds to: the JPEG, or the PNG's
    /// pixels.
    pub original_len: u64,
    /// Its BLAKE3 hash.
    pub original_hash: [u8; 32],
}

/// Whether a JPEG is sequential with Huffman coding (its frame is SOF0 or
/// SOF1, before its first scan): the only kind repacked. `jxl-oxide`
/// 0.12.6 stops on an internal check (a panic, which aborts a release
/// build) rebuilding a progressive JPEG, and libjxl refuses arithmetic
/// coding; those, and anything not understood, are kept as they are.
#[must_use]
pub fn jpeg_sequential(jpeg: &[u8]) -> bool {
    if !jpeg.starts_with(&[0xff, 0xd8]) {
        return false;
    }
    let mut at = 2usize;
    while let Some(&[0xff, marker, hi, lo]) = jpeg.get(at..at + 4) {
        match marker {
            0xc0 | 0xc1 => return true,
            // Other frames (progressive, lossless, arithmetic), a scan
            // before any frame, the end, or fill bytes.
            0xc2 | 0xc3 | 0xc5..=0xc7 | 0xc9..=0xcb | 0xcd..=0xcf | 0xd8..=0xda | 0xff => {
                return false;
            }
            _ => at += 2 + usize::from(u16::from_be_bytes([hi, lo])),
        }
    }
    false
}

/// A JPEG repacked as JPEG XL, kept only when it is sequential, gives back
/// the same bytes and saves 2%; else `None` and the JPEG is stored as it
/// is.
#[cfg(feature = "shelf_jxl")]
#[must_use]
pub fn from_jpeg(jpeg: &[u8]) -> Option<Transformed> {
    if !jpeg_sequential(jpeg) {
        return None;
    }
    let jxl = dutiva_jxl::from_jpeg(jpeg, dutiva_jxl::EFFORT)?;
    if !saves(jxl.len(), jpeg.len()) || jpeg_of(&jxl).as_deref() != Some(jpeg) {
        return None;
    }
    Some(Transformed {
        stored: jxl,
        transform: Transform::JpegJxl,
        original_len: jpeg.len() as u64,
        original_hash: *blake3::hash(jpeg).as_bytes(),
    })
}

/// A plain PNG's pixels as lossless JPEG XL, kept only when they decode
/// to the same pixels and save 2% over the PNG; else `None`.
#[cfg(feature = "shelf_jxl")]
#[must_use]
pub fn from_png(png: &[u8]) -> Option<Transformed> {
    if !plain_png(png) {
        return None;
    }
    let (layout, pixels) = png_pixels(png)?;
    let jxl = dutiva_jxl::lossless(
        &pixels,
        layout.width,
        layout.height,
        layout.channels,
        layout.bytes,
        dutiva_jxl::EFFORT,
    )?;
    if !saves(jxl.len(), png.len()) || pixels_of(&jxl, &layout).as_deref() != Some(&pixels[..]) {
        return None;
    }
    Some(Transformed {
        stored: jxl,
        transform: Transform::PngJxlPixels(layout),
        original_len: pixels.len() as u64,
        original_hash: *blake3::hash(&pixels).as_bytes(),
    })
}

/// What an item's stored stream gives back, checked against its
/// manifest: the stream itself, the original JPEG, or a fresh PNG of the
/// same pixels. `None` when it doesn't match.
#[must_use]
pub fn original(manifest: &Manifest, stored: &[u8]) -> Option<Vec<u8>> {
    let matches = |b: &[u8]| {
        b.len() as u64 == manifest.original_len
            && *blake3::hash(b).as_bytes() == manifest.original_hash
    };
    if stored.len() as u64 != manifest.stored_len {
        return None;
    }
    match &manifest.transform {
        Transform::None => matches(stored).then(|| stored.to_vec()),
        Transform::JpegJxl => jpeg_of(stored).filter(|j| matches(j)),
        Transform::PngJxlPixels(layout) => {
            let pixels = pixels_of(stored, layout).filter(|p| matches(p))?;
            png_of(layout, &pixels)
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn png(layout: &PngLayout, pixels: &[u8]) -> Vec<u8> {
        png_of(layout, pixels).expect("a png")
    }

    #[test]
    fn a_plain_png_is_told_from_one_with_more_to_lose() {
        let layout = PngLayout {
            width: 2,
            height: 2,
            channels: 3,
            bytes: 1,
        };
        let p = png(&layout, &[9; 12]);
        assert!(plain_png(&p));
        // A text chunk before IEND: a fresh PNG would lose it.
        let iend = p.len() - 12;
        let mut text = p[..iend].to_vec();
        text.extend_from_slice(&[0, 0, 0, 1]);
        text.extend_from_slice(b"tEXtx");
        text.extend_from_slice(&[0; 4]);
        text.extend_from_slice(&p[iend..]);
        assert!(!plain_png(&text));
        // Bytes after IEND, a truncated file, not a PNG.
        let mut tail = p.clone();
        tail.push(0);
        assert!(!plain_png(&tail));
        assert!(!plain_png(&p[..p.len() - 3]));
        assert!(!plain_png(b"GIF89a"));
        // DPI and sRGB's own gamma may be dropped; any other gamma may not.
        let f = |n: &str| {
            std::fs::read(format!("{}/src/fixtures/{n}", env!("CARGO_MANIFEST_DIR"))).unwrap()
        };
        assert!(plain_png(&f("shelf_dpi_gamma.png")));
        assert!(!plain_png(&f("shelf_other_gamma.png")));
    }

    #[test]
    fn pixels_round_trip_through_a_fresh_png() {
        for (channels, bytes) in [
            (1, 1),
            (2, 1),
            (3, 1),
            (4, 1),
            (1, 2),
            (2, 2),
            (3, 2),
            (4, 2),
        ] {
            let layout = PngLayout {
                width: 5,
                height: 3,
                channels,
                bytes,
            };
            let n = usize::try_from(layout.samples()).unwrap() * usize::from(bytes);
            let px: Vec<u8> = (0..n)
                .map(|i| u8::try_from(i * 37 % 256).unwrap())
                .collect();
            let (back_layout, back) = png_pixels(&png(&layout, &px)).expect("decodes");
            assert_eq!(back_layout, layout);
            assert_eq!(back, px);
        }
    }

    #[test]
    fn only_a_sequential_jpeg_is_tried() {
        let f = |n: &str| {
            std::fs::read(format!("{}/src/fixtures/{n}", env!("CARGO_MANIFEST_DIR"))).unwrap()
        };
        assert!(jpeg_sequential(&f("shelf_baseline.jpg")));
        assert!(jpeg_sequential(&f("shelf_grey.jpg")));
        assert!(jpeg_sequential(&f("shelf_cmyk.jpg")));
        assert!(!jpeg_sequential(&f("shelf_progressive.jpg")));
        assert!(!jpeg_sequential(&f("shelf_arithmetic.jpg")));
        assert!(!jpeg_sequential(&f("shelf_plain.png")));
        assert!(!jpeg_sequential(&[0xff, 0xd8, 0xff]));
        assert!(!jpeg_sequential(&[]));
    }

    #[test]
    fn garbage_is_no_jxl() {
        assert_eq!(jpeg_of(b"not a jxl"), None);
        let layout = PngLayout {
            width: 1,
            height: 1,
            channels: 1,
            bytes: 1,
        };
        assert_eq!(pixels_of(b"", &layout), None);
    }
}

/// Gate 2's numbers (ADR-0029, step 3): every JPEG and PNG under
/// `DUTIVA_SHELF_SET`, through the transform as an import runs it (encode,
/// then the check), in a release build:
/// `DUTIVA_SHELF_SET=<dir> cargo test -p dutiva-core --release --features
/// shelf_jxl --lib -- --ignored measure_the_set --nocapture`.
#[cfg(all(test, feature = "shelf_jxl"))]
mod measure {
    use super::*;

    fn files(dir: &std::path::Path, out: &mut Vec<std::path::PathBuf>) {
        for e in std::fs::read_dir(dir).into_iter().flatten().flatten() {
            let p = e.path();
            if p.is_dir() {
                files(&p, out);
            } else {
                out.push(p);
            }
        }
    }

    #[test]
    #[ignore = "measures a local set of files"]
    #[allow(clippy::cast_precision_loss)]
    fn measure_the_set() {
        let Ok(dir) = std::env::var("DUTIVA_SHELF_SET") else {
            return;
        };
        let mut all = Vec::new();
        files(std::path::Path::new(&dir), &mut all);
        all.sort();
        for (kind, sniff) in [("JPEG", "image/jpeg"), ("PNG", "image/png")] {
            let (mut count, mut kept, mut before, mut after, mut secs) = (0, 0, 0u64, 0u64, 0f64);
            let mut slowest = 0f64;
            for path in &all {
                let bytes = std::fs::read(path).unwrap();
                if crate::shelf::sniff(&bytes[..bytes.len().min(64 << 10)]).mime != sniff {
                    continue;
                }
                count += 1;
                before += bytes.len() as u64;
                let started = std::time::Instant::now();
                let result = if sniff == "image/jpeg" {
                    from_jpeg(&bytes)
                } else {
                    from_png(&bytes)
                };
                let took = started.elapsed().as_secs_f64();
                secs += took;
                slowest = slowest.max(took);
                if let Some(t) = result {
                    kept += 1;
                    after += t.stored.len() as u64;
                } else {
                    after += bytes.len() as u64;
                }
            }
            if count == 0 {
                continue;
            }
            eprintln!(
                "{kind}: {count} files, {kept} transformed, {:.1} MB to {:.1} MB ({:.1}% saved), \
                 {:.0} ms a file on average, {:.0} ms the slowest",
                before as f64 / 1e6,
                after as f64 / 1e6,
                100.0 * (1.0 - after as f64 / before as f64),
                1000.0 * secs / f64::from(count),
                1000.0 * slowest,
            );
        }
    }
}
