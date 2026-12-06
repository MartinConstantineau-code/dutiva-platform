//! The memory embedding rung, on the device only.
//!
//! `lexical-v1` is deliberately portable: a normalized lexical vector with
//! no network, platform SDK or large dependency. It is the bootstrap engine
//! behind the same storage and ranking seam a neural embedder can later use;
//! it is honest lexical similarity, not a claim of semantic understanding.

use unicode_normalization::UnicodeNormalization;

/// The embedder version written beside each vector.
pub(crate) const EMBEDDING_MODEL: &str = "lexical-v1";
/// One vector's width. Small enough for watches, wide enough to keep token
/// collisions rare for memory-sized text.
pub(crate) const DIMENSIONS: usize = 256;

fn fnv1a(bytes: &[u8]) -> u64 {
    let mut h = 0xcbf2_9ce4_8422_2325_u64;
    for b in bytes {
        h ^= u64::from(*b);
        h = h.wrapping_mul(0x0100_0000_01b3);
    }
    h
}

fn add_feature(v: &mut [f32], feature: &str, weight: f32) {
    let h = fnv1a(feature.as_bytes());
    let sign_h = fnv1a(format!("sign:{feature}").as_bytes());
    let sign = if sign_h & 1 == 0 { 1.0 } else { -1.0 };
    let index = usize::try_from(h % DIMENSIONS as u64).unwrap_or(0);
    v[index] += sign * weight;
}

fn combining_mark(c: char) -> bool {
    matches!(
        c as u32,
        0x0300..=0x036f | 0x1ab0..=0x1aff | 0x1dc0..=0x1dff | 0x20d0..=0x20ff | 0xfe20..=0xfe2f
    )
}

fn normalized_words(text: &str) -> Vec<String> {
    let mut words = Vec::new();
    let mut word = String::new();
    for c in text.nfkd() {
        if c.is_alphanumeric() {
            word.push(c);
        } else if combining_mark(c) {
            // A combining accent belongs to the letter before it; NFKD has
            // separated the two, and the letter alone carries the token.
        } else if !word.is_empty() {
            words.push(std::mem::take(&mut word));
        }
    }
    if !word.is_empty() {
        words.push(word);
    }
    words
        .into_iter()
        .map(|w| w.to_lowercase())
        .filter(|w| w.chars().count() >= 2)
        .collect()
}

/// Embeds text as a unit vector. Whole words carry most of the weight;
/// character trigrams catch inflections and small spelling differences.
pub(crate) fn embed(text: &str) -> Vec<f32> {
    let mut v = vec![0.0_f32; DIMENSIONS];
    for word in normalized_words(text) {
        add_feature(&mut v, &format!("w:{word}"), 1.0);
        let chars: Vec<char> = word.chars().collect();
        if chars.len() >= 3 {
            for n in 0..=chars.len() - 3 {
                let tri: String = chars[n..n + 3].iter().collect();
                add_feature(&mut v, &format!("t:{tri}"), 0.25);
            }
        }
    }
    let norm = v.iter().map(|x| x * x).sum::<f32>().sqrt();
    if norm > 0.0 {
        for x in &mut v {
            *x /= norm;
        }
    }
    v
}

/// Cosine similarity of two unit vectors (a dot product). Missing or
/// malformed vectors never match.
pub(crate) fn cosine(a: &[f32], b: &[f32]) -> f32 {
    if a.len() != DIMENSIONS || b.len() != DIMENSIONS {
        return 0.0;
    }
    a.iter().zip(b).map(|(x, y)| x * y).sum()
}

pub(crate) fn vector_bytes(v: &[f32]) -> Vec<u8> {
    v.iter().flat_map(|x| x.to_le_bytes()).collect()
}

pub(crate) fn vector_read(bytes: &[u8]) -> Option<Vec<f32>> {
    if bytes.len() != DIMENSIONS * 4 {
        return None;
    }
    Some(
        bytes
            .as_chunks::<4>()
            .0
            .iter()
            .map(|b| f32::from_le_bytes(*b))
            .collect(),
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn similar_words_score_above_unrelated_words() {
        let memory = embed("I feel calmer when I walk after supper");
        let query = embed("calm walk");
        let unrelated = embed("quarterly revenue margin");
        assert!(cosine(&memory, &query) > 0.3);
        assert!(cosine(&memory, &unrelated) < 0.05);
    }

    #[test]
    fn accents_and_inflections_still_meet() {
        let a = embed("Je pre\u{301}fe\u{300}re marcher calmement");
        let b = embed("prefere marche calme");
        assert!(cosine(&a, &b) > 0.15);
    }

    #[test]
    fn vectors_round_trip() {
        let v = embed("a memory vector");
        assert_eq!(vector_read(&vector_bytes(&v)), Some(v));
    }
}
