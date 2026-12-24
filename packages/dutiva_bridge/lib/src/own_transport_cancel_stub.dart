// Outside the browser, stream cancellation reaches Rust directly.

/// Cancels nothing; native transport already observes a closed stream.
void cancelOwnTransport(String token) {}
