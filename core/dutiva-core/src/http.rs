//! The core's one HTTP client, so [`crate::supabase`] speaks to the server
//! the same way on every platform (ADR-0008). On a device it is `ureq`; in
//! the browser (`wasm32`) ordinary product calls use the page's synchronous
//! `XMLHttpRequest` off the main thread, while streamed product calls and
//! member-selected inference and speech endpoints use an isolated
//! asynchronous Fetch worker that refuses redirects before they can be
//! followed.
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
    #[cfg(feature = "shelf")]
    Put,
}

impl Method {
    pub(crate) fn as_str(self) -> &'static str {
        match self {
            Self::Get => "GET",
            Self::Post => "POST",
            Self::Patch => "PATCH",
            Self::Delete => "DELETE",
            #[cfg(feature = "shelf")]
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
    body: Box<dyn Read>,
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
        let probe = limit.checked_add(1).ok_or(())?;
        (&mut self.body)
            .take(probe)
            .read_to_end(&mut out)
            .map_err(|_| ())?;
        if out.len() as u64 > limit {
            return Err(());
        }
        Ok(out)
    }

    /// Reads and drops the body, so the connection can be reused.
    pub(crate) fn discard(self) {
        let _ = self.bytes(16 * 1024 * 1024);
    }

    /// The body as a reader, for a stream read as it arrives.
    pub(crate) fn into_reader(self) -> Box<dyn Read> {
        self.body
    }
}

// Member endpoints ordinarily stay small. Library's S3 client widens its
// own client because a compressed record for a worst-case 16 GiB import is
// inherently past 16 MiB: its content-defined chunks can be as small as
// 16 KiB, and the chunk ids alone are 32 MiB of entropy at that extreme.
const DEFAULT_OWN_REQUEST_BYTES: u32 = 16 * 1024 * 1024;
const DEFAULT_OWN_RESPONSE_BYTES: u32 = 16 * 1024 * 1024;
#[allow(dead_code)] // Library composes this only with `shelf_own`
pub(crate) const MAX_OWN_ENDPOINT_BYTES: u32 = 64 * 1024 * 1024;
#[cfg(target_arch = "wasm32")]
const MAX_OWN_HEADER_BYTES: u32 = 32 * 1024;

/// The redirect-safe browser transport for member-selected endpoints. It
/// runs Fetch in its own worker, never follows a redirect, never sends the
/// browser's cookies, and answers through shared memory so the synchronous
/// core seam can wait off the page's main thread.
#[cfg(target_arch = "wasm32")]
use crate::OWN_TRANSPORT_WORKER_JS as OWN_TRANSPORT_WORKER;

#[cfg(target_arch = "wasm32")]
struct OwnTransportWorker {
    worker: web_sys::Worker,
    script: String,
    ready: std::rc::Rc<std::cell::Cell<bool>>,
    // Kept so the browser callback stays alive for the worker's lifetime.
    #[allow(dead_code)]
    ready_callback: Option<wasm_bindgen::closure::Closure<dyn FnMut(web_sys::MessageEvent)>>,
    pool_started: bool,
}

#[cfg(target_arch = "wasm32")]
impl Drop for OwnTransportWorker {
    fn drop(&mut self) {
        self.worker.terminate();
        let _ = web_sys::Url::revoke_object_url(&self.script);
    }
}

#[cfg(target_arch = "wasm32")]
thread_local! {
    static OWN_TRANSPORT_CANCEL_TOKEN: std::cell::RefCell<Option<String>> =
        const { std::cell::RefCell::new(None) };
}

/// Restores the previous browser cancellation token when the streaming call
/// ends. Binding-only transport state; no product rule uses it.
#[allow(dead_code)] // selected product builds can omit streaming member endpoints
pub struct OwnTransportCancelGuard {
    #[cfg(target_arch = "wasm32")]
    previous: Option<String>,
}

/// Scopes one browser worker-transport cancellation token to the current
/// synchronous streaming call. Native transports do not use the token.
#[allow(dead_code)] // selected product builds can omit streaming member endpoints
#[doc(hidden)]
#[must_use]
pub fn own_transport_cancel_guard(token: Option<String>) -> OwnTransportCancelGuard {
    #[cfg(target_arch = "wasm32")]
    {
        let previous = OWN_TRANSPORT_CANCEL_TOKEN.with(|slot| slot.replace(token));
        OwnTransportCancelGuard { previous }
    }
    #[cfg(not(target_arch = "wasm32"))]
    {
        drop(token);
        OwnTransportCancelGuard {}
    }
}

#[cfg(target_arch = "wasm32")]
impl Drop for OwnTransportCancelGuard {
    fn drop(&mut self) {
        OWN_TRANSPORT_CANCEL_TOKEN.with(|slot| {
            slot.replace(self.previous.take());
        });
    }
}

#[cfg(target_arch = "wasm32")]
thread_local! {
    static OWN_TRANSPORT: std::cell::RefCell<Option<OwnTransportWorker>> = const { std::cell::RefCell::new(None) };
    static NEXT_OWN_REQUEST_ID: std::cell::Cell<u32> = const { std::cell::Cell::new(1) };
}

#[cfg(target_arch = "wasm32")]
fn global_property(key: &str) -> Option<wasm_bindgen::JsValue> {
    js_sys::Reflect::get(&js_sys::global(), &wasm_bindgen::JsValue::from_str(key)).ok()
}

#[cfg(target_arch = "wasm32")]
fn prestarted_ready() -> bool {
    global_property("__dutivaOwnTransportReady")
        .and_then(|value| value.as_bool())
        .unwrap_or(false)
}

#[cfg(target_arch = "wasm32")]
fn transport_ready(transport: &OwnTransportWorker) -> bool {
    transport.ready.get() || (transport.pool_started && prestarted_ready())
}

/// Starts this core worker's Fetch transport worker. A browser cannot
/// start a nested worker after the core worker blocks on shared memory, so
/// the worker is started while the core is still free to run event-loop
/// tasks and is then kept for later requests.
#[cfg(target_arch = "wasm32")]
pub(crate) fn warm_own_transport() -> bool {
    use wasm_bindgen::{JsCast, JsValue};

    OWN_TRANSPORT.with(|slot| {
        if slot.borrow().is_some() {
            return true;
        }
        if let (Some(worker), Some(script)) = (
            global_property("__dutivaOwnTransportWorker")
                .and_then(|value| value.dyn_into::<web_sys::Worker>().ok()),
            global_property("__dutivaOwnTransportScript").and_then(|value| value.as_string()),
        ) {
            *slot.borrow_mut() = Some(OwnTransportWorker {
                worker,
                script,
                ready: std::rc::Rc::new(std::cell::Cell::new(prestarted_ready())),
                ready_callback: None,
                pool_started: true,
            });
            return true;
        }
        let parts = js_sys::Array::new();
        parts.push(&JsValue::from_str(OWN_TRANSPORT_WORKER));
        let blob_options = web_sys::BlobPropertyBag::new();
        blob_options.set_type("text/javascript");
        let Some(blob) =
            web_sys::Blob::new_with_str_sequence_and_options(&parts, &blob_options).ok()
        else {
            return false;
        };
        let Some(script) = web_sys::Url::create_object_url_with_blob(&blob).ok() else {
            return false;
        };
        let Some(worker) = web_sys::Worker::new(&script).ok() else {
            let _ = web_sys::Url::revoke_object_url(&script);
            return false;
        };
        let ready = std::rc::Rc::new(std::cell::Cell::new(false));
        let ready_in_worker = ready.clone();
        let ready_callback =
            wasm_bindgen::closure::Closure::<dyn FnMut(web_sys::MessageEvent)>::new(
                move |event: web_sys::MessageEvent| {
                    if event.data().as_string().as_deref() == Some("ready") {
                        ready_in_worker.set(true);
                    }
                },
            );
        worker.set_onmessage(Some(ready_callback.as_ref().unchecked_ref()));
        *slot.borrow_mut() = Some(OwnTransportWorker {
            worker,
            script,
            ready,
            ready_callback: Some(ready_callback),
            pool_started: false,
        });
        true
    })
}

#[cfg(target_arch = "wasm32")]
fn reset_own_transport() {
    use wasm_bindgen::JsValue;

    let pool_started = OWN_TRANSPORT.with(|slot| {
        let transport = slot.borrow_mut().take();
        let pool_started = transport.as_ref().is_some_and(|worker| worker.pool_started);
        drop(transport);
        pool_started
    });
    if pool_started {
        for key in [
            "__dutivaOwnTransportWorker",
            "__dutivaOwnTransportScript",
            "__dutivaOwnTransportReady",
        ] {
            let _ = js_sys::Reflect::delete_property(&js_sys::global(), &JsValue::from_str(key));
        }
    }
}

/// The browser body stream for one credential-bearing endpoint response. It
/// receives pieces through bounded shared memory while the Fetch worker is
/// still downloading; dropping it before the end asks that worker to abort
/// the request without replacing the prestarted transport worker.
#[cfg(target_arch = "wasm32")]
struct OwnBodyReader {
    control: js_sys::Int32Array,
    out: js_sys::Uint8Array,
    worker: web_sys::Worker,
    request_id: u32,
    position: u32,
    progress: i32,
    deadline: f64,
    finished: bool,
}

#[cfg(target_arch = "wasm32")]
impl OwnBodyReader {
    fn timeout_error(&mut self) -> std::io::Error {
        self.finished = true;
        reset_own_transport();
        std::io::Error::new(std::io::ErrorKind::TimedOut, "own endpoint timed out")
    }
}

#[cfg(target_arch = "wasm32")]
impl Read for OwnBodyReader {
    fn read(&mut self, buf: &mut [u8]) -> std::io::Result<usize> {
        use std::io::{Error, ErrorKind};

        if buf.is_empty() {
            return Ok(0);
        }
        loop {
            let written = js_sys::Atomics::load(&self.control, 2)
                .map_err(|_| Error::new(ErrorKind::InvalidData, "bad transport length"))?;
            if written < 0 {
                return Err(Error::new(ErrorKind::InvalidData, "bad transport length"));
            }
            let written = u32::try_from(written)
                .map_err(|_| Error::new(ErrorKind::InvalidData, "bad transport length"))?;
            if written > self.position {
                let n = (written - self.position).min(u32::try_from(buf.len()).unwrap_or(u32::MAX));
                let start = MAX_OWN_HEADER_BYTES + self.position;
                self.out.subarray(start, start + n).copy_to(
                    &mut buf[..usize::try_from(n)
                        .map_err(|_| Error::new(ErrorKind::InvalidData, "bad transport length"))?],
                );
                self.position += n;
                let state = js_sys::Atomics::load(&self.control, 0).unwrap_or(-1);
                if state == 3 && self.position == written {
                    self.finished = true;
                }
                return usize::try_from(n)
                    .map_err(|_| Error::new(ErrorKind::InvalidData, "bad transport length"));
            }

            let state = js_sys::Atomics::load(&self.control, 0)
                .map_err(|_| Error::new(ErrorKind::InvalidData, "bad transport state"))?;
            let failed = js_sys::Atomics::load(&self.control, 4)
                .map_err(|_| Error::new(ErrorKind::InvalidData, "bad transport state"))?;
            if state == 3 {
                self.finished = true;
                if failed == 0 {
                    return Ok(0);
                }
                return Err(Error::new(ErrorKind::Interrupted, "own endpoint failed"));
            }

            let now = js_sys::Date::now();
            if now >= self.deadline {
                return Err(self.timeout_error());
            }
            let current = js_sys::Atomics::load(&self.control, 8)
                .map_err(|_| Error::new(ErrorKind::InvalidData, "bad transport progress"))?;
            if current != self.progress {
                self.progress = current;
                continue;
            }
            let waited = js_sys::Atomics::wait_with_timeout(
                &self.control,
                8,
                self.progress,
                self.deadline - now,
            )
            .map_err(|_| Error::new(ErrorKind::InvalidData, "transport wait failed"))?
            .as_string()
            .unwrap_or_default();
            if waited == "timed-out" {
                return Err(self.timeout_error());
            }
            self.progress = js_sys::Atomics::load(&self.control, 8).unwrap_or(self.progress);
        }
    }
}

#[cfg(target_arch = "wasm32")]
impl Drop for OwnBodyReader {
    fn drop(&mut self) {
        if self.finished {
            return;
        }
        let message = js_sys::Object::new();
        if js_sys::Reflect::set(
            &message,
            &wasm_bindgen::JsValue::from_str("cancel"),
            &wasm_bindgen::JsValue::from_f64(f64::from(self.request_id)),
        )
        .is_ok()
        {
            let _ = self.worker.post_message(&message);
        }
    }
}

/// The client: one for ordinary calls, and one with the long timeout a
/// streamed Mira turn needs.
pub(crate) struct Client {
    #[cfg(not(target_arch = "wasm32"))]
    agent: ureq::Agent,
    own_endpoint: bool,
    own_request_bytes: u32,
    own_response_bytes: u32,
    timeout: Duration,
}

impl Client {
    #[allow(dead_code)] // selected product builds use only member-selected endpoints
    pub(crate) fn new(timeout: Duration) -> Self {
        Self {
            #[cfg(not(target_arch = "wasm32"))]
            agent: ureq::Agent::config_builder()
                .timeout_global(Some(timeout))
                .http_status_as_error(false)
                .max_redirects(0)
                .user_agent(concat!("dutiva-core/", env!("CARGO_PKG_VERSION")))
                .build()
                .into(),
            own_endpoint: false,
            own_request_bytes: DEFAULT_OWN_REQUEST_BYTES,
            own_response_bytes: DEFAULT_OWN_RESPONSE_BYTES,
            timeout,
        }
    }

    /// Credential-bearing product and member-selected endpoints must not
    /// redirect credentials or private request content to another address.
    /// Native ureq is configured to return the original 3xx rather than
    /// following it. The browser ordinary XHR follows redirects automatically
    /// and buffers the body, so these requests use the isolated asynchronous
    /// Fetch worker.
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
            own_endpoint: true,
            own_request_bytes: DEFAULT_OWN_REQUEST_BYTES,
            own_response_bytes: DEFAULT_OWN_RESPONSE_BYTES,
            timeout,
        }
    }

    /// This credential-bearing client's byte ceilings, for a caller whose
    /// protocol legitimately exceeds the ordinary ones. The browser worker
    /// still bounds every stream at `MAX_OWN_ENDPOINT_BYTES`.
    #[allow(dead_code)] // Library composes this only with `shelf_own`
    pub(crate) fn with_own_limits(mut self, request_bytes: u32, response_bytes: u32) -> Self {
        self.own_request_bytes = request_bytes.min(MAX_OWN_ENDPOINT_BYTES);
        self.own_response_bytes = response_bytes.min(MAX_OWN_ENDPOINT_BYTES);
        self
    }

    /// Sends `req`. `Err(())` is a transport failure (see the module docs).
    #[cfg(not(target_arch = "wasm32"))]
    pub(crate) fn send(&self, req: Request) -> Result<Response, ()> {
        let _ = self.timeout;
        if self.own_endpoint
            && req.body.as_ref().map_or(0, Vec::len) > self.own_request_bytes as usize
        {
            return Err(());
        }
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
        if self.own_endpoint && (300..400).contains(&status) {
            return Err(());
        }
        let headers = resp
            .headers()
            .iter()
            .filter_map(|(n, v)| Some((n.as_str().to_owned(), v.to_str().ok()?.to_owned())))
            .collect::<Vec<_>>();
        if self.own_endpoint
            && headers
                .iter()
                .map(|(name, value)| name.len() + value.len())
                .sum::<usize>()
                > 32 * 1024
        {
            return Err(());
        }
        Ok(Response {
            status,
            headers,
            body: Box::new(resp.into_body().into_reader()),
        })
    }

    /// Sends a credential-bearing streaming or member-selected endpoint
    /// request through the isolated Fetch worker. Redirects are refused by
    /// the worker before any redirected request can be made; cookies and
    /// browser credentials are never included. Headers answer the client
    /// first; the body keeps arriving through bounded shared memory, so a
    /// streamed reply is read and can be cancelled as it arrives.
    #[cfg(target_arch = "wasm32")]
    #[allow(clippy::needless_pass_by_value, clippy::too_many_lines)] // one signature on every target
    fn send_own_worker(&self, req: Request) -> Result<Response, ()> {
        use wasm_bindgen::JsValue;

        if req.body.as_ref().map_or(0, Vec::len) > self.own_request_bytes as usize {
            return Err(());
        }
        let worker = OWN_TRANSPORT.with(|slot| {
            if slot.borrow().is_none() && !warm_own_transport() {
                return None;
            }
            let borrow = slot.borrow();
            let transport = borrow.as_ref()?;
            transport_ready(transport).then(|| transport.worker.clone())
        });
        let Some(worker) = worker else {
            return Err(());
        };

        let control_buffer = js_sys::SharedArrayBuffer::new(12 * 4);
        let out_size = MAX_OWN_HEADER_BYTES + self.own_response_bytes;
        let out_buffer = js_sys::SharedArrayBuffer::new(out_size);
        let control = js_sys::Int32Array::new(&control_buffer);
        js_sys::Atomics::store(&control, 0, 0).map_err(|_| ())?;

        let headers = js_sys::Object::new();
        for (name, value) in &req.headers {
            js_sys::Reflect::set(
                &headers,
                &JsValue::from_str(&name.to_ascii_lowercase()),
                &JsValue::from_str(value),
            )
            .map_err(|_| ())?;
        }
        let message = js_sys::Object::new();
        let set = |key: &str, value: &JsValue| {
            js_sys::Reflect::set(&message, &JsValue::from_str(key), value).map_err(|_| ())
        };
        set("control", control_buffer.as_ref())?;
        set("out", out_buffer.as_ref())?;
        set("outSize", &JsValue::from_f64(f64::from(out_size)))?;
        set(
            "headerLimit",
            &JsValue::from_f64(f64::from(MAX_OWN_HEADER_BYTES)),
        )?;
        set(
            "requestLimit",
            &JsValue::from_f64(f64::from(self.own_request_bytes)),
        )?;
        set(
            "limit",
            &JsValue::from_f64(f64::from(self.own_response_bytes)),
        )?;
        let timeout_ms = u32::try_from(self.timeout.as_millis().min(180_000)).map_err(|_| ())?;
        set("timeout", &JsValue::from_f64(f64::from(timeout_ms)))?;
        let request_id = NEXT_OWN_REQUEST_ID.with(|next| {
            let id = next.get();
            next.set(id.wrapping_add(1));
            id
        });
        if request_id == 0 {
            return Err(());
        }
        set("requestId", &JsValue::from_f64(f64::from(request_id)))?;
        let kind = if req.url.ends_with("/chat/completions") {
            "chat"
        } else if req.url.ends_with("/audio/speech") {
            "speech"
        } else if req.url.ends_with("/audio/transcriptions") {
            "transcription"
        } else {
            "request"
        };
        set("kind", &JsValue::from_str(kind))?;
        if let Some(token) = OWN_TRANSPORT_CANCEL_TOKEN.with(|slot| slot.borrow().clone()) {
            set("cancelToken", &JsValue::from_str(&token))?;
        }
        set("url", &JsValue::from_str(&req.url))?;
        set("method", &JsValue::from_str(req.method.as_str()))?;
        set("headers", headers.as_ref())?;
        if let Some(body) = &req.body {
            set("body", js_sys::Uint8Array::from(body.as_slice()).as_ref())?;
        }
        if worker.post_message(&message).is_err() {
            reset_own_transport();
            return Err(());
        }

        let deadline = js_sys::Date::now() + f64::from(timeout_ms) + 1_000.0;
        let progress = loop {
            let current = js_sys::Atomics::load(&control, 8).map_err(|_| ())?;
            if current != 0 {
                break current;
            }
            let now = js_sys::Date::now();
            if now >= deadline {
                reset_own_transport();
                return Err(());
            }
            let waited = js_sys::Atomics::wait_with_timeout(&control, 8, 0, deadline - now)
                .map_err(|_| ())?
                .as_string()
                .unwrap_or_default();
            if waited == "timed-out" {
                reset_own_transport();
                return Err(());
            }
        };

        let state = js_sys::Atomics::load(&control, 0).map_err(|_| ())?;
        let status = js_sys::Atomics::load(&control, 1).map_err(|_| ())?;
        let body_written = js_sys::Atomics::load(&control, 2).map_err(|_| ())?;
        let headers_len = js_sys::Atomics::load(&control, 3).map_err(|_| ())?;
        let failed = js_sys::Atomics::load(&control, 4).map_err(|_| ())?;
        let receipt_low = js_sys::Atomics::load(&control, 6).map_err(|_| ())?;
        let receipt_high = js_sys::Atomics::load(&control, 7).map_err(|_| ())?;
        let expected_low = request_id.cast_signed();
        if receipt_low != expected_low || receipt_high != 0 {
            reset_own_transport();
            return Err(());
        }
        if failed != 0 {
            return Err(());
        }
        if !(0..=999).contains(&status)
            || (300..400).contains(&status)
            || body_written < 0
            || headers_len <= 0
            || body_written > self.own_response_bytes.cast_signed()
            || headers_len > MAX_OWN_HEADER_BYTES.cast_signed()
            || !matches!(state, 2 | 3)
        {
            reset_own_transport();
            return Err(());
        }
        let headers_len = usize::try_from(headers_len).map_err(|_| ())?;
        let out = js_sys::Uint8Array::new(&out_buffer);
        let mut header_bytes = vec![0; headers_len];
        out.subarray(0, u32::try_from(headers_len).map_err(|_| ())?)
            .copy_to(&mut header_bytes);
        let header_text = String::from_utf8(header_bytes).map_err(|_| ())?;
        let pairs: Vec<(String, String)> = serde_json::from_str(&header_text).map_err(|_| ())?;
        let body_written = u32::try_from(body_written).map_err(|_| ())?;
        Ok(Response {
            status: u16::try_from(status).map_err(|_| ())?,
            headers: pairs,
            body: Box::new(OwnBodyReader {
                control,
                out,
                worker,
                request_id,
                position: 0,
                progress,
                deadline,
                finished: state == 3 && body_written == 0,
            }),
        })
    }

    /// Sends `req` through the page's `XMLHttpRequest`, synchronously (a
    /// worker only). The body arrives whole, so a streamed reply is read
    /// once it is complete.
    #[cfg(target_arch = "wasm32")]
    #[allow(clippy::needless_pass_by_value)] // one signature on every target
    pub(crate) fn send(&self, req: Request) -> Result<Response, ()> {
        use wasm_bindgen::JsCast;
        // Every network use of a core worker warms its transport worker long
        // before member-selected endpoints need it; starting one in the same
        // task that blocks on shared memory can never complete in a browser.
        let _ = warm_own_transport();
        if self.own_endpoint {
            return self.send_own_worker(req);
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
    use super::{Client, DEFAULT_OWN_REQUEST_BYTES, Method, Request};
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
            assert!(response.is_err(), "{method:?} {status} was not refused");
            assert!(
                matches!(target.accept(), Err(e) if e.kind() == std::io::ErrorKind::WouldBlock)
            );
        }
    }

    #[test]
    fn ordinary_requests_do_not_follow_redirects() {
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
            // Read the request before closing with the response. Closing a
            // socket while request bytes remain unread can reset the
            // connection instead, making this regression flaky for a reason
            // unrelated to redirect handling.
            let mut bytes = Vec::new();
            let mut buf = [0u8; 1024];
            while !bytes.windows(4).any(|w| w == b"\r\n\r\n") {
                let n = stream.read(&mut buf).unwrap();
                assert!(n > 0, "request ended before headers");
                bytes.extend_from_slice(&buf[..n]);
            }
            write!(
                stream,
                "HTTP/1.1 303 Redirect\r\nLocation: http://{target_addr}/other\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
            )
            .unwrap();
        });
        let response = Client::new(Duration::from_secs(3))
            .send(Request::new(
                Method::Get,
                format!("http://{source_addr}/original"),
            ))
            .unwrap();
        server.join().unwrap();
        assert_eq!(response.status, 303);
        assert!(matches!(target.accept(), Err(e) if e.kind() == std::io::ErrorKind::WouldBlock));
    }

    #[test]
    fn own_byte_limits_are_per_client_and_ceiled() {
        let ordinary = Client::new_own(Duration::from_secs(1));
        assert_eq!(ordinary.own_request_bytes, 16 * 1024 * 1024);
        let wide = Client::new_own(Duration::from_secs(1))
            .with_own_limits(48 * 1024 * 1024, 128 * 1024 * 1024);
        assert_eq!(wide.own_request_bytes, 48 * 1024 * 1024);
        assert_eq!(wide.own_response_bytes, 64 * 1024 * 1024);
        assert_eq!(ordinary.own_request_bytes, 16 * 1024 * 1024);
    }

    #[test]
    fn own_oversized_request_is_refused_before_connecting() {
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        listener.set_nonblocking(true).unwrap();
        let body = vec![0; DEFAULT_OWN_REQUEST_BYTES as usize + 1];
        let req = Request::new(
            Method::Post,
            format!("http://{}/", listener.local_addr().unwrap()),
        )
        .bytes(&body);
        assert!(
            Client::new_own(Duration::from_millis(100))
                .send(req)
                .is_err()
        );
        assert!(matches!(listener.accept(), Err(e) if e.kind() == std::io::ErrorKind::WouldBlock));
    }

    #[test]
    fn own_oversized_response_headers_are_refused() {
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let address = listener.local_addr().unwrap();
        let server = std::thread::spawn(move || {
            let (mut stream, _) = listener.accept().unwrap();
            let mut buf = [0; 1024];
            let _ = stream.read(&mut buf);
            let filler = "x".repeat(33 * 1024);
            write!(
                stream,
                "HTTP/1.1 200 OK
X-Filler: {filler}
Content-Length: 0
Connection: close

"
            )
            .unwrap();
        });
        let req = Request::new(Method::Get, format!("http://{address}/"));
        assert!(Client::new_own(Duration::from_secs(2)).send(req).is_err());
        server.join().unwrap();
    }
}

#[cfg(all(test, target_arch = "wasm32"))]
mod own_transport_wasm_tests {
    use super::{Client, Method, Request};
    use std::time::Duration;
    use wasm_bindgen_test::{wasm_bindgen_test, wasm_bindgen_test_configure};

    wasm_bindgen_test_configure!(run_in_browser);

    #[wasm_bindgen_test]
    fn browser_own_endpoint_network_failure_is_an_error() {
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
