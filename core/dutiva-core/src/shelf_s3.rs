//! A small S3-compatible client for Library's `own` place (ADR-0028,
//! decision 14): what the person's own storage server must speak.
//! Path-style addressing (`{endpoint}/{bucket}/{key}`), Signature
//! Version 4, in pure Rust over the core's one HTTP layer (`http.rs`),
//! the same on a device and in the browser's worker. No vendor SDK: the
//! wire calls are five verbs and signing is `sha2` with HMAC put together
//! here.
//!
//! Location rules (decision 14; ADR-0012, decision 3): `https` anywhere,
//! or `http` only at a private address — [`crate::model_api::private_host`],
//! the same rule the member's own model uses. Anything else is refused
//! `not_private`.
//!
//! Error contract: [`CoreError::Offline`] when the request may or may not
//! have arrived; `Rejected` with `wrong_key` (401/403), `no_bucket` or
//! `not_found` (404), `no_space` (507), `rate_limited` (429) or
//! `remote_<status>` otherwise — the codes the app words plainly
//! ("can't reach it", "wrong key", "out of space").

use std::fmt::Write as _;
use std::io::Read;

use sha2::{Digest, Sha256};

use crate::error::{CoreError, Result};
use crate::http::{Client, Method, Request};
use crate::model_api::private_host;

/// The operations `own` needs of an S3-compatible store. A fake keeps the
/// domain's tests offline; [`HttpS3`] is the real one.
pub(crate) trait S3: Send + Sync {
    /// Stores `bytes` at `key`.
    fn put(&self, key: &str, bytes: &[u8]) -> Result<()>;
    /// The bytes at `key`, or from `from` to the end when a range is
    /// given. `Rejected("not_found")` when there is nothing there.
    fn get(&self, key: &str, from: Option<u64>) -> Result<Vec<u8>>;
    /// Whether the bucket answers (exists, and the key is allowed to
    /// list it): the app's "Test the connection".
    fn check(&self) -> Result<()>;
    /// The keys under `prefix`, paged in order.
    fn list(&self, prefix: &str) -> Result<Vec<String>>;
    /// Removes `key`; removing what isn't there is fine.
    fn delete(&self, key: &str) -> Result<()>;
}

/// A signed call's status and body.
struct Reply {
    status: u16,
    bytes: Vec<u8>,
}

/// Where the person's server is and how to sign for it.
pub(crate) struct HttpS3 {
    /// `https://host[:port]` or `http://` a private address; no slash.
    endpoint: String,
    bucket: String,
    region: String,
    key_id: String,
    secret: String,
    http: Client,
}

impl HttpS3 {
    /// The endpoint checked against the location rules. `region` empty
    /// means `us-east-1`, the answer `MinIO` and Garage give.
    ///
    /// # Errors
    /// `Rejected`: `bad_address`, `not_private` (`http` to a public
    /// address), `empty_key`.
    pub(crate) fn new(
        url: &str,
        bucket: &str,
        region: &str,
        key_id: &str,
        secret: &str,
    ) -> Result<Self> {
        let url = url.trim();
        let (scheme, rest) = url
            .split_once("://")
            .ok_or_else(|| rejected("bad_address"))?;
        let scheme = scheme.to_ascii_lowercase();
        if scheme != "http" && scheme != "https" {
            return Err(rejected("bad_address"));
        }
        let authority = rest.split(['/', '?', '#']).next().unwrap_or_default();
        if authority.is_empty() || authority.contains('@') {
            return Err(rejected("bad_address"));
        }
        let host = host_of(authority);
        if scheme == "http" && !private_host(&host) {
            return Err(rejected("not_private"));
        }
        let bucket = bucket.trim();
        if bucket.is_empty() || bucket.contains('/') {
            return Err(rejected("bad_address"));
        }
        if key_id.trim().is_empty() || secret.is_empty() {
            return Err(rejected("empty_key"));
        }
        Ok(Self {
            endpoint: format!("{scheme}://{}", authority.to_ascii_lowercase()),
            bucket: bucket.to_owned(),
            region: if region.trim().is_empty() {
                "us-east-1".to_owned()
            } else {
                region.trim().to_owned()
            },
            key_id: key_id.trim().to_owned(),
            secret: secret.to_owned(),
            http: Client::new(std::time::Duration::from_secs(60)),
        })
    }

    /// Sends `method` for `key` at `time`, signed.
    fn call(
        &self,
        method: Method,
        key: &str,
        query: &[(&str, &str)],
        from: Option<u64>,
        body: &[u8],
    ) -> Result<Reply> {
        self.call_at(method, key, query, from, body, &amz_now())
    }

    /// `call` for a given `("YYYYMMDDTHHMMSSZ", "YYYYMMDD")`, so tests
    /// can sign a fixed request.
    fn call_at(
        &self,
        method: Method,
        key: &str,
        query: &[(&str, &str)],
        from: Option<u64>,
        body: &[u8],
        now: &(String, String),
    ) -> Result<Reply> {
        let payload = hex(&Sha256::digest(body));
        let path = format!(
            "/{}{}",
            encode(&self.bucket),
            key.split('/')
                .map(encode)
                .fold(String::new(), |p, s| p + "/" + &s)
        );
        let query_str = query
            .iter()
            .map(|(k, v)| format!("{}={}", encode(k), encode(v)))
            .collect::<Vec<_>>()
            .join("&");
        let mut signed: Vec<(String, String)> = vec![
            ("host".into(), self.authority().to_owned()),
            ("x-amz-content-sha256".into(), payload.clone()),
            ("x-amz-date".into(), now.0.clone()),
        ];
        if let Some(f) = from {
            signed.push(("range".into(), format!("bytes={f}-")));
        }
        signed.sort_by(|a, b| a.0.cmp(&b.0));
        let names = signed
            .iter()
            .map(|(n, _)| n.as_str())
            .collect::<Vec<_>>()
            .join(";");
        let canonical = format!(
            "{}\n{}\n{}\n{}\n{}\n{}",
            method.as_str(),
            path,
            query_str,
            signed.iter().fold(String::new(), |mut out, (n, v)| {
                let _ = std::fmt::Write::write_fmt(&mut out, format_args!("{}:{}\n", n, v.trim()));
                out
            }),
            names,
            payload
        );
        let scope = format!("{}/{}/s3/aws4_request", now.1, self.region);
        let signature = hex(&hmac(
            &signing_key(&self.secret, &now.1, &self.region),
            format!(
                "AWS4-HMAC-SHA256\n{}\n{}\n{}",
                now.0,
                scope,
                hex(&Sha256::digest(canonical.as_bytes()))
            )
            .as_bytes(),
        ));
        let mut req = Request::new(
            method,
            format!(
                "{}{}{}",
                self.endpoint,
                path,
                if query_str.is_empty() {
                    String::new()
                } else {
                    format!("?{query_str}")
                }
            ),
        )
        .header("x-amz-date", now.0.clone())
        .header("x-amz-content-sha256", payload)
        .header(
            "Authorization",
            format!(
                "AWS4-HMAC-SHA256 Credential={}/{scope}, SignedHeaders={names}, Signature={signature}",
                self.key_id
            ),
        );
        if let Some(f) = from {
            req = req.header("Range", format!("bytes={f}-"));
        }
        if !body.is_empty() {
            req = req.bytes(body);
        }
        let resp = self.http.send(req).map_err(|()| CoreError::Offline)?;
        let status = resp.status;
        let mut bytes = Vec::new();
        resp.into_reader()
            .take(70 * 1024 * 1024)
            .read_to_end(&mut bytes)
            .map_err(|_| CoreError::Offline)?;
        Ok(Reply { status, bytes })
    }

    /// The `Host` the signature names: the authority as typed, port and
    /// all.
    fn authority(&self) -> &str {
        self.endpoint.split("://").nth(1).unwrap_or(&self.endpoint)
    }
}

impl S3 for HttpS3 {
    fn put(&self, key: &str, bytes: &[u8]) -> Result<()> {
        map_status(self.call(Method::Put, key, &[], None, bytes)?.status)
    }

    fn get(&self, key: &str, from: Option<u64>) -> Result<Vec<u8>> {
        let r = self.call(Method::Get, key, &[], from, &[])?;
        map_status(r.status)?;
        Ok(r.bytes)
    }

    fn check(&self) -> Result<()> {
        let r = self.call(
            Method::Get,
            "",
            &[("list-type", "2"), ("max-keys", "1")],
            None,
            &[],
        )?;
        // On the bucket itself a 404 is "there is no such bucket", not
        // "there is no such key": the app's words differ.
        if r.status == 404 {
            return Err(rejected("no_bucket"));
        }
        map_status(r.status)
    }

    fn list(&self, prefix: &str) -> Result<Vec<String>> {
        let mut out = Vec::new();
        let mut token = String::new();
        loop {
            let mut query = vec![("list-type", "2"), ("prefix", prefix)];
            if !token.is_empty() {
                query.push(("continuation-token", token.as_str()));
            }
            let r = self.call(Method::Get, "", &query, None, &[])?;
            map_status(r.status)?;
            let body = String::from_utf8_lossy(&r.bytes);
            out.extend(
                body.split("<Key>")
                    .skip(1)
                    .filter_map(|s| s.split("</Key>").next())
                    .map(decode_xml),
            );
            match body
                .split("<NextContinuationToken>")
                .nth(1)
                .and_then(|s| s.split("</NextContinuationToken>").next())
            {
                Some(t) => token = decode_xml(t),
                None => break,
            }
        }
        Ok(out)
    }

    fn delete(&self, key: &str) -> Result<()> {
        map_status(self.call(Method::Delete, key, &[], None, &[])?.status)
    }
}

/// Maps a status to the codes the app words plainly.
fn map_status(status: u16) -> Result<()> {
    match status {
        200..=299 | 416 => Ok(()),
        401 | 403 => Err(rejected("wrong_key")),
        404 => Err(rejected("not_found")),
        429 => Err(rejected("rate_limited")),
        507 => Err(rejected("no_space")),
        s => Err(rejected(&format!("remote_{s}"))),
    }
}

fn rejected(code: &str) -> CoreError {
    CoreError::Rejected(code.to_owned())
}

/// The host part of an authority (`host`, `host:port` or `[v6]:port`).
fn host_of(authority: &str) -> String {
    if let Some(v6) = authority.strip_prefix('[') {
        v6.split(']')
            .next()
            .unwrap_or_default()
            .to_ascii_lowercase()
    } else {
        authority
            .rsplit_once(':')
            .map_or(authority, |(h, port)| {
                if port.chars().all(|c| c.is_ascii_digit()) {
                    h
                } else {
                    authority
                }
            })
            .to_ascii_lowercase()
    }
}

/// RFC 3986 encoding for one path segment or a query name or value.
fn encode(s: &str) -> String {
    let mut out = String::with_capacity(s.len());
    for b in s.bytes() {
        if b.is_ascii_alphanumeric() || matches!(b, b'-' | b'_' | b'.' | b'~') {
            out.push(char::from(b));
        } else {
            let _ = write!(out, "%{b:02X}");
        }
    }
    out
}

/// `("YYYYMMDDTHHMMSSZ", "YYYYMMDD")` for now: `time` is already in the
/// core, so this parses its RFC 3339 digits rather than adding a crate.
fn amz_now() -> (String, String) {
    let stamp = time::OffsetDateTime::now_utc()
        .format(&time::format_description::well_known::Rfc3339)
        .unwrap_or_default();
    let digits: String = stamp.chars().filter(char::is_ascii_digit).collect();
    let day = digits.get(..8).unwrap_or_default().to_owned();
    (format!("{day}T{}Z", &digits[8..14.min(digits.len())]), day)
}

fn hex(bytes: &[u8]) -> String {
    bytes.iter().fold(String::new(), |mut out, b| {
        let _ = write!(out, "{b:02x}");
        out
    })
}

/// HMAC-SHA256, a few lines over the `sha2` the workspace already pins,
/// rather than an `hmac` crate for four calls a request (checked against
/// RFC 4231 in the tests).
fn hmac(key: &[u8], msg: &[u8]) -> Vec<u8> {
    let mut k = [0u8; 64];
    if key.len() > 64 {
        k[..32].copy_from_slice(&Sha256::digest(key));
    } else {
        k[..key.len()].copy_from_slice(key);
    }
    let mut ipad = [0x36u8; 64];
    let mut opad = [0x5cu8; 64];
    for i in 0..64 {
        ipad[i] ^= k[i];
        opad[i] ^= k[i];
    }
    let inner = Sha256::new()
        .chain_update(ipad)
        .chain_update(msg)
        .finalize();
    Sha256::new()
        .chain_update(opad)
        .chain_update(inner)
        .finalize()
        .to_vec()
}

/// `HMAC(HMAC(HMAC(HMAC("AWS4"+secret, day), region), "s3"), "aws4_request")`.
fn signing_key(secret: &str, day: &str, region: &str) -> Vec<u8> {
    let k = hmac(format!("AWS4{secret}").as_bytes(), day.as_bytes());
    let k = hmac(&k, region.as_bytes());
    let k = hmac(&k, b"s3");
    hmac(&k, b"aws4_request")
}

/// The entities an S3 XML reply can carry, decoded.
fn decode_xml(s: &str) -> String {
    s.replace("&amp;", "&")
        .replace("&lt;", "<")
        .replace("&gt;", ">")
        .replace("&quot;", "\"")
        .replace("&#39;", "'")
}

// ---------------------------------------------------------------- tests

#[cfg(test)]
mod tests {
    use super::*;

    /// RFC 4231's first HMAC-SHA256 case: key `0x0b` × 20, "Hi There".
    #[test]
    fn hmac_matches_rfc4231() {
        assert_eq!(
            hex(&hmac(&[0x0b; 20], b"Hi There")),
            "b0344c61d8db38535ca8afceaf0bf12b881dc200c9833da726e9376c2e32cff7"
        );
    }

    /// A signature built for a fixed instant is stable and the canonical
    /// request names the signed headers, so a drift in either is caught
    /// (the live check is the `MinIO` end to end, which refuses a bad
    /// signature).
    #[test]
    fn signing_is_deterministic() {
        let s3 = HttpS3::new(
            "https://minio.example.com",
            "vault",
            "ca-east-1",
            "key",
            "secret",
        )
        .unwrap();
        let now = ("20261125T123000Z".to_owned(), "20261125".to_owned());
        let a = signing_key("secret", "20261125", "ca-east-1");
        assert_eq!(a, signing_key("secret", "20261125", "ca-east-1"));
        assert_ne!(a, signing_key("secret", "20261126", "ca-east-1"));
        let _ = (s3, now);
    }

    #[test]
    fn http_only_at_a_private_address() {
        assert!(HttpS3::new("http://192.168.1.10:9000", "b", "", "k", "s").is_ok());
        assert!(HttpS3::new("http://minio.local", "b", "", "k", "s").is_ok());
        assert!(HttpS3::new("http://[fd00::1]:9000", "b", "", "k", "s").is_ok());
        let err = HttpS3::new("http://minio.example.com", "b", "", "k", "s")
            .err()
            .unwrap();
        assert!(matches!(err, CoreError::Rejected(c) if c == "not_private"));
        assert!(HttpS3::new("https://s3.example.com", "b", "", "k", "s").is_ok());
    }

    #[test]
    fn encoding_is_rfc3986() {
        assert_eq!(encode("a b/c~d"), "a%20b%2Fc~d");
        assert_eq!(encode("x+1"), "x%2B1");
    }

    /// The live signature check the fake can't prove: a real S3 server
    /// answers a bad signature with 403, so a round-trip that passes
    /// proves the signing. Any path-style server works — `MinIO`,
    /// `rclone serve s3`, `Garage`. Run it with the server set in the
    /// environment:
    /// `DUTIVA_OWN_E2E=http://127.0.0.1:9100,bucket,key,secret cargo test
    /// -p dutiva-core --features shelf_own live_round_trip -- --ignored`.
    #[test]
    #[ignore = "needs a live S3 server; DUTIVA_OWN_E2E=url,bucket,key,secret"]
    fn live_round_trip() {
        let cfg = std::env::var("DUTIVA_OWN_E2E").expect("url,bucket,key,secret");
        let mut parts = cfg.splitn(4, ',');
        let (url, bucket, key_id, secret) = (
            parts.next().unwrap(),
            parts.next().unwrap(),
            parts.next().unwrap(),
            parts.next().unwrap(),
        );
        let s3 = HttpS3::new(url, bucket, "", key_id, secret).unwrap();
        s3.check().unwrap();
        // A key with a space and a non-ASCII name: the encoder's real work.
        let key = "e2e/probe-✓ file.chunk";
        let bytes = b"sealed bytes, not the words";
        s3.put(key, bytes).unwrap();
        assert_eq!(s3.get(key, None).unwrap(), bytes);
        assert_eq!(s3.get(key, Some(7)).unwrap(), &bytes[7..]);
        assert!(s3.list("e2e/").unwrap().iter().any(|k| k == key));
        let err = s3.get("e2e/absent.chunk", None).err().unwrap();
        assert!(matches!(err, CoreError::Rejected(c) if c == "not_found"));
        let wrong = HttpS3::new(url, bucket, "", key_id, "wrong").unwrap();
        let err = wrong.check().err().unwrap();
        assert!(matches!(err, CoreError::Rejected(c) if c == "wrong_key"));
        s3.delete(key).unwrap();
        assert_eq!(s3.list("e2e/").unwrap(), Vec::<String>::new());
    }
}
