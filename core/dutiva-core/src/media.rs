//! Photos in the community (Wellness): a member attaches one to a post or
//! a note. The core re-encodes it to JPEG, which drops its metadata (where
//! it was taken, the device, the time), uploads it to the private
//! `community-media` bucket under the member's own folder, and hands the
//! path to `community-submit`. The server holds every photo for a person
//! to look at first. Reading one takes a signed link that lasts an hour.
//!
//! The rules live here, not in the apps:
//! - JPEG, PNG or WebP, at most 5 MiB as picked (the bucket's limit);
//! - the upload is always a fresh re-encode, never the file as picked;
//! - the path is always `member/<the member's id>/<new id>.jpg`.

use uuid::Uuid;

use crate::api::Core;
use crate::error::{CoreError, Result};

/// The largest photo a member may pick (the bucket's limit).
pub const MAX_PHOTO: usize = 5 * 1024 * 1024;
/// How long a signed link to a photo lasts, in seconds.
pub const SIGNED_FOR: u32 = 3600;

/// Why a photo is refused before it leaves the device.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum PhotoProblem {
    /// Not a JPEG, PNG or WebP.
    Type,
    /// Over 5 MiB.
    Size,
}

/// The picked bytes re-encoded as a JPEG with no metadata, or why not.
///
/// # Errors
/// [`PhotoProblem`].
pub fn reencode(bytes: &[u8]) -> std::result::Result<Vec<u8>, PhotoProblem> {
    if bytes.len() > MAX_PHOTO {
        return Err(PhotoProblem::Size);
    }
    let format = image::guess_format(bytes).map_err(|_| PhotoProblem::Type)?;
    if !matches!(
        format,
        image::ImageFormat::Jpeg | image::ImageFormat::Png | image::ImageFormat::WebP
    ) {
        return Err(PhotoProblem::Type);
    }
    let img = image::load_from_memory_with_format(bytes, format).map_err(|_| PhotoProblem::Type)?;
    let mut out = Vec::new();
    let encoder = image::codecs::jpeg::JpegEncoder::new_with_quality(&mut out, 90);
    img.to_rgb8()
        .write_with_encoder(encoder)
        .map_err(|_| PhotoProblem::Type)?;
    Ok(out)
}

/// The longest side of a photo sent to Mira, in pixels (the web's).
pub const CHAT_SIDE: u32 = 1024;

/// A photo for one of Mira's turns: re-encoded (no metadata), at most
/// [`CHAT_SIDE`] on its longest side, as a JPEG data URL. Never stored.
///
/// # Errors
/// [`PhotoProblem`] as [`reencode`].
pub fn chat_photo(bytes: &[u8]) -> std::result::Result<String, PhotoProblem> {
    if bytes.len() > MAX_PHOTO {
        return Err(PhotoProblem::Size);
    }
    let format = image::guess_format(bytes).map_err(|_| PhotoProblem::Type)?;
    if !matches!(
        format,
        image::ImageFormat::Jpeg | image::ImageFormat::Png | image::ImageFormat::WebP
    ) {
        return Err(PhotoProblem::Type);
    }
    let img = image::load_from_memory_with_format(bytes, format).map_err(|_| PhotoProblem::Type)?;
    let img = if img.width().max(img.height()) > CHAT_SIDE {
        img.resize(CHAT_SIDE, CHAT_SIDE, image::imageops::FilterType::Triangle)
    } else {
        img
    };
    let mut out = Vec::new();
    let encoder = image::codecs::jpeg::JpegEncoder::new_with_quality(&mut out, 82);
    img.to_rgb8()
        .write_with_encoder(encoder)
        .map_err(|_| PhotoProblem::Type)?;
    Ok(format!("data:image/jpeg;base64,{}", base64(&out)))
}

/// Standard base64 with padding.
fn base64(bytes: &[u8]) -> String {
    const A: &[u8; 64] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    let mut out = String::with_capacity(bytes.len().div_ceil(3) * 4);
    for chunk in bytes.chunks(3) {
        let b = [
            chunk[0],
            *chunk.get(1).unwrap_or(&0),
            *chunk.get(2).unwrap_or(&0),
        ];
        let n = (u32::from(b[0]) << 16) | (u32::from(b[1]) << 8) | u32::from(b[2]);
        for (i, shift) in [18, 12, 6, 0].into_iter().enumerate() {
            if i <= chunk.len() {
                out.push(char::from(A[((n >> shift) & 63) as usize]));
            } else {
                out.push('=');
            }
        }
    }
    out
}

#[cfg_attr(not(feature = "all-products"), allow(dead_code))] // transitional Core implementations
impl Core {
    /// Uploads a photo the member picked; returns the path to attach to a
    /// post or a note.
    ///
    /// # Errors
    /// [`CoreError::InvalidPhoto`] with `type` or `size`; the online errors.
    pub(crate) fn upload_photo(&self, bytes: &[u8]) -> Result<String> {
        if self.remote.domain() != "wellness" {
            return Err(CoreError::InvalidPhoto("type".into()));
        }
        let jpeg = reencode(bytes).map_err(|p| {
            CoreError::InvalidPhoto(match p {
                PhotoProblem::Type => "type".into(),
                PhotoProblem::Size => "size".into(),
            })
        })?;
        let me = self.fresh_session()?.user_id;
        let path = format!("member/{me}/{}.jpg", Uuid::new_v4());
        self.online_call(|t| self.remote.upload_photo(t, &path, &jpeg))?;
        Ok(path)
    }

    /// A link to show a photo, good for an hour.
    ///
    /// # Errors
    /// The online errors.
    pub(crate) fn photo_url(&self, path: &str) -> Result<String> {
        self.online_call(|t| self.remote.sign_photo(t, path, SIGNED_FOR))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn base64_pads_like_the_standard() {
        assert_eq!(base64(b""), "");
        assert_eq!(base64(b"f"), "Zg==");
        assert_eq!(base64(b"fo"), "Zm8=");
        assert_eq!(base64(b"foo"), "Zm9v");
        assert_eq!(base64(b"foobar"), "Zm9vYmFy");
    }

    #[test]
    fn a_photo_is_reencoded_and_anything_else_refused() {
        let mut png = Vec::new();
        image::RgbImage::from_pixel(4, 3, image::Rgb([200, 120, 40]))
            .write_to(&mut std::io::Cursor::new(&mut png), image::ImageFormat::Png)
            .unwrap();
        let jpeg = reencode(&png).unwrap();
        assert_eq!(
            image::guess_format(&jpeg).unwrap(),
            image::ImageFormat::Jpeg
        );
        assert_eq!(reencode(b"not a picture"), Err(PhotoProblem::Type));
        assert_eq!(reencode(&vec![0u8; MAX_PHOTO + 1]), Err(PhotoProblem::Size));
    }
}
