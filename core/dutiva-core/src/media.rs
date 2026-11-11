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

impl Core {
    /// Uploads a photo the member picked; returns the path to attach to a
    /// post or a note.
    ///
    /// # Errors
    /// [`CoreError::InvalidPhoto`] with `type` or `size`; the online errors.
    pub fn upload_photo(&self, bytes: &[u8]) -> Result<String> {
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
    pub fn photo_url(&self, path: &str) -> Result<String> {
        self.online_call(|t| self.remote.sign_photo(t, path, SIGNED_FOR))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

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
