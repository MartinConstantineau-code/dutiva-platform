//! `dutiva-sqlcipher` — builds `SQLCipher` with the libtomcrypt crypto provider.
//!
//! `rusqlite` (feature `sqlcipher`, not bundled) asks the linker for a
//! library named `sqlcipher`. This crate's build script compiles one, as
//! `libsqlcipher.a`, from `sqlcipher-src`: the `SQLCipher` amalgamation plus
//! libtomcrypt for AES-256, HMAC, PBKDF2 and the Fortuna RNG. Nothing
//! links OpenSSL, so the same build works for Android, iOS, Linux and
//! macOS, cross-compiled from any host, and its file format is the one
//! `SQLCipher`'s WebAssembly build (`sqlite-wasm-rs`) reads and writes.
//!
//! Randomness: Fortuna is seeded from the operating system
//! (`/dev/urandom`, or `CryptGenRandom` on Windows). The clock-jitter
//! fallback is compiled out, so if the system source fails, opening a
//! database fails rather than using weak randomness.
//!
//! There is no Rust API: depending on this crate is what puts the library
//! on the link path.
