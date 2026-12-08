//! Browser transport startup for the pool workers. The core blocks its
//! caller while shared-memory transport completes, so a browser cannot
//! create a nested worker in that same blocked task; the pool starts one
//! before the core's Wasm begins instead (ADR-0008, round 12's contract).

#[cfg(target_family = "wasm")]
pub(crate) fn own_transport_preamble() -> String {
    let source = dutiva_core::OWN_TRANSPORT_WORKER_JS
        .replace('\\', "\\\\")
        .replace('`', "\\`")
        .replace("${", "\\${");
    format!(
        r#"try {{
    if (!globalThis.__dutivaOwnTransportWorker) {{
        const source = `{source}`;
        const script = URL.createObjectURL(new Blob([source], {{type: 'text/javascript'}}));
        const worker = new Worker(script);
        globalThis.__dutivaOwnTransportWorker = worker;
        globalThis.__dutivaOwnTransportScript = script;
        globalThis.__dutivaOwnTransportReady = false;
        worker.onmessage = (event) => {{
            if (event.data === 'ready') globalThis.__dutivaOwnTransportReady = true;
        }};
    }}
}} catch (_) {{}}
"#,
        source = source
    )
}
