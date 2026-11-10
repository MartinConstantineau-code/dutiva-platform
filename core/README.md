# core

- `dutiva-core/`: the one Rust library behind every Dutiva app and
  device: encrypted store, money, the cash ledger, offline-first sync.
  No UI toolkit, platform SDK or binding generator. See
  [Core](../docs/wiki/Core.md) and [Sync](../docs/wiki/Sync.md).
- `dutiva-sqlcipher/`: build-only crate that compiles SQLCipher with
  libtomcrypt (no OpenSSL) for every target. See
  [Store and encryption](../docs/wiki/Store-and-Encryption.md).

```bash
cargo test -p dutiva-core --all-features   # on Linux
```
