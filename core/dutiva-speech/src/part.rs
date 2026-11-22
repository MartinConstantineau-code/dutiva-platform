//! A sentence's audio made into a [`SpeechPart`], the same way by both
//! engines (on a device and in a browser): the ending cut after the last
//! real sound, the lips' track built from the audio and checked.

use dutiva_core::lipsync::track_problems;
use dutiva_core::speech::SpeechPart;

use crate::engine::SpeechError;
use crate::{JUNE_POCKET, SAMPLE_RATE};

/// The part for `sentence` from the engine's raw PCM (24 kHz, `-1..=1`).
///
/// # Errors
/// [`SpeechError::Model`] when the track fails its checks.
pub(crate) fn finish_part(
    sentence: &str,
    index: u32,
    pcm: &[f32],
    ending: &crate::ending::Ending,
) -> Result<SpeechPart, SpeechError> {
    // The cut lands after the last real sound, a fade on it, a silence
    // behind it — never mid-sound, never a stray tail.
    let pcm = crate::ending::finish_ending_with(pcm, SAMPLE_RATE, ending);
    let track = crate::track::build_track(
        sentence,
        "en",
        &pcm,
        SAMPLE_RATE,
        ending.pad_ms,
        JUNE_POCKET,
    );
    if let Some(problem) = track_problems(&track).first() {
        return Err(SpeechError::Model(format!(
            "the track failed its checks: {problem}"
        )));
    }
    Ok(SpeechPart {
        index,
        voice: JUNE_POCKET.to_owned(),
        track,
        pcm: pcm
            .iter()
            .flat_map(|&s| f32_to_i16(s).to_le_bytes())
            .collect(),
        sample_rate: SAMPLE_RATE,
    })
}

/// A sample (`-1.0..=1.0`) as 16-bit PCM, clamped.
#[allow(clippy::cast_possible_truncation)] // clamped into range just above
fn f32_to_i16(s: f32) -> i16 {
    (s.clamp(-1.0, 1.0) * 32_767.0).round() as i16
}
