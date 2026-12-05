# Dutiva Invest for Wear OS

A native Kotlin client with Compose for Wear OS over Invest's Rust product
core, through UniFFI. For now it opens the core's preview book; the app
compiles `bindings/uniffi/kotlin-invest`, not the all-products check
binding.

```bash
cargo build -p dutiva-uniffi                                   # from the repo root
DUTIVA_LIB_DIR=../../target/debug ./gradlew :core-check:test   # Kotlin bindings on the JVM
./gradlew :app:assembleDebug                                   # the APK (Android SDK + cargo-ndk)
```

- `:core-check` runs on any JDK machine.
- `:app` is included only when an Android SDK is found (`ANDROID_HOME`
  or `local.properties`).

See the wiki: [Wear OS](../../docs/wiki/Wear-OS.md).
