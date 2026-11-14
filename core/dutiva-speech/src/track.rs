//! The version-1 speech track a local part carries: the caption as
//! written, its words timed by the core's estimate scaled to the real
//! audio (`est: true` — measured timings are follow-up work; the
//! `dpm63/pocket-tts-timestamped` attention-head approach is noted in
//! the merge request), the envelope and the onset measured from the
//! PCM itself, and the engine's voice named.

use dutiva_core::lipsync::{Envelope, Rep, Track, estimate_track, say_as, spoken_form};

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

/// A caption position as a spoken-text position: every replacement
/// before it shifts it by `sl - dl`; inside one it lands proportionally
/// into the replacement's spoken span (reps map back with
/// [`dutiva_core::lipsync::to_caption`]; this is the same map, forward).
fn caption_to_spoken(pos: u32, reps: &[Rep]) -> f64 {
    let mut shift = 0.0_f64;
    let p = f64::from(pos);
    for r in reps {
        let d = f64::from(r.d);
        if p < d {
            break;
        }
        let dl = f64::from(r.dl);
        if p <= d + dl {
            return d + shift + (p - d) / dl.max(1.0) * f64::from(r.sl);
        }
        shift += f64::from(r.sl) - dl;
    }
    p + shift
}

/// The track for one spoken sentence: words spread over the audio that
/// sounds (the trailing `pad_ms` is the part's ending, not speech —
/// the lips close when the sound ends), each written word given the
/// span its spoken form took — estimated on the said text, mapped back
/// through the say-as replacements the way the platform path's reps do,
/// so "24/7" is as long as "twenty-four seven", not five characters.
/// `est: true` (the estimate scaled, not heard); the voice named; the
/// envelope and onset measured. `caption` stays written — the engine
/// heard [`crate::text::engine_text`], the member reads this.
#[must_use]
pub fn build_track(
    caption: &str,
    lang: &str,
    pcm: &[f32],
    sample_rate: u32,
    pad_ms: f64,
    voice: &str,
) -> Track {
    #[allow(clippy::cast_precision_loss)] // a sentence's worth of samples
    let dur_ms = pcm.len() as f64 * 1000.0 / f64::from(sample_rate.max(1));
    let sound_ms = (dur_ms - pad_ms).max(0.0);
    let mut track = estimate_track(caption);
    let form = spoken_form(caption, say_as(lang));
    let spoken = estimate_track(&form.text);
    // The scale lands the last spoken word's end on the last sound: the
    // estimate's trailing punctuation pause is not part of the audio.
    let spoken_end = spoken.words.last().map_or(spoken.dur_ms, |w| w.t1_ms);
    let k = if spoken_end > 0.0 {
        sound_ms / spoken_end
    } else {
        1.0
    };
    // The spoken words, on the audio clock: index i covers spoken
    // position s when c0 <= s < the next word's c0 (or the end).
    let word_at = |s: f64| -> Option<usize> {
        let mut at = None;
        for (i, w) in spoken.words.iter().enumerate() {
            if f64::from(w.c0) <= s {
                at = Some(i);
            } else {
                break;
            }
        }
        at
    };
    let caption_end = track.words.last().map_or(track.dur_ms, |w| w.t1_ms);
    let k_caption = if caption_end > 0.0 {
        sound_ms / caption_end
    } else {
        1.0
    };
    // The estimate's own word spans, before re-timing: each phone was
    // emitted inside one of them, so a phone moves with the word its
    // span holds — a said-longer word ("24/7" → "twenty-four seven")
    // drags its phones with it instead of leaving them on the written
    // scale.
    let estimate_words: Vec<(f64, f64)> = track.words.iter().map(|w| (w.t0_ms, w.t1_ms)).collect();
    for w in &mut track.words {
        let s0 = caption_to_spoken(w.c0, &form.reps);
        let s1 = caption_to_spoken(w.c1, &form.reps);
        if let (Some(i0), Some(i1)) = (word_at(s0), word_at((s1 - 0.001).max(s0))) {
            w.t0_ms = spoken.words[i0].t0_ms * k;
            w.t1_ms = spoken.words[i1].t1_ms * k;
        } else {
            // Nothing spoken mapped here — keep the estimate's timing,
            // scaled to the same sound end.
            w.t0_ms *= k_caption;
            w.t1_ms *= k_caption;
        }
    }
    let mut wi = 0;
    for p in &mut track.phones {
        while wi + 1 < estimate_words.len() && p.t0_ms >= estimate_words[wi].1 {
            wi += 1;
        }
        let (o0, o1) = estimate_words[wi];
        let (n0, n1) = (track.words[wi].t0_ms, track.words[wi].t1_ms);
        let k_word = (n1 - n0) / (o1 - o0).max(f64::EPSILON);
        p.t0_ms = n0 + (p.t0_ms - o0) * k_word;
        p.t1_ms = n0 + (p.t1_ms - o0) * k_word;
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
        let t = build_track(
            "Call nine eight eight.",
            "en",
            &pcm,
            24_000,
            crate::ending::PAD_MS,
            "june-pocket@1",
        );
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

    #[test]
    fn words_close_when_the_sound_ends_and_weigh_the_spoken_form() {
        // One second of audio: 800 ms of sound + the 200 ms pad. "24/7"
        // is written five characters but said "twenty-four seven" — the
        // lips must give it its spoken length and close at 800 ms, not
        // run through the silence.
        let pcm: Vec<f32> = (0..24_000_usize)
            .map(|i| {
                #[allow(clippy::cast_precision_loss, clippy::cast_possible_truncation)]
                let s = 0.4 * (i as f32 * 0.2).sin();
                s
            })
            .collect();
        let t = build_track(
            "Open 24/7.",
            "en",
            &pcm,
            24_000,
            crate::ending::PAD_MS,
            "june-pocket@1",
        );
        assert_eq!(track_problems(&t), Vec::<String>::new());
        let last = t.words.last().expect("words");
        assert!(
            (last.t1_ms - 800.0).abs() < 60.0,
            "the last word closes at the sound, not the pad: {} ms",
            last.t1_ms
        );
        // Spoken weight: the five-character "24"/"7" pair took
        // "twenty-four seven" — most of the line, not a sliver.
        let open = &t.words[0];
        let twenty_four_seven =
            t.words[1].t1_ms - t.words[1].t0_ms + t.words[2].t1_ms - t.words[2].t0_ms;
        let open_dur = open.t1_ms - open.t0_ms;
        assert!(
            twenty_four_seven > open_dur * 1.5,
            "spoken form not weighed: {twenty_four_seven} vs {open_dur}"
        );
    }

    /// Every timed thing stays finite, ordered, and inside the audio
    /// (the range oracle; `track_problems` is stricter — it also wants
    /// hearable phones, which degenerate audio cannot give).
    fn in_range(t: &Track) -> Vec<String> {
        let mut bad = Vec::new();
        for (i, w) in t.words.iter().enumerate() {
            if !(w.t0_ms.is_finite() && w.t1_ms.is_finite()) {
                bad.push(format!("word {i} not finite"));
            }
            if w.t0_ms < -1.0 || w.t1_ms < w.t0_ms || w.t1_ms > t.dur_ms + 1.0 {
                bad.push(format!("word {i} out of range: {}..{}", w.t0_ms, w.t1_ms));
            }
        }
        let mut last = f64::NEG_INFINITY;
        for (i, p) in t.phones.iter().enumerate() {
            if !(p.t0_ms.is_finite() && p.t1_ms.is_finite()) {
                bad.push(format!("phone {i} not finite"));
            }
            if p.t0_ms < -1.0 || p.t1_ms < p.t0_ms || p.t1_ms > t.dur_ms + 1.0 {
                bad.push(format!("phone {i} out of range: {}..{}", p.t0_ms, p.t1_ms));
            }
            if p.t0_ms < last - 1.0 {
                bad.push(format!("phone {i} backwards"));
            }
            last = p.t1_ms;
        }
        if let Some(e) = &t.env {
            if e.levels.iter().any(|&l| l > 15) {
                bad.push("envelope level over 15".to_owned());
            }
            if (crate::ending::f64_of(e.levels.len()) * e.hop_ms - t.dur_ms).abs() > 15.0 {
                bad.push("envelope length".to_owned());
            }
        }
        if let Some(o) = t.onset_ms
            && !(0.0..=t.dur_ms + 1.0).contains(&o)
        {
            bad.push(format!("onset out of range: {o}"));
        }
        bad
    }

    #[test]
    fn edge_inputs_never_panic_and_stay_in_range() {
        let tone: Vec<f32> = (0..24_000_usize)
            .map(|i| {
                #[allow(clippy::cast_precision_loss, clippy::cast_possible_truncation)]
                let s = 0.4 * (i as f32 * 0.2).sin();
                s
            })
            .collect();
        let silence = vec![0.0_f32; 24_000];
        // The longest caption the speak gate allows.
        let longest = "word ".repeat(dutiva_core::pronounce::MAX_SPEAK_CHARS / 5);
        for (name, caption, pcm) in [
            ("empty pcm", "Walks help you.", &[][..]),
            ("one sample", "Walks help you.", &[0.5][..]),
            ("all silence", "Walks help you.", &silence[..]),
            ("the gate's longest", longest.trim_end(), &tone[..]),
            (
                "mixed scripts and combining marks",
                "Café e\u{301} —  7:30.",
                &tone[..],
            ),
            ("all numbers", "1 2 3 4 5 6 7 8 9 0, 7:30, 24/7.", &tone[..]),
        ] {
            let t = build_track(
                caption,
                "en",
                pcm,
                24_000,
                crate::ending::PAD_MS,
                "june-pocket@1",
            );
            assert_eq!(in_range(&t), Vec::<String>::new(), "{name}");
            assert!(t.dur_ms.is_finite() && t.dur_ms >= 0.0, "{name}");
        }
    }

    #[test]
    fn caption_positions_map_through_say_as() {
        // One replacement "24/7"→"twenty-four seven" style: written 4
        // at caption 10, said as 20.
        let reps = [Rep {
            d: 10,
            dl: 4,
            sl: 20,
        }];
        assert_eq!(caption_to_spoken(5, &reps), 5.0, "before: unmoved");
        assert_eq!(caption_to_spoken(10, &reps), 10.0, "its start");
        assert_eq!(caption_to_spoken(12, &reps), 20.0, "inside: proportional");
        assert_eq!(
            caption_to_spoken(14, &reps),
            30.0,
            "its end: the spoken end"
        );
        assert_eq!(
            caption_to_spoken(15, &reps),
            31.0,
            "after: shifted by sl-dl"
        );
        // A zero-length written span cannot divide by zero.
        let zero = [Rep { d: 3, dl: 0, sl: 8 }];
        assert_eq!(caption_to_spoken(3, &zero), 3.0);
        assert_eq!(caption_to_spoken(4, &zero), 12.0);
        // Two replacements shift cumulatively.
        let two = [Rep { d: 1, dl: 2, sl: 5 }, Rep { d: 8, dl: 2, sl: 7 }];
        assert_eq!(
            caption_to_spoken(8, &two),
            11.0,
            "second rep sees the first's shift"
        );
        assert_eq!(caption_to_spoken(20, &two), 28.0);
    }
}
