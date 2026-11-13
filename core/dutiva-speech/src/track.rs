//! The version-1 speech track a local part carries: the caption as
//! written, its words timed by the core's estimate scaled to the real
//! audio (`est: true` — measured timings are follow-up work; the
//! `dpm63/pocket-tts-timestamped` attention-head approach is noted in
//! the merge request), the envelope and the onset measured from the
//! PCM itself, and the engine's voice named.

use dutiva_core::lipsync::{Envelope, Track, estimate_track};

use crate::ending::envelope;

/// One envelope hop, in ms (a track's missing hop is 10).
const HOP_MS: f64 = 10.0;

/// Where the waveform first reaches a quarter of its peak, in ms — the
/// track's `onset_ms` the alignment helpers read.
#[must_use]
fn onset_ms(pcm: &[f32], sample_rate: u32) -> f64 {
    let peak = pcm.iter().fold(0.0_f32, |m, x| m.max(x.abs()));
    if peak <= 0.0 {
        return 0.0;
    }
    let thr = peak * 0.25;
    let i = pcm.iter().position(|x| x.abs() >= thr).unwrap_or(pcm.len());
    #[allow(clippy::cast_precision_loss)] // a sentence's worth of samples
    let ms = i as f64 * 1000.0 / f64::from(sample_rate);
    ms
}

/// The track for one spoken sentence: `estimate_track`'s words and
/// phones stretched so the last ends where the audio does, `est: true`
/// (the estimate scaled, not heard), the voice named, the envelope and
/// onset measured. `caption` stays written — the engine heard
/// [`crate::text::engine_text`], the member reads this.
#[must_use]
pub fn build_track(caption: &str, pcm: &[f32], sample_rate: u32, voice: &str) -> Track {
    #[allow(clippy::cast_precision_loss)] // a sentence's worth of samples
    let dur_ms = pcm.len() as f64 * 1000.0 / f64::from(sample_rate.max(1));
    let mut track = estimate_track(caption);
    let k = if track.dur_ms > 0.0 {
        dur_ms / track.dur_ms
    } else {
        1.0
    };
    for w in &mut track.words {
        w.t0_ms *= k;
        w.t1_ms *= k;
    }
    for p in &mut track.phones {
        p.t0_ms *= k;
        p.t1_ms *= k;
    }
    track.dur_ms = dur_ms;
    track.env = Some(Envelope {
        hop_ms: HOP_MS,
        levels: envelope(pcm, sample_rate, HOP_MS),
    });
    track.onset_ms = Some(onset_ms(pcm, sample_rate));
    track.estimated = true;
    track.voice = Some(voice.to_owned());
    track
}

#[cfg(test)]
mod tests {
    use super::*;
    use dutiva_core::lipsync::track_problems;

    #[test]
    fn the_track_passes_the_cores_checks() {
        let pcm: Vec<f32> = (0..24_000_usize)
            .map(|i| {
                #[allow(clippy::cast_precision_loss, clippy::cast_possible_truncation)]
                let s = 0.4 * (i as f32 * 0.2).sin();
                s
            })
            .collect();
        let t = build_track("Call nine eight eight.", &pcm, 24_000, "june-pocket@1");
        assert_eq!(t.text, "Call nine eight eight.");
        assert!(t.estimated);
        assert_eq!(t.voice.as_deref(), Some("june-pocket@1"));
        assert_eq!(t.dur_ms, 1000.0);
        assert!(track_problems(&t).is_empty(), "{:?}", track_problems(&t));
        // The estimate was scaled, not kept: every word ends in the audio.
        assert!(t.words.iter().all(|w| w.t1_ms <= t.dur_ms + 0.001));
        // The envelope heard the second of tone.
        assert_eq!(t.env.as_ref().map(|e| e.levels.len()), Some(100));
    }
}
