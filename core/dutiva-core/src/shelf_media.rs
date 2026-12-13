//! Streaming a kept MP4 in pieces (ADR-0028, decision 6), so a film starts
//! at once instead of after its whole file is decrypted.
//!
//! A browser plays a stream through Media Source Extensions, which take
//! fragmented MP4 only. The file a person keeps is never changed: what
//! they get back from "Save a copy" is what they added, byte for byte.
//! Instead this reads the file's own index (its `moov` box) and plans
//! fragments over it:
//!
//! - an init segment: the file's `moov`, its sample tables emptied, with
//!   `mvex` saying fragments follow;
//! - one fragment per stretch of about [`TARGET_MS`] starting on a
//!   keyframe: a `moof` (each track's samples: sizes, durations, flags and
//!   composition offsets) and an `mdat` header, written here, and the byte
//!   ranges of the original file that follow them in that order.
//!
//! The app reads those ranges (decrypting chunk by chunk) and appends the
//! fragment. Only the first video track and the first audio track play;
//! a codec a browser can't name here (HEVC, AV1, VP9 in MP4) is
//! `None`, and the app plays the whole decrypted copy instead.

/// About how long each fragment plays.
pub const TARGET_MS: u64 = 2000;

pub use dutiva_types::shelf::ShelfBox as Mp4Box;

/// A box's header, from the bytes at its start (16 are always enough).
#[must_use]
pub fn box_at(b: &[u8]) -> Option<Mp4Box> {
    let size = u32::from_be_bytes(b.get(0..4)?.try_into().ok()?);
    let kind = b.get(4..8)?;
    if !kind.iter().all(|c| c.is_ascii_graphic() || *c == b' ') {
        return None;
    }
    let (size, header) = match size {
        1 => (u64::from_be_bytes(b.get(8..16)?.try_into().ok()?), 16),
        0 => (0, 8),
        s => (u64::from(s), 8),
    };
    if size != 0 && size < u64::from(header) {
        return None;
    }
    Some(Mp4Box {
        kind: String::from_utf8_lossy(kind).into_owned(),
        header,
        size,
    })
}

// ---------------------------------------------------------------- reading

fn u32_at(b: &[u8], at: usize) -> Option<u32> {
    Some(u32::from_be_bytes(b.get(at..at + 4)?.try_into().ok()?))
}

fn u64_at(b: &[u8], at: usize) -> Option<u64> {
    Some(u64::from_be_bytes(b.get(at..at + 8)?.try_into().ok()?))
}

/// A box inside a parent's body: its type, the whole box and its body.
struct Child<'a> {
    kind: [u8; 4],
    whole: &'a [u8],
    body: &'a [u8],
}

fn children(b: &[u8]) -> Vec<Child<'_>> {
    let mut out = Vec::new();
    let mut at = 0usize;
    // A real index has dozens of boxes, not thousands. A hostile small
    // index is otherwise a memory attack one eight-byte box at a time.
    while at + 8 <= b.len() && out.len() < 4096 {
        let Some(head) = box_at(&b[at..]) else { break };
        let size = if head.size == 0 {
            b.len() - at
        } else {
            match usize::try_from(head.size) {
                Ok(s) if at + s <= b.len() => s,
                _ => break,
            }
        };
        let kind: [u8; 4] = b[at + 4..at + 8].try_into().unwrap_or([0; 4]);
        out.push(Child {
            kind,
            whole: &b[at..at + size],
            body: &b[at + head.header as usize..at + size],
        });
        at += size;
    }
    out
}

fn child(b: &[u8], kind: [u8; 4]) -> Option<Child<'_>> {
    children(b).into_iter().find(|c| c.kind == kind)
}

/// One sample: where its bytes are, how long it is, when it decodes and
/// shows, and whether a decoder can start there.
#[derive(Debug, Clone, Copy)]
struct Sample {
    offset: u64,
    size: u32,
    dts: u64,
    duration: u32,
    cts: i32,
    sync: bool,
}

struct Track {
    id: u32,
    video: bool,
    timescale: u32,
    /// As a browser names it; `None` for a codec this doesn't name.
    codec: Option<String>,
    trak: Vec<u8>,
    samples: Vec<Sample>,
}

/// A full box's version.
fn version(body: &[u8]) -> u8 {
    body.first().copied().unwrap_or(0)
}

fn track(trak: &Child<'_>) -> Option<Track> {
    let tkhd = child(trak.body, *b"tkhd")?.body;
    let id = if version(tkhd) == 1 {
        u32_at(tkhd, 20)?
    } else {
        u32_at(tkhd, 12)?
    };
    let mdia = child(trak.body, *b"mdia")?.body;
    let mdhd = child(mdia, *b"mdhd")?.body;
    let timescale = if version(mdhd) == 1 {
        u32_at(mdhd, 20)?
    } else {
        u32_at(mdhd, 12)?
    };
    if timescale == 0 {
        return None;
    }
    let handler = child(mdia, *b"hdlr")?.body.get(8..12)?;
    let video = match handler {
        b"vide" => true,
        b"soun" => false,
        _ => return None,
    };
    let stbl = child(child(mdia, *b"minf")?.body, *b"stbl")?.body;
    let codec = codec(child(stbl, *b"stsd")?.body);
    let samples = samples(stbl)?;
    Some(Track {
        id,
        video,
        timescale,
        codec,
        trak: trak.whole.to_vec(),
        samples,
    })
}

/// The codec as a browser names it, for the sample description's first
/// entry; `None` for one this doesn't name.
fn codec(stsd: &[u8]) -> Option<String> {
    let entry = children(stsd.get(8..)?).into_iter().next()?;
    match &entry.kind {
        b"avc1" | b"avc3" => {
            // A visual sample entry's own fields are 78 bytes.
            let avcc = child(entry.body.get(78..)?, *b"avcC")?.body;
            Some(format!(
                "{}.{:02x}{:02x}{:02x}",
                String::from_utf8_lossy(&entry.kind),
                avcc.get(1)?,
                avcc.get(2)?,
                avcc.get(3)?
            ))
        }
        // An audio sample entry's own fields are 28 bytes.
        b"mp4a" => Some(mp4a(child(entry.body.get(28..)?, *b"esds")?.body)),
        b"Opus" => Some("opus".into()),
        b"fLaC" => Some("flac".into()),
        _ => None,
    }
}

/// `mp4a.40.<audio object type>` from an `esds`, `mp4a.40.2` (AAC-LC)
/// when it can't be read.
fn mp4a(esds: &[u8]) -> String {
    fn descriptor(b: &[u8], at: usize) -> Option<(u8, usize, usize)> {
        let tag = *b.get(at)?;
        let mut len = 0usize;
        let mut i = at + 1;
        for _ in 0..4 {
            let byte = *b.get(i)?;
            i += 1;
            len = (len << 7) | usize::from(byte & 0x7F);
            if byte & 0x80 == 0 {
                break;
            }
        }
        Some((tag, i, len))
    }
    let read = || -> Option<String> {
        let (tag, at, _) = descriptor(esds, 4)?;
        if tag != 3 {
            return None;
        }
        let flags = *esds.get(at + 2)?;
        let mut at = at + 3;
        if flags & 0x80 != 0 {
            at += 2;
        }
        if flags & 0x40 != 0 {
            at += 1 + usize::from(*esds.get(at)?);
        }
        if flags & 0x20 != 0 {
            at += 2;
        }
        let (tag, at, _) = descriptor(esds, at)?;
        if tag != 4 {
            return None;
        }
        let oti = *esds.get(at)?;
        if oti != 0x40 {
            return Some(format!("mp4a.{oti:x}"));
        }
        let (tag, at, _) = descriptor(esds, at + 13)?;
        if tag != 5 {
            return None;
        }
        Some(format!("mp4a.40.{}", esds.get(at)? >> 3))
    };
    read().unwrap_or_else(|| "mp4a.40.2".into())
}

// A hostile index can name billions of samples in a small file. One
// million already covers nine hours of ordinary video; beyond that the
// file is not streamable here rather than an allocation attack.
const MAX_SAMPLES: usize = 1_000_000;

/// Every sample of a track, from its sample tables.
#[allow(clippy::too_many_lines)] // one pass over the MP4 sample tables, in file order
fn samples(stbl: &[u8]) -> Option<Vec<Sample>> {
    let stsz = child(stbl, *b"stsz")?.body;
    let fixed = u32_at(stsz, 4)?;
    let count = u32_at(stsz, 8)? as usize;
    if count == 0
        || count > MAX_SAMPLES
        || (fixed == 0 && count > (stsz.len().saturating_sub(12)) / 4)
    {
        return None;
    }
    let size = |i: usize| -> Option<u32> {
        if fixed == 0 {
            u32_at(stsz, 12 + 4 * i)
        } else {
            Some(fixed)
        }
    };
    // Chunk offsets.
    let chunks: Vec<u64> = if let Some(stco) = child(stbl, *b"stco") {
        let n = u32_at(stco.body, 4)? as usize;
        if n == 0 || n > MAX_SAMPLES || n > (stco.body.len().saturating_sub(8)) / 4 {
            return None;
        }
        (0..n)
            .map(|i| u32_at(stco.body, 8 + 4 * i).map(u64::from))
            .collect::<Option<_>>()?
    } else {
        let co64 = child(stbl, *b"co64")?.body;
        let n = u32_at(co64, 4)? as usize;
        if n == 0 || n > MAX_SAMPLES || n > (co64.len().saturating_sub(8)) / 8 {
            return None;
        }
        (0..n)
            .map(|i| u64_at(co64, 8 + 8 * i))
            .collect::<Option<_>>()?
    };
    // Samples per chunk, as runs.
    let runs_of = child(stbl, *b"stsc")?.body;
    let runs = u32_at(runs_of, 4)? as usize;
    if runs > (runs_of.len().saturating_sub(8)) / 12 {
        return None;
    }
    let mut per_chunk = vec![0u32; chunks.len()];
    let mut before = 0usize;
    for r in 0..runs {
        let first = u32_at(runs_of, 8 + 12 * r)? as usize;
        let n = u32_at(runs_of, 12 + 12 * r)?;
        let next = if r + 1 < runs {
            u32_at(runs_of, 8 + 12 * (r + 1))? as usize
        } else {
            chunks.len() + 1
        };
        // Runs are one-based and strictly increasing in MP4. Enforcing
        // that keeps every chunk in one run; overlapping hostile runs are
        // otherwise quadratic assignments in a small index.
        if first == 0 || first > chunks.len() || first <= before || next <= first {
            return None;
        }
        before = first;
        for c in first..next.min(chunks.len() + 1) {
            per_chunk[c - 1] = n;
        }
    }
    // Decoding times.
    let stts = child(stbl, *b"stts")?.body;
    let entries = u32_at(stts, 4)? as usize;
    if entries > (stts.len().saturating_sub(8)) / 8 {
        return None;
    }
    let mut durations = Vec::with_capacity(count);
    for e in 0..entries {
        let n = u32_at(stts, 8 + 8 * e)?;
        let d = u32_at(stts, 12 + 8 * e)?;
        for _ in 0..n {
            if durations.len() >= count {
                break;
            }
            durations.push(d);
        }
    }
    // Composition offsets (B-frames).
    let mut cts = vec![0i32; count];
    if let Some(ctts) = child(stbl, *b"ctts") {
        let entries = u32_at(ctts.body, 4)? as usize;
        if entries > (ctts.body.len().saturating_sub(8)) / 8 {
            return None;
        }
        let mut i = 0usize;
        for e in 0..entries {
            let n = u32_at(ctts.body, 8 + 8 * e)?;
            let raw = u32_at(ctts.body, 12 + 8 * e)?;
            // Read as signed either way: version 0 offsets are small.
            let off = i32::from_be_bytes(raw.to_be_bytes());
            for _ in 0..n {
                if i >= count {
                    break;
                }
                cts[i] = off;
                i += 1;
            }
        }
    }
    // Keyframes; with no table, every sample is one.
    let sync: Option<Vec<u32>> = if let Some(s) = child(stbl, *b"stss") {
        let n = u32_at(s.body, 4)? as usize;
        if n > MAX_SAMPLES || n > (s.body.len().saturating_sub(8)) / 4 {
            return None;
        }
        Some((0..n).filter_map(|i| u32_at(s.body, 8 + 4 * i)).collect())
    } else {
        None
    };
    let mut out = Vec::with_capacity(count);
    let mut dts = 0u64;
    let mut i = 0usize;
    for (c, &start) in chunks.iter().enumerate() {
        let mut offset = start;
        for _ in 0..per_chunk[c] {
            if i >= count {
                break;
            }
            let s = size(i)?;
            let duration = durations.get(i).copied().unwrap_or(0);
            out.push(Sample {
                offset,
                size: s,
                dts,
                duration,
                cts: cts[i],
                sync: sync.as_ref().is_none_or(|k| {
                    k.binary_search(&(u32::try_from(i + 1).unwrap_or(u32::MAX)))
                        .is_ok()
                }),
            });
            offset = offset.checked_add(u64::from(s))?;
            dts = dts.checked_add(u64::from(duration))?;
            i += 1;
        }
    }
    (out.len() == count && count > 0).then_some(out)
}

// ---------------------------------------------------------------- writing

fn bx(kind: [u8; 4], body: &[u8]) -> Vec<u8> {
    let mut out = Vec::with_capacity(8 + body.len());
    out.extend_from_slice(
        &u32::try_from(8 + body.len())
            .unwrap_or(u32::MAX)
            .to_be_bytes(),
    );
    out.extend_from_slice(&kind);
    out.extend_from_slice(body);
    out
}

/// A full box with version 0, flags 0, and `body`.
fn full(kind: [u8; 4], body: &[u8]) -> Vec<u8> {
    let mut b = vec![0u8; 4];
    b.extend_from_slice(body);
    bx(kind, &b)
}

/// The track as a fragmented file declares it: its sample description
/// kept, its sample tables empty.
fn init_trak(trak: &[u8]) -> Option<Vec<u8>> {
    let body = &trak[8..];
    let mut out = Vec::new();
    for c in children(body) {
        match &c.kind {
            b"tkhd" | b"edts" => out.extend_from_slice(c.whole),
            b"mdia" => {
                let mut mdia = Vec::new();
                for m in children(c.body) {
                    match &m.kind {
                        b"mdhd" | b"hdlr" => mdia.extend_from_slice(m.whole),
                        b"minf" => {
                            let mut minf = Vec::new();
                            for n in children(m.body) {
                                match &n.kind {
                                    b"stbl" => {
                                        let stsd = child(n.body, *b"stsd")?.whole;
                                        let mut stbl = stsd.to_vec();
                                        stbl.extend(full(*b"stts", &[0; 4]));
                                        stbl.extend(full(*b"stsc", &[0; 4]));
                                        stbl.extend(full(*b"stsz", &[0; 8]));
                                        stbl.extend(full(*b"stco", &[0; 4]));
                                        minf.extend(bx(*b"stbl", &stbl));
                                    }
                                    _ => minf.extend_from_slice(n.whole),
                                }
                            }
                            mdia.extend(bx(*b"minf", &minf));
                        }
                        _ => {}
                    }
                }
                out.extend(bx(*b"mdia", &mdia));
            }
            _ => {}
        }
    }
    Some(bx(*b"trak", &out))
}

/// A planned stream: what the app asks for, fragment by fragment.
pub struct Plan {
    tracks: Vec<Track>,
    /// Each fragment's first sample index, per track.
    cuts: Vec<Vec<usize>>,
    /// The init segment.
    pub init: Vec<u8>,
    /// `video/mp4; codecs="…"` or `audio/mp4; codecs="…"`.
    pub mime: String,
    /// How long it plays, in milliseconds.
    pub duration_ms: u64,
    /// Each fragment's start and length, in milliseconds.
    pub segments: Vec<(u64, u64)>,
}

/// A fragment: the bytes written here (`moof` and the `mdat` header),
/// then the original file's byte ranges, in order.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Fragment {
    /// The `moof` box and the `mdat` box's header.
    pub head: Vec<u8>,
    /// Where the samples are in the original file, in the order they
    /// follow the head.
    pub ranges: Vec<(u64, u32)>,
}

fn ms(t: u64, timescale: u32) -> u64 {
    u64::try_from(u128::from(t) * 1000 / u128::from(timescale)).unwrap_or(u64::MAX)
}

/// The plan for a file whose `moov` box is `moov` (the whole box), or
/// `None` when it can't be streamed this way.
#[must_use]
pub fn plan(moov: &[u8]) -> Option<Plan> {
    let head = box_at(moov)?;
    if head.kind != "moov" {
        return None;
    }
    let body = moov.get(head.header as usize..)?;
    let mvhd = child(body, *b"mvhd")?.whole.to_vec();
    let mut video = None;
    let mut audio = None;
    for c in children(body).iter().filter(|c| &c.kind == b"trak") {
        let Some(t) = track(c) else { continue };
        if t.video && video.is_none() {
            video = Some(t);
        } else if !t.video && audio.is_none() {
            audio = Some(t);
        }
    }
    // A video this can't name is not streamed at all (the browser may
    // still play the whole copy); audio it can't name is left out.
    if video.as_ref().is_some_and(|v| v.codec.is_none()) {
        return None;
    }
    let audio = audio.filter(|a| a.codec.is_some());
    let tracks: Vec<Track> = video.into_iter().chain(audio).collect();
    if tracks.is_empty() {
        return None;
    }
    // Cut the leading track (video if any) on keyframes about every
    // TARGET_MS; the others where their decoding times cross the cuts.
    let lead = &tracks[0];
    let mut lead_cuts = vec![0usize];
    let mut since = lead.samples[0].dts;
    let target = u64::from(lead.timescale) * TARGET_MS / 1000;
    for (i, s) in lead.samples.iter().enumerate().skip(1) {
        if s.sync && s.dts - since >= target {
            lead_cuts.push(i);
            since = s.dts;
        }
    }
    let cut_ms: Vec<u64> = lead_cuts
        .iter()
        .map(|&i| ms(lead.samples[i].dts, lead.timescale))
        .collect();
    let mut cuts = vec![lead_cuts];
    for t in &tracks[1..] {
        let mut c = Vec::with_capacity(cut_ms.len());
        let mut i = 0usize;
        for (n, &at) in cut_ms.iter().enumerate() {
            if n == 0 {
                c.push(0);
                continue;
            }
            while i < t.samples.len() && ms(t.samples[i].dts, t.timescale) < at {
                i += 1;
            }
            c.push(i);
        }
        cuts.push(c);
    }
    let end = |t: &Track| {
        let last = t
            .samples
            .last()
            .map_or(0, |s| s.dts + u64::from(s.duration));
        ms(last, t.timescale)
    };
    let duration_ms = tracks.iter().map(end).max().unwrap_or(0);
    let segments = cut_ms
        .iter()
        .enumerate()
        .map(|(n, &start)| {
            let stop = cut_ms.get(n + 1).copied().unwrap_or(duration_ms);
            (start, stop.saturating_sub(start))
        })
        .collect();
    // The init segment.
    let mut moov_out = mvhd;
    for t in &tracks {
        moov_out.extend(init_trak(&t.trak)?);
    }
    let mut mvex = Vec::new();
    for t in &tracks {
        let mut trex = Vec::new();
        trex.extend_from_slice(&t.id.to_be_bytes());
        trex.extend_from_slice(&1u32.to_be_bytes());
        trex.extend_from_slice(&[0; 12]);
        mvex.extend(full(*b"trex", &trex));
    }
    moov_out.extend(bx(*b"mvex", &mvex));
    let mut init = bx(*b"ftyp", b"isom\0\0\x02\0isomiso6mp41");
    init.extend(bx(*b"moov", &moov_out));
    let codecs: Vec<&str> = tracks.iter().filter_map(|t| t.codec.as_deref()).collect();
    let mime = format!(
        "{}/mp4; codecs=\"{}\"",
        if tracks[0].video { "video" } else { "audio" },
        codecs.join(", ")
    );
    Some(Plan {
        tracks,
        cuts,
        init,
        mime,
        duration_ms,
        segments,
    })
}

impl Plan {
    /// The end of the last sample in the file: past the file's length,
    /// the index does not describe this file.
    #[must_use]
    pub fn end_offset(&self) -> u64 {
        self.tracks
            .iter()
            .flat_map(|t| &t.samples)
            .map(|s| s.offset + u64::from(s.size))
            .max()
            .unwrap_or(0)
    }

    /// Fragment `n` (0-based): its `moof` and `mdat` header, and the
    /// ranges of the original file that follow them.
    #[must_use]
    pub fn fragment(&self, n: usize) -> Option<Fragment> {
        if n >= self.segments.len() {
            return None;
        }
        let spans: Vec<(&Track, &[Sample])> = self
            .tracks
            .iter()
            .zip(&self.cuts)
            .filter_map(|(t, c)| {
                let a = c[n];
                let b = c.get(n + 1).copied().unwrap_or(t.samples.len());
                (a < b).then(|| (t, &t.samples[a..b]))
            })
            .collect();
        // Two passes: the trafs' sizes don't depend on their data offsets.
        let build = |offsets: &[i32]| -> Vec<u8> {
            let mut moof = full(
                *b"mfhd",
                &u32::try_from(n + 1).unwrap_or(u32::MAX).to_be_bytes(),
            );
            for ((t, samples), &offset) in spans.iter().zip(offsets) {
                // default-base-is-moof
                let mut tfhd = vec![0, 0x02, 0, 0];
                tfhd.extend_from_slice(&t.id.to_be_bytes());
                let mut tfdt = vec![1, 0, 0, 0];
                tfdt.extend_from_slice(&samples[0].dts.to_be_bytes());
                // Version 1 (signed composition offsets); data offset,
                // and each sample's duration, size, flags and offset.
                let mut trun = vec![1, 0, 0x0F, 0x01];
                trun.extend_from_slice(&u32::try_from(samples.len()).unwrap_or(0).to_be_bytes());
                trun.extend_from_slice(&offset.to_be_bytes());
                for s in *samples {
                    trun.extend_from_slice(&s.duration.to_be_bytes());
                    trun.extend_from_slice(&s.size.to_be_bytes());
                    let flags: u32 = if s.sync || !t.video {
                        0x0200_0000
                    } else {
                        0x0101_0000
                    };
                    trun.extend_from_slice(&flags.to_be_bytes());
                    trun.extend_from_slice(&s.cts.to_be_bytes());
                }
                let mut traf = bx(*b"tfhd", &tfhd);
                traf.extend(bx(*b"tfdt", &tfdt));
                traf.extend(bx(*b"trun", &trun));
                moof.extend(bx(*b"traf", &traf));
            }
            bx(*b"moof", &moof)
        };
        let moof_len = build(&vec![0; spans.len()]).len();
        let mut offsets = Vec::with_capacity(spans.len());
        let mut at = moof_len + 8;
        for (_, samples) in &spans {
            offsets.push(i32::try_from(at).ok()?);
            at += samples.iter().map(|s| s.size as usize).sum::<usize>();
        }
        let mut head = build(&offsets);
        let data = at - moof_len - 8;
        head.extend_from_slice(&u32::try_from(data + 8).ok()?.to_be_bytes());
        head.extend_from_slice(b"mdat");
        let mut ranges: Vec<(u64, u32)> = Vec::new();
        for (_, samples) in &spans {
            for s in *samples {
                match ranges.last_mut() {
                    Some((o, l)) if *o + u64::from(*l) == s.offset => *l += s.size,
                    _ => ranges.push((s.offset, s.size)),
                }
            }
        }
        Some(Fragment { head, ranges })
    }
}

#[cfg(test)]
#[allow(clippy::cast_possible_truncation)]
mod tests {
    use super::*;

    const CLIP: &[u8] = include_bytes!("fixtures/shelf_clip.mp4");

    fn moov() -> &'static [u8] {
        let mut at = 0usize;
        loop {
            let b = box_at(&CLIP[at..]).unwrap();
            if b.kind == "moov" {
                return &CLIP[at..at + b.size as usize];
            }
            at += b.size as usize;
        }
    }

    #[test]
    fn top_level_boxes_are_walked_to_the_index_at_the_end() {
        let kinds: Vec<String> = {
            let mut at = 0usize;
            let mut out = Vec::new();
            while at < CLIP.len() {
                let b = box_at(&CLIP[at..]).unwrap();
                out.push(b.kind.clone());
                at += b.size as usize;
            }
            out
        };
        assert_eq!(kinds, ["ftyp", "free", "mdat", "moov"]);
        assert_eq!(
            box_at(b"\0\0\0\x01mdat\0\0\0\x01\0\0\0\0").unwrap().size,
            1 << 32
        );
        assert!(
            box_at(b"\0\0\0\x04moov").is_none(),
            "smaller than its header"
        );
        assert!(
            box_at(b"\0\0\0\x10\x01\x02\x03\x04").is_none(),
            "not a box type"
        );
    }

    #[test]
    fn a_clip_plans_keyframe_fragments_with_its_codecs() {
        let p = plan(moov()).unwrap();
        assert_eq!(p.mime, "video/mp4; codecs=\"avc1.64000a, mp4a.40.2\"");
        assert!((2900..=3200).contains(&p.duration_ms), "{}", p.duration_ms);
        // A keyframe every second, fragments of at least two: two of them.
        assert_eq!(p.segments.len(), 2);
        assert_eq!(p.segments[0].0, 0);
        assert_eq!(p.tracks[0].samples.len(), 30);
        assert!(p.tracks[0].samples.iter().any(|s| s.cts != 0), "B-frames");
        // The init segment: ftyp, then a moov that says fragments follow,
        // with no sample left in its tables.
        let kinds: Vec<[u8; 4]> = children(&p.init).iter().map(|c| c.kind).collect();
        assert_eq!(kinds, [*b"ftyp", *b"moov"]);
        let moov = child(&p.init, *b"moov").unwrap();
        assert!(child(moov.body, *b"mvex").is_some());
        let traks = children(moov.body)
            .into_iter()
            .filter(|c| &c.kind == b"trak")
            .count();
        assert_eq!(traks, 2);
    }

    #[test]
    fn every_sample_is_in_exactly_one_fragment_in_its_place() {
        let p = plan(moov()).unwrap();
        let mut bytes = 0u64;
        let mut seen_video = 0usize;
        for n in 0..p.segments.len() {
            let f = p.fragment(n).unwrap();
            let moof = box_at(&f.head).unwrap();
            assert_eq!(moof.kind, "moof");
            let mdat = box_at(&f.head[moof.size as usize..]).unwrap();
            assert_eq!(mdat.kind, "mdat");
            let data: u64 = f.ranges.iter().map(|r| u64::from(r.1)).sum();
            assert_eq!(mdat.size, data + 8);
            assert_eq!(f.head.len() as u64, moof.size + 8);
            // Each traf's data offset lands inside this fragment's data.
            let body = &f.head[8..moof.size as usize];
            for traf in children(body).into_iter().filter(|c| &c.kind == b"traf") {
                let trun = child(traf.body, *b"trun").unwrap().body;
                let count = u32_at(trun, 4).unwrap() as usize;
                let offset = u64::from(u32_at(trun, 8).unwrap());
                assert!(offset >= moof.size + 8 && offset < moof.size + 8 + data);
                let id = u32_at(child(traf.body, *b"tfhd").unwrap().body, 4).unwrap();
                if id == p.tracks[0].id {
                    seen_video += count;
                    // A fragment starts on a keyframe.
                    assert_eq!(u32_at(trun, 20).unwrap(), 0x0200_0000);
                }
            }
            for &(o, l) in &f.ranges {
                assert!(o + u64::from(l) <= CLIP.len() as u64);
            }
            bytes += data;
        }
        let all: u64 = p
            .tracks
            .iter()
            .flat_map(|t| &t.samples)
            .map(|s| u64::from(s.size))
            .sum();
        assert_eq!(bytes, all);
        assert_eq!(seen_video, 30);
        assert!(p.fragment(p.segments.len()).is_none());
    }

    #[test]
    fn hostile_sample_and_box_counts_are_refused_or_bounded() {
        let mut bomb = moov().to_vec();
        let positions: Vec<usize> = bomb
            .windows(4)
            .enumerate()
            .filter_map(|(i, w)| (w == b"stsz").then_some(i))
            .collect();
        assert!(positions.len() >= 2);
        for at in positions {
            bomb[at + 12..at + 16].copy_from_slice(&u32::MAX.to_be_bytes());
        }
        assert!(plan(&bomb).is_none());

        let mut many = Vec::new();
        for _ in 0..5000 {
            many.extend_from_slice(&8u32.to_be_bytes());
            many.extend_from_slice(b"free");
        }
        assert_eq!(children(&many).len(), 4096);
    }

    #[test]
    fn what_cannot_be_named_is_not_streamed() {
        assert!(plan(b"\0\0\0\x08free").is_none());
        // A moov with no track this can play.
        let empty = bx(*b"moov", &full(*b"mvhd", &[0; 96]));
        assert!(plan(&empty).is_none());
        // An HEVC video: not named here, so the whole copy plays instead.
        let mut hevc = moov().to_vec();
        let at = hevc.windows(4).position(|w| w == b"avc1").unwrap();
        hevc[at..at + 4].copy_from_slice(b"hvc1");
        assert!(plan(&hevc).is_none());
    }
}
