//! The core's one HTTP client, so [`crate::supabase`] speaks to the server
//! the same way on every platform (ADR-0008). On a device it is `ureq`; in
//! the browser (`wasm32`) it is the page's own HTTP stack, through a
//! synchronous `XMLHttpRequest` — allowed only off the main thread, which
//! is where the web app runs the core (a worker).
//!
//! A transport failure is `Err(())`: the caller maps it to
//! [`crate::CoreError::Offline`], since the request may or may not have
//! arrived. An HTTP error status is a response, never an error here.

use std::io::Read;
use std::time::Duration;

/// The verbs the core uses.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
#[allow(dead_code)] // verbs are used by the product features that need them
pub(crate) enum Method {
    Get,
    Post,
    Patch,
    Delete,
    #[cfg(feature = "shelf_own")]
    Put,
}

impl Method {
    pub(crate) fn as_str(self) -> &'static str {
        match self {
            Self::Get => "GET",
            Self::Post => "POST",
            Self::Patch => "PATCH",
            Self::Delete => "DELETE",
            #[cfg(feature = "shelf_own")]
            Self::Put => "PUT",
        }
    }
}

/// One request: everything the server needs, nothing else.
pub(crate) struct Request {
    method: Method,
    url: String,
    headers: Vec<(&'static str, String)>,
    body: Option<Vec<u8>>,
}

impl Request {
    pub(crate) fn new(method: Method, url: impl Into<String>) -> Self {
        Self {
            method,
            url: url.into(),
            headers: Vec::new(),
            body: None,
        }
    }

    pub(crate) fn header(mut self, name: &'static str, value: impl Into<String>) -> Self {
        self.headers.push((name, value.into()));
        self
    }

    /// A JSON body (sets `Content-Type`).
    pub(crate) fn json(self, body: &serde_json::Value) -> Self {
        let mut req = self.header("Content-Type", "application/json");
        req.body = Some(serde_json::to_vec(body).unwrap_or_default());
        req
    }

    /// A raw body; the caller sets its `Content-Type`.
    // Used by the media, voice and streaming features; a build of one
    // workspace product leaves them out.
    #[allow(dead_code)]
    pub(crate) fn bytes(mut self, body: &[u8]) -> Self {
        self.body = Some(body.to_vec());
        self
    }
}

/// A response: its status, its headers, and its body to read once.
pub(crate) struct Response {
    pub(crate) status: u16,
    // Used by the media, voice and streaming features; a build of one
    // workspace product leaves them out.
    #[allow(dead_code)]
    headers: Vec<(String, String)>,
    body: Box<dyn Read + Send>,
}

// Used by the media, voice and streaming features; a build of one workspace
// product leaves `header` and `into_reader` out.
#[allow(dead_code)]
impl Response {
    /// A header's value, by case-insensitive name.
    pub(crate) fn header(&self, name: &str) -> Option<&str> {
        self.headers
            .iter()
            .find(|(n, _)| n.eq_ignore_ascii_case(name))
            .map(|(_, v)| v.as_str())
    }

    /// The body as JSON; `Null` when it is empty or not JSON.
    pub(crate) fn json_value(self) -> serde_json::Value {
        self.read_json().unwrap_or(serde_json::Value::Null)
    }

    /// The body as `T`.
    pub(crate) fn read_json<T: serde::de::DeserializeOwned>(self) -> Result<T, ()> {
        let bytes = self.bytes(16 * 1024 * 1024)?;
        serde_json::from_slice(&bytes).map_err(|_| ())
    }

    /// The whole body, up to `limit` bytes.
    pub(crate) fn bytes(mut self, limit: u64) -> Result<Vec<u8>, ()> {
        let mut out = Vec::new();
        (&mut self.body)
            .take(limit)
            .read_to_end(&mut out)
            .map_err(|_| ())?;
        Ok(out)
    }

    /// Reads and drops the body, so the connection can be reused.
    pub(crate) fn discard(self) {
        let _ = self.bytes(16 * 1024 * 1024);
    }

    /// The body as a reader, for a stream read as it arrives.
    pub(crate) fn into_reader(self) -> Box<dyn Read + Send> {
        self.body
    }
}

/// The client: one for ordinary calls, and one with the long timeout a
/// streamed Mira turn needs.
pub(crate) struct Client {
    #[cfg(not(target_arch = "wasm32"))]
    agent: ureq::Agent,
    #[cfg(target_arch = "wasm32")]
    own_endpoint: bool,
    timeout: Duration,
}

impl Client {
    pub(crate) fn new(timeout: Duration) -> Self {
        Self {
            #[cfg(not(target_arch = "wasm32"))]
            agent: ureq::Agent::config_builder()
                .timeout_global(Some(timeout))
                .http_status_as_error(false)
                .user_agent(concat!("dutiva-core/", env!("CARGO_PKG_VERSION")))
                .build()
                .into(),
            #[cfg(target_arch = "wasm32")]
            own_endpoint: false,
            timeout,
        }
    }

    /// Member-selected inference and speech endpoints must not redirect
    /// credentials or private request content to another address. Native
    /// ureq returns the original 3xx rather than following it. The browser
    /// uses synchronous XHR, which cannot disable redirects. Refuse own
    /// endpoint requests before constructing XHR until the redirect-safe
    /// asynchronous worker transport is integrated and verified.
    #[allow(dead_code)] // selected product builds can omit own providers
    pub(crate) fn new_own(timeout: Duration) -> Self {
        Self {
            #[cfg(not(target_arch = "wasm32"))]
            agent: ureq::Agent::config_builder()
                .timeout_global(Some(timeout))
                .http_status_as_error(false)
                .max_redirects(0)
                .user_agent(concat!("dutiva-core/", env!("CARGO_PKG_VERSION")))
                .build()
                .into(),
            #[cfg(target_arch = "wasm32")]
            own_endpoint: true,
            timeout,
        }
    }

    /// Sends `req`. `Err(())` is a transport failure (see the module docs).
    #[cfg(not(target_arch = "wasm32"))]
    pub(crate) fn send(&self, req: Request) -> Result<Response, ()> {
        let _ = self.timeout;
        let mut builder = ureq::http::Request::builder()
            .method(req.method.as_str())
            .uri(&req.url);
        for (name, value) in &req.headers {
            builder = builder.header(*name, value);
        }
        let resp = match req.body {
            Some(body) => self
                .agent
                .run(builder.body(body).map_err(|_| ())?)
                .map_err(|_| ())?,
            None => self
                .agent
                .run(builder.body(()).map_err(|_| ())?)
                .map_err(|_| ())?,
        };
        let status = resp.status().as_u16();
        let headers = resp
            .headers()
            .iter()
            .filter_map(|(n, v)| Some((n.as_str().to_owned(), v.to_str().ok()?.to_owned())))
            .collect();
        Ok(Response {
            status,
            headers,
            body: Box::new(resp.into_body().into_reader()),
        })
    }

    /// Sends `req` through the page's `XMLHttpRequest`, synchronously (a
    /// worker only). The body arrives whole, so a streamed reply is read
    /// once it is complete.
    #[cfg(target_arch = "wasm32")]
    #[allow(clippy::needless_pass_by_value)] // one signature on every target
    pub(crate) fn send(&self, req: Request) -> Result<Response, ()> {
        use wasm_bindgen::JsCast;
        if self.own_endpoint {
            // Never hand member credentials or private content to an
            // HTTP transport that cannot refuse redirects.
            return Err(());
        }
        let xhr = web_sys::XmlHttpRequest::new().map_err(|_| ())?;
        let method = req.method.as_str();
        xhr.open_with_async(method, &req.url, false)
            .map_err(|_| ())?;
        xhr.set_response_type(web_sys::XmlHttpRequestResponseType::Arraybuffer);
        // Whole milliseconds; a timeout is a transport failure.
        xhr.set_timeout(u32::try_from(self.timeout.as_millis()).unwrap_or(u32::MAX));
        for (name, value) in &req.headers {
            xhr.set_request_header(name, value).map_err(|_| ())?;
        }
        match &req.body {
            // A copy in the page's own memory: the core's memory is shared
            // between workers, and a browser refuses to send a view of
            // shared memory (it failed every request with a body).
            Some(body) => xhr
                .send_with_opt_buffer_source(Some(&js_sys::Uint8Array::from(body.as_slice())))
                .map_err(|_| ())?,
            None => xhr.send().map_err(|_| ())?,
        }
        let status = xhr.status().map_err(|_| ())?;
        if status == 0 {
            return Err(());
        }
        let headers = xhr
            .get_all_response_headers()
            .unwrap_or_default()
            .lines()
            .filter_map(|l| {
                let (n, v) = l.split_once(':')?;
                Some((n.trim().to_owned(), v.trim().to_owned()))
            })
            .collect();
        let body = xhr
            .response()
            .ok()
            .and_then(|r| r.dyn_into::<js_sys::ArrayBuffer>().ok())
            .map_or_default(|b| js_sys::Uint8Array::new(&b).to_vec());
        Ok(Response {
            status,
            headers,
            body: Box::new(std::io::Cursor::new(body)),
        })
    }
}

#[cfg(all(test, not(target_arch = "wasm32")))]
mod own_redirect_tests {
    use super::{Client, Method, Request};
    use std::io::{Read, Write};
    use std::net::TcpListener;
    use std::time::Duration;

    #[test]
    fn own_requests_return_redirect_without_contacting_target() {
        for (method, status) in [
            (Method::Get, 301),
            (Method::Get, 302),
            (Method::Get, 303),
            (Method::Get, 307),
            (Method::Get, 308),
            (Method::Post, 301),
            (Method::Post, 302),
            (Method::Post, 303),
            (Method::Post, 307),
            (Method::Post, 308),
        ] {
            let source = TcpListener::bind("127.0.0.1:0").unwrap();
            let target = TcpListener::bind("127.0.0.1:0").unwrap();
            let source_addr = source.local_addr().unwrap();
            let target_addr = target.local_addr().unwrap();
            target.set_nonblocking(true).unwrap();
            let server = std::thread::spawn(move || {
                let (mut stream, _) = source.accept().unwrap();
                stream
                    .set_read_timeout(Some(Duration::from_secs(2)))
                    .unwrap();
                let mut bytes = Vec::new();
                let mut buf = [0u8; 1024];
                let end = loop {
                    let n = stream.read(&mut buf).unwrap();
                    assert!(n > 0, "request ended before headers");
                    bytes.extend_from_slice(&buf[..n]);
                    if let Some(end) = bytes.windows(4).position(|w| w == b"\r\n\r\n") {
                        break end + 4;
                    }
                };
                let headers = String::from_utf8_lossy(&bytes[..end]).to_ascii_lowercase();
                assert!(headers.contains("authorization: bearer fixture-only"));
                let length = headers
                    .lines()
                    .find_map(|l| l.strip_prefix("content-length:"))
                    .and_then(|l| l.trim().parse::<usize>().ok())
                    .unwrap_or(0);
                while bytes.len() < end + length {
                    let n = stream.read(&mut buf).unwrap();
                    assert!(n > 0);
                    bytes.extend_from_slice(&buf[..n]);
                }
                if method == Method::Post {
                    assert!(String::from_utf8_lossy(&bytes[end..]).contains("synthetic"));
                }
                write!(stream, "HTTP/1.1 {status} Redirect\r\nLocation: http://{target_addr}/other\r\nContent-Length: 0\r\nConnection: close\r\n\r\n").unwrap();
            });
            let req = Request::new(method, format!("http://{source_addr}/original"))
                .header("Authorization", "Bearer fixture-only");
            let req = if method == Method::Post {
                req.json(&serde_json::json!({"input": "synthetic"}))
            } else {
                req
            };
            let response = Client::new_own(Duration::from_secs(3)).send(req);
            server.join().unwrap();
            assert_eq!(response.unwrap().status, status);
            assert!(
                matches!(target.accept(), Err(e) if e.kind() == std::io::ErrorKind::WouldBlock)
            );
        }
    }
}

#[cfg(all(test, target_arch = "wasm32"))]
mod own_transport_wasm_tests {
    use super::{Client, Method, Request};
    use std::time::Duration;
    use wasm_bindgen_test::{wasm_bindgen_test, wasm_bindgen_test_configure};

    wasm_bindgen_test_configure!(run_in_browser);

    #[wasm_bindgen_test]
    fn browser_own_endpoint_requests_are_refused_before_xhr() {
        for method in [Method::Get, Method::Post] {
            let req = Request::new(method, "http://127.0.0.1:9/redirect")
                .header("Authorization", "Bearer fixture-only");
            let req = if method == Method::Post {
                req.json(&serde_json::json!({"input": "synthetic"}))
            } else {
                req
            };
            assert!(Client::new_own(Duration::from_secs(1)).send(req).is_err());
        }
    }
}
