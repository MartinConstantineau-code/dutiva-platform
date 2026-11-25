//! `dutiva-jxl` — libjxl's encoder for Library's `shelf@2` transforms
//! (ADR-0029, decision 4), built from the source `tool/fetch_libjxl.sh`
//! pins. Two calls:
//!
//! - [`from_jpeg`]: a JPEG repacked as JPEG XL with its reconstruction
//!   data, so a decoder can give back the original bytes;
//! - [`lossless`]: pixels encoded as lossless JPEG XL.
//!
//! Neither checks its own output: the core decodes what comes back (with
//! `jxl-oxide`, the decoder every platform reads with) and keeps it only
//! when it gives back the original exactly. Nothing here logs.
//!
//! The only unsafe code is the call into the C shim (`src/shim.c`) and
//! the copy out of the buffer it returns.
#![allow(unsafe_code)] // the FFI to libjxl, and only that

use std::os::raw::c_int;

unsafe extern "C" {
    fn dutiva_jxl_from_jpeg(
        jpeg: *const u8,
        len: usize,
        effort: c_int,
        out: *mut *mut u8,
        out_len: *mut usize,
    ) -> c_int;
    fn dutiva_jxl_lossless(
        pixels: *const u8,
        len: usize,
        width: u32,
        height: u32,
        channels: u32,
        bytes: u32,
        effort: c_int,
        out: *mut *mut u8,
        out_len: *mut usize,
    ) -> c_int;
    fn dutiva_jxl_free(p: *mut u8);
}

/// The encoder's effort, 1 (fastest) to 10: libjxl's default for both
/// transforms.
pub const EFFORT: u8 = 7;

/// Copies the shim's buffer out and frees it.
fn take(rc: c_int, out: *mut u8, out_len: usize) -> Option<Vec<u8>> {
    if rc != 0 || out.is_null() {
        return None;
    }
    // SAFETY: on success the shim returns a buffer of `out_len` bytes it
    // malloc'd and no longer touches; it is freed right after the copy.
    let bytes = unsafe { std::slice::from_raw_parts(out, out_len) }.to_vec();
    // SAFETY: `out` came from the shim's malloc and is freed once.
    unsafe { dutiva_jxl_free(out) };
    Some(bytes)
}

/// A JPEG repacked as JPEG XL with JPEG reconstruction data, or `None`
/// when libjxl refuses it (not a JPEG it can repack: arithmetic coding,
/// a truncated file, and the like).
#[must_use]
pub fn from_jpeg(jpeg: &[u8], effort: u8) -> Option<Vec<u8>> {
    let mut out = std::ptr::null_mut();
    let mut out_len = 0usize;
    // SAFETY: the input slice outlives the call; the shim writes only
    // `out` and `out_len`.
    let rc = unsafe {
        dutiva_jxl_from_jpeg(
            jpeg.as_ptr(),
            jpeg.len(),
            c_int::from(effort),
            &raw mut out,
            &raw mut out_len,
        )
    };
    take(rc, out, out_len)
}

/// Pixels as lossless JPEG XL: `channels` 1 (grey), 2 (grey and alpha), 3
/// (RGB) or 4 (RGBA); `bytes` 1 or 2 per sample, 16-bit samples
/// big-endian; sRGB. `None` when the buffer doesn't match its size or
/// libjxl refuses.
#[must_use]
pub fn lossless(
    pixels: &[u8],
    width: u32,
    height: u32,
    channels: u8,
    bytes: u8,
    effort: u8,
) -> Option<Vec<u8>> {
    let want = u64::from(width) * u64::from(height) * u64::from(channels) * u64::from(bytes);
    if width == 0 || height == 0 || pixels.len() as u64 != want {
        return None;
    }
    let mut out = std::ptr::null_mut();
    let mut out_len = 0usize;
    // SAFETY: as in `from_jpeg`; the buffer's length matches what the
    // shim reads (checked above).
    let rc = unsafe {
        dutiva_jxl_lossless(
            pixels.as_ptr(),
            pixels.len(),
            width,
            height,
            u32::from(channels),
            u32::from(bytes),
            c_int::from(effort),
            &raw mut out,
            &raw mut out_len,
        )
    };
    take(rc, out, out_len)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn refuses_what_is_not_a_jpeg() {
        assert_eq!(from_jpeg(b"not a jpeg", EFFORT), None);
        assert_eq!(from_jpeg(&[], EFFORT), None);
    }

    #[test]
    fn encodes_pixels_and_refuses_a_wrong_size() {
        let px: Vec<u8> = (0..16u32 * 8 * 3)
            .map(|i| u8::try_from(i % 251).unwrap())
            .collect();
        let jxl = lossless(&px, 16, 8, 3, 1, EFFORT).expect("encodes");
        assert_eq!(&jxl[..2], &[0xff, 0x0a]);
        assert_eq!(lossless(&px, 16, 9, 3, 1, EFFORT), None);
        assert_eq!(lossless(&px, 16, 8, 5, 1, EFFORT), None);
    }
}
