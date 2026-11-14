//! No clipped endings (ADR-0004 amendment, rule 4). Pocket stops a few
//! 80 ms frames after it predicts the end of speech — too early: it
//! ended a French clip mid-sound. The engine asks for
//! [`FRAMES_AFTER_EOS`] extra frames past the predicted end, then cuts
//! the audio at the last real sound its envelope finds, lands a short
//! fade, and leaves a short silence so the player hears a finished
//! line, never a cut one. The numbers live here so the founder's ear
//! can tune them.

/// Extra 80 ms frames requested past Pocket's predicted end of speech
/// (its `frames_after_eos`). The Python default is about 3 for a long
/// sentence; we ask for more and let the envelope cut decide.
pub const FRAMES_AFTER_EOS: u32 = 6;

/// An envelope level at or above this is real sound: level `l` is
/// `-60 + 3.6·l` dB below full scale, so 4 ≈ −45.6 dBFS — the breath
/// and room floor under it stay tail, the word's tail over it stays.
pub const SOUND_LEVEL: u8 = 4;

/// The fade landing on the cut, in ms (chosen between 20 and 30).
pub const FADE_MS: f64 = 24.0;

/// The silence left after it, in ms (chosen between 150 and 250): the
/// player already plays a line's tail in full before the mic opens.
pub const PAD_MS: f64 = 200.0;

/// The founder's fixed listening set — mirrored by the app's debug
/// board and the Python parity run: a crisis-style line, a clock line
/// (respelled to words), a long sentence, a question, one ending in 's'.
pub const LISTENING_SET: [&str; 5] = [
    "Call or text 9-8-8.",
    "The time is 7:30.",
    "A short walk after lunch can help you feel more settled through \
     the afternoon and sleep a little better tonight.",
    "How did you sleep last night?",
    "She practices mindfulness.",
];

/// The ending's four numbers as one value the debug surface can change
/// without rebuilding (the constants above stay the approved defaults).
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Ending {
    /// See [`FRAMES_AFTER_EOS`].
    pub frames_after_eos: u32,
    /// See [`SOUND_LEVEL`].
    pub sound_level: u8,
    /// See [`FADE_MS`].
    pub fade_ms: f64,
    /// See [`PAD_MS`].
    pub pad_ms: f64,
}

/// The approved ending (the constants above).
pub const ENDING: Ending = Ending {
    frames_after_eos: FRAMES_AFTER_EOS,
    sound_level: SOUND_LEVEL,
    fade_ms: FADE_MS,
    pad_ms: PAD_MS,
};

impl Ending {
    /// The bound each number stays inside for the ending math to be
    /// sane: extra frames at most 30 (2.4 s), the level the envelope's
    /// own 0–15, fade and pad finite, non-negative and modest — never
    /// NaN, never a negative span, never an allocation bomb.
    ///
    /// # Errors
    /// [`crate::engine::SpeechError::BadTune`], naming the number.
    pub fn checked(self) -> Result<Self, crate::engine::SpeechError> {
        use crate::engine::SpeechError;
        let Self {
            frames_after_eos,
            sound_level,
            fade_ms,
            pad_ms,
        } = self;
        if frames_after_eos > 30 {
            return Err(SpeechError::BadTune("frames_after_eos".into()));
        }
        if sound_level > 15 {
            return Err(SpeechError::BadTune("sound_level".into()));
        }
        for (name, ms) in [("fade_ms", fade_ms), ("pad_ms", pad_ms)] {
            if !ms.is_finite() || ms < 0.0 || ms > 5_000.0 {
                return Err(SpeechError::BadTune(name.into()));
            }
        }
        Ok(self)
    }
}

#[allow(clippy::cast_precision_loss)] // a sentence's worth of samples
pub(crate) fn f64_of(n: usize) -> f64 {
    n as f64
}

#[allow(clippy::cast_possible_truncation, clippy::cast_sign_loss)]
fn samples(ms: f64, sample_rate: u32) -> usize {
    (ms * f64::from(sample_rate) / 1000.0).round().max(0.0) as usize
}

/// The loudness profile of `pcm`: RMS per `hop_ms`, each hop an envelope
/// level 0–15 (`-60 + 3.6·level` dBFS).
#[must_use]
pub fn envelope(pcm: &[f32], sample_rate: u32, hop_ms: f64) -> Vec<u8> {
    let hop = samples(hop_ms, sample_rate).max(1);
    pcm.chunks(hop)
        .map(|c| {
            let rms = (c.iter().map(|x| f64::from(x * x)).sum::<f64>() / f64_of(c.len())).sqrt();
            if rms <= 0.0 {
                return 0;
            }
            let level = ((20.0 * rms.log10() + 60.0) / 3.6).round().clamp(0.0, 15.0);
            #[allow(clippy::cast_possible_truncation)] // clamped to 0..=15 just above
            return u8::try_from(level as i64).unwrap_or(0);
        })
        .collect()
}

/// When the last real sound ends, in ms: the end of the last hop at or
/// above [`SOUND_LEVEL`]. `None` when nothing reached it — the caller
/// keeps the audio rather than cutting it to nothing.
#[must_use]
pub fn last_sound_ms(levels: &[u8], hop_ms: f64) -> Option<f64> {
    last_sound_at(levels, hop_ms, SOUND_LEVEL)
}

/// [`last_sound_ms`] at a tunable level (the debug surface's).
#[must_use]
pub fn last_sound_at(levels: &[u8], hop_ms: f64, sound_level: u8) -> Option<f64> {
    let i = levels.iter().rposition(|&l| l >= sound_level)?;
    Some((f64_of(i) + 1.0) * hop_ms)
}

/// The audio the player hears: `pcm` (with the extra end frames already
/// in) cut at the last real sound, a [`FADE_MS`] fade landed, [`PAD_MS`]
/// of silence left. Silence in, silence out; a cut never ends mid-sound
/// and a stray tail never follows it.
#[must_use]
pub fn finish_ending(pcm: &[f32], sample_rate: u32) -> Vec<f32> {
    finish_ending_with(pcm, sample_rate, &ENDING)
}

/// [`finish_ending`] at tunable numbers (the debug surface's).
#[must_use]
pub fn finish_ending_with(pcm: &[f32], sample_rate: u32, ending: &Ending) -> Vec<f32> {
    const HOP_MS: f64 = 10.0;
    let levels = envelope(pcm, sample_rate, HOP_MS);
    let Some(end_ms) = last_sound_at(&levels, HOP_MS, ending.sound_level) else {
        return vec![0.0; samples(ending.pad_ms, sample_rate)];
    };
    // Cut at end + FADE_MS and fade over that tail: the last real sound
    // keeps every sample, and the fade lands on the tail after it — the
    // consonant is never softened.
    let cut = samples(end_ms + ending.fade_ms, sample_rate).min(pcm.len());
    let mut out = pcm[..cut].to_vec();
    let fade = samples(ending.fade_ms, sample_rate).min(out.len());
    let start = out.len().saturating_sub(fade);
    #[allow(clippy::cast_precision_loss)] // a fade's worth of samples
    for (i, s) in out[start..].iter_mut().enumerate() {
        *s *= 1.0 - (i as f32 + 1.0) / (fade as f32 + 1.0);
    }
    out.resize(out.len() + samples(ending.pad_ms, sample_rate), 0.0);
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    fn tone(ms: f64, amp: f32) -> Vec<f32> {
        let n = samples(ms, 24_000);
        (0..n)
            .map(|i| {
                #[allow(clippy::cast_precision_loss, clippy::cast_possible_truncation)]
                let s = amp * (i as f32 * 0.3).sin();
                s
            })
            .collect()
    }

    #[test]
    fn the_cut_lands_after_the_last_sound_not_on_it() {
        // Speech for 900 ms, then 700 ms of tail the model kept talking
        // through — the cut must end right after the sound.
        let mut pcm = tone(900.0, 0.5);
        pcm.extend(tone(700.0, 0.001));
        let out = finish_ending(&pcm, 24_000);
        let ms = f64_of(out.len()) / 24.0;
        assert!(ms > 900.0, "cut mid-sound: {ms} ms");
        assert!(
            ms < 900.0 + FADE_MS + PAD_MS + 20.0,
            "stray tail kept: {ms} ms"
        );
    }

    #[test]
    fn no_part_ends_while_still_sounding() {
        // A hard stop: "9-8-8"-like cadence — sound, then the tail the
        // extra frames bought. The fade must bring it to zero, not the
        // cut.
        let mut pcm = tone(500.0, 0.6);
        pcm.extend(tone(400.0, 0.0005));
        let out = finish_ending(&pcm, 24_000);
        let pad = samples(PAD_MS, 24_000);
        // The pad itself is silence…
        assert!(out[out.len() - pad..].iter().all(|&x| x == 0.0));
        // …and the samples just before it are faded out, not sounding.
        let before = &out[out.len() - pad - 24..out.len() - pad];
        assert!(
            before.iter().all(|&x| x.abs() < 0.05),
            "still sounding before the pad"
        );
    }

    #[test]
    fn the_last_sounding_stretch_is_kept_sample_equal() {
        // The claim "the consonant keeps its level": everything up to
        // the last real sound's end must pass through `finish_ending`
        // untouched — byte-identical to the input, not faded and not
        // shortened.
        let mut pcm = tone(900.0, 0.6);
        pcm.extend(tone(700.0, 0.0005));
        let out = finish_ending(&pcm, 24_000);
        let levels = envelope(&pcm, 24_000, 10.0);
        let end_ms = last_sound_ms(&levels, 10.0).expect("sound found");
        let keep = samples(end_ms, 24_000);
        assert!(keep < out.len(), "the kept stretch must end before the pad");
        assert_eq!(
            &out[..keep],
            &pcm[..keep],
            "the sounding stretch before end_ms must be identical"
        );
        // And it still sounds: no silent stretch crept into the keep.
        let rms = (out[..keep].iter().map(|x| f64::from(x * x)).sum::<f64>() / f64_of(keep)).sqrt();
        assert!(rms > 0.1, "the kept stretch is not the word: rms {rms}");
    }

    #[test]
    fn silence_becomes_the_pad() {
        let out = finish_ending(&vec![0.0; 2400], 24_000);
        assert_eq!(out.len(), samples(PAD_MS, 24_000));
    }

    #[test]
    fn degenerate_pcm_never_panics_and_stays_finite() {
        // Nothing at all: the pad, nothing more.
        let empty = finish_ending(&[], 24_000);
        assert_eq!(empty.len(), samples(PAD_MS, 24_000));
        assert!(empty.iter().all(|&s| s == 0.0));
        // One loud sample: sound is heard (its one hop reaches the
        // level), the cut lands on it, the pad still follows.
        let one = finish_ending(&[0.5], 24_000);
        assert_eq!(one.len(), 1 + samples(PAD_MS, 24_000));
        assert!(one.iter().all(|s| s.is_finite()));
        // A zero rate cannot divide.
        let zero_rate = finish_ending(&[0.5, 0.5], 0);
        assert!(zero_rate.iter().all(|s| s.is_finite()));
    }
}
