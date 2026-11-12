//! Mira's voice (Wellness): where speech is processed, what she says aloud,
//! and the product's own speech service (`portal-voice`).
//!
//! The rules live here, not in the apps
//! ([ADR-0003](../../../docs/adr/0003-voice-processing.md)):
//! - listening goes to the device first, then Dutiva's own service, then
//!   the platform's cloud recognizer only with the member's consent to
//!   services outside Canada, otherwise nowhere ([`listen_route`]);
//!   speaking goes to a voice on the device, then Dutiva's service
//!   ([`speak_route`]);
//! - she says the words of a reply, never its markdown ([`spoken_text`]),
//!   one finished sentence at a time while it streams ([`next_sentence`]);
//! - audio for the service is one phrase of 16-bit mono PCM, wrapped as
//!   WAV here ([`wav`]); nothing is stored, here or on the server.

use crate::api::Core;
use crate::error::{CoreError, Result};

/// The longest phrase sent to be transcribed: a minute at 16 kHz.
pub const MAX_PCM_BYTES: usize = 60 * 16_000 * 2;
/// The longest text sent to be spoken (the service's own limit).
pub const MAX_SPEAK_CHARS: usize = 2_000;

/// What the product's speech service can do right now.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub struct VoiceCaps {
    /// It turns speech into text.
    pub stt: bool,
    /// It turns text into speech.
    pub tts: bool,
}

/// Where to listen, by ADR-0003's order: `device`, `server` or
/// `platform`; `None` when nowhere may, so the app shows no control.
/// `platform` is the platform's cloud recognizer, allowed only with
/// `consent` (the member's "Let Mira use services outside Canada").
#[must_use]
#[allow(clippy::fn_params_excessive_bools)] // four independent facts, named at each call
pub fn listen_route(
    on_device: bool,
    server: bool,
    platform: bool,
    consent: bool,
) -> Option<&'static str> {
    if on_device {
        Some("device")
    } else if server {
        Some("server")
    } else if platform && consent {
        Some("platform")
    } else {
        None
    }
}

/// Where to speak: a `device` voice that needs no network, else the
/// `server`; `None` when neither can.
#[must_use]
pub fn speak_route(device_voice: bool, server: bool) -> Option<&'static str> {
    if device_voice {
        Some("device")
    } else if server {
        Some("server")
    } else {
        None
    }
}

/// A reply as it is said aloud: the web's `plainText`. Headings, list
/// markers, emphasis, code marks and link targets go; the words stay.
#[must_use]
pub fn spoken_text(markdown: &str) -> String {
    let lines: Vec<String> = markdown.lines().map(spoken_line).collect();
    let joined = lines.join("\n");
    let unmarked = strip_marks(&strip_links(&joined));
    let tidy: Vec<&str> = unmarked.split('\n').map(str::trim_end).collect();
    tidy.join("\n").trim().to_owned()
}

/// One line without its heading or list marker.
fn spoken_line(line: &str) -> String {
    let t = line.trim_start();
    let hashes = t.chars().take_while(|c| *c == '#').count();
    if (1..=6).contains(&hashes) && t[hashes..].starts_with(' ') {
        return t[hashes..].trim_start().to_owned();
    }
    for marker in ["- ", "* ", "+ "] {
        if let Some(rest) = t.strip_prefix(marker) {
            return rest.to_owned();
        }
    }
    let digits = t.chars().take_while(char::is_ascii_digit).count();
    if digits > 0 {
        let rest = &t[digits..];
        if let Some(r) = rest.strip_prefix(". ").or_else(|| rest.strip_prefix(") ")) {
            return r.to_owned();
        }
    }
    line.to_owned()
}

/// `[words](target)` becomes `words`.
fn strip_links(s: &str) -> String {
    let mut out = String::with_capacity(s.len());
    let mut rest = s;
    while let Some(open) = rest.find('[') {
        let after = &rest[open + 1..];
        if let Some(close) = after.find("](")
            && !after[..close].contains('\n')
            && let Some(end) = after[close + 2..].find(')')
            && !after[close + 2..close + 2 + end].contains('\n')
        {
            out.push_str(&rest[..open]);
            out.push_str(&after[..close]);
            rest = &after[close + 2 + end + 1..];
            continue;
        }
        out.push_str(&rest[..=open]);
        rest = after;
    }
    out.push_str(rest);
    out
}

/// Emphasis and code marks go: every `*` and backtick, and an `_` at
/// the edge of a word (never inside one, as in `snake_case`).
fn strip_marks(s: &str) -> String {
    let chars: Vec<char> = s.chars().collect();
    let mut out = String::with_capacity(s.len());
    for (i, &c) in chars.iter().enumerate() {
        match c {
            '*' | '`' => {}
            '_' => {
                let before = i.checked_sub(1).map(|j| chars[j]);
                let after = chars.get(i + 1).copied();
                let inside = before.is_some_and(char::is_alphanumeric)
                    && after.is_some_and(char::is_alphanumeric);
                if inside {
                    out.push(c);
                }
            }
            _ => out.push(c),
        }
    }
    out
}

/// The first finished sentence in a reply still arriving, said aloud, and
/// how many bytes of `buffer` it used; `None` until one ends. A sentence
/// ends at `.`, `!`, `?` or `…` followed by white space, or at a line
/// break. A part with nothing to say is skipped (its bytes still used).
#[must_use]
pub fn next_sentence(buffer: &str) -> Option<(String, usize)> {
    let mut start = 0;
    loop {
        let rest = &buffer[start..];
        let chars: Vec<(usize, char)> = rest.char_indices().collect();
        let mut end = None;
        for (k, &(i, c)) in chars.iter().enumerate() {
            if c == '\n' {
                end = Some(i + 1);
                break;
            }
            if matches!(c, '.' | '!' | '?' | '…') {
                // Closing marks may follow (`**Yes!**`, a quote, a bracket).
                let mut n = k + 1;
                while n < chars.len()
                    && matches!(
                        chars[n].1,
                        '*' | '_' | '`' | '"' | '\'' | ')' | '»' | '”' | '’'
                    )
                {
                    n += 1;
                }
                if let Some(&(j, next)) = chars.get(n)
                    && next.is_whitespace()
                {
                    end = Some(j + next.len_utf8());
                    break;
                }
            }
        }
        let end = end?;
        let said = spoken_text(&rest[..end]);
        start += end;
        if !said.is_empty() {
            return Some((said, start));
        }
    }
}

/// One phrase of 16-bit little-endian mono PCM at `sample_rate`, as a WAV
/// file (the service takes nothing else).
#[must_use]
pub fn wav(pcm: &[u8], sample_rate: u32) -> Vec<u8> {
    let data = u32::try_from(pcm.len()).unwrap_or(u32::MAX);
    let mut out = Vec::with_capacity(44 + pcm.len());
    out.extend_from_slice(b"RIFF");
    out.extend_from_slice(&(36 + data).to_le_bytes());
    out.extend_from_slice(b"WAVEfmt ");
    out.extend_from_slice(&16u32.to_le_bytes());
    out.extend_from_slice(&1u16.to_le_bytes()); // PCM
    out.extend_from_slice(&1u16.to_le_bytes()); // mono
    out.extend_from_slice(&sample_rate.to_le_bytes());
    out.extend_from_slice(&(sample_rate * 2).to_le_bytes()); // bytes per second
    out.extend_from_slice(&2u16.to_le_bytes()); // block align
    out.extend_from_slice(&16u16.to_le_bytes()); // bits per sample
    out.extend_from_slice(b"data");
    out.extend_from_slice(&data.to_le_bytes());
    out.extend_from_slice(pcm);
    out
}

impl Core {
    fn voice_product(&self) -> Result<()> {
        if self.remote.domain() == "wellness" {
            Ok(())
        } else {
            Err(CoreError::InvalidMessage)
        }
    }

    fn voice_online<T>(&self, call: impl Fn(&str) -> Result<T>) -> Result<T> {
        let session = self.fresh_session()?;
        match call(&session.access_token) {
            Err(CoreError::SignedOut) => call(&self.renew(&session)?.access_token),
            other => other,
        }
    }

    /// What the product's speech service can do (`portal-voice` status).
    ///
    /// # Errors
    /// [`CoreError::InvalidMessage`] for another product; the online
    /// errors.
    pub fn voice_caps(&self) -> Result<VoiceCaps> {
        self.voice_product()?;
        let (stt, tts) = self.voice_online(|t| self.remote.voice_caps(t))?;
        Ok(VoiceCaps { stt, tts })
    }

    /// One phrase to text through the product's own service: `pcm` is
    /// 16-bit little-endian mono at `sample_rate`; nothing is kept.
    ///
    /// # Errors
    /// [`CoreError::InvalidMessage`] for an unknown language, no audio,
    /// more than a minute, or another product; `Server`
    /// (`voice_not_configured`) when the service has no ear; the online
    /// errors.
    pub fn transcribe(&self, pcm: &[u8], sample_rate: u32, lang: &str) -> Result<String> {
        self.voice_product()?;
        if !matches!(lang, "en" | "fr")
            || pcm.is_empty()
            || pcm.len() > MAX_PCM_BYTES
            || !(8_000..=48_000).contains(&sample_rate)
        {
            return Err(CoreError::InvalidMessage);
        }
        let audio = wav(pcm, sample_rate);
        let text = self.voice_online(|t| self.remote.transcribe(t, &audio, lang))?;
        Ok(text.trim().to_owned())
    }

    /// A text said aloud by the product's own service: the audio, as the
    /// service sends it. The text is said as [`spoken_text`] has it.
    ///
    /// # Errors
    /// [`CoreError::InvalidMessage`] for an unknown language, nothing to
    /// say, or another product; `Server` (`voice_not_configured`) when the
    /// service has no voice; the online errors.
    pub fn synthesize(&self, text: &str, lang: &str) -> Result<Vec<u8>> {
        self.voice_product()?;
        let said: String = spoken_text(text).chars().take(MAX_SPEAK_CHARS).collect();
        if !matches!(lang, "en" | "fr") || said.is_empty() {
            return Err(CoreError::InvalidMessage);
        }
        self.voice_online(|t| self.remote.synthesize(t, &said, lang))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn listening_goes_to_the_device_then_dutiva_then_the_platform_with_consent() {
        assert_eq!(listen_route(true, true, true, true), Some("device"));
        assert_eq!(listen_route(false, true, true, true), Some("server"));
        assert_eq!(listen_route(false, false, true, true), Some("platform"));
        // Without consent, never the platform's cloud recognizer.
        assert_eq!(listen_route(false, false, true, false), None);
        assert_eq!(listen_route(false, false, false, true), None);
        assert_eq!(speak_route(true, true), Some("device"));
        assert_eq!(speak_route(false, true), Some("server"));
        assert_eq!(speak_route(false, false), None);
    }

    #[test]
    fn she_says_the_words_never_the_markers() {
        assert_eq!(
            spoken_text(
                "## A plan\n- **Breathe** slowly\n2. Read [the guide](https://x.ca)  \n`now`"
            ),
            "A plan\nBreathe slowly\nRead the guide\nnow"
        );
        assert_eq!(
            spoken_text("_Gently_, keep snake_case"),
            "Gently, keep snake_case"
        );
        assert_eq!(spoken_text("*one* and **two**"), "one and two");
        assert_eq!(spoken_text("  \n "), "");
        assert_eq!(spoken_text("[not a link"), "[not a link");
    }

    #[test]
    fn sentences_are_spoken_once_they_end() {
        assert_eq!(next_sentence("Hello there"), None);
        let (s, used) = next_sentence("Hello there. How are").unwrap();
        assert_eq!((s.as_str(), used), ("Hello there.", 13));
        assert_eq!(next_sentence("Version 3.5 is"), None);
        let (s, _) = next_sentence("**Yes!** Then").unwrap();
        assert_eq!(s, "Yes!");
        // A part with nothing to say is skipped.
        let (s, used) = next_sentence("- \nDone. ").unwrap();
        assert_eq!((s.as_str(), used), ("Done.", 9));
        let (s, _) = next_sentence("Ça va… Oui").unwrap();
        assert_eq!(s, "Ça va…");
    }

    #[test]
    fn a_phrase_is_wrapped_as_wav() {
        let w = wav(&[1, 0, 2, 0], 16_000);
        assert_eq!(&w[..4], b"RIFF");
        assert_eq!(&w[8..16], b"WAVEfmt ");
        assert_eq!(u32::from_le_bytes([w[4], w[5], w[6], w[7]]), 40);
        assert_eq!(u32::from_le_bytes([w[24], w[25], w[26], w[27]]), 16_000);
        assert_eq!(u32::from_le_bytes([w[40], w[41], w[42], w[43]]), 4);
        assert_eq!(&w[44..], &[1, 0, 2, 0]);
    }
}
