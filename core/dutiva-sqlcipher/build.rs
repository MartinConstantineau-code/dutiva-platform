//! Compiles `libsqlcipher.a`: `SQLCipher` (libtomcrypt provider) and
//! libtomcrypt, in one archive. See `src/lib.rs`.

use std::env;
use std::path::PathBuf;

fn main() {
    let src = sqlcipher_src::source_dir();
    let tomcrypt = src.join(sqlcipher_src::LIBTOMCRYPT_INCLUDE_DIR);
    let manifest = PathBuf::from(env::var("CARGO_MANIFEST_DIR").expect("cargo sets it"));
    let config = manifest.join("include").join("dutiva_ltc.h");
    let target = env::var("TARGET").expect("cargo sets it");
    let out = PathBuf::from(env::var("OUT_DIR").expect("cargo sets it"));

    println!("cargo:rerun-if-changed={}", config.display());
    println!("cargo:rerun-if-changed=build.rs");

    let base = || {
        let mut b = cc::Build::new();
        b.include(src)
            .include(&tomcrypt)
            .flag("-include")
            .flag(config.to_str().expect("utf-8 path"))
            .warnings(false)
            // Linked by rusqlite's `-lsqlcipher` at the final link, not here.
            .cargo_metadata(false);
        b
    };

    // libtomcrypt: each source its own unit, with its internals exposed.
    let ltc_objects = base()
        .define("LTC_SOURCE", None)
        .files(
            sqlcipher_src::LIBTOMCRYPT_SOURCES
                .iter()
                .map(|s| src.join(s)),
        )
        .compile_intermediates();

    // SQLCipher: the same SQLite options rusqlite's bundled-sqlcipher build
    // uses, with libtomcrypt as the crypto provider.
    let mut sqlite = base();
    sqlite
        .file(src.join(sqlcipher_src::SOURCE_FILE))
        .objects(&ltc_objects)
        .define("SQLITE_HAS_CODEC", None)
        .define("SQLCIPHER_CRYPTO_LIBTOMCRYPT", None)
        .define("SQLITE_EXTRA_INIT", "sqlcipher_extra_init")
        .define("SQLITE_EXTRA_SHUTDOWN", "sqlcipher_extra_shutdown")
        .define("SQLITE_CORE", None)
        .define("SQLITE_DEFAULT_FOREIGN_KEYS", "1")
        .define("SQLITE_ENABLE_API_ARMOR", None)
        .define("SQLITE_ENABLE_COLUMN_METADATA", None)
        .define("SQLITE_ENABLE_DBSTAT_VTAB", None)
        .define("SQLITE_ENABLE_FTS3", None)
        .define("SQLITE_ENABLE_FTS3_PARENTHESIS", None)
        .define("SQLITE_ENABLE_FTS5", None)
        .define("SQLITE_ENABLE_JSON1", None)
        .define("SQLITE_ENABLE_RTREE", None)
        .define("SQLITE_ENABLE_STAT4", None)
        .define("SQLITE_SOUNDEX", None)
        .define("SQLITE_THREADSAFE", "1")
        .define("SQLITE_USE_URI", None)
        .define("SQLITE_OMIT_LOAD_EXTENSION", None)
        .define("HAVE_USLEEP", "1")
        .define("HAVE_ISNAN", None)
        .define("HAVE_STDINT_H", "1")
        .define("_POSIX_THREAD_SAFE_FUNCTIONS", None);

    // SQLCipher needs temp files kept off plaintext disk: memory unless
    // asked (2); always memory on Android, where SQLite can't place them (3).
    if target.contains("android") {
        sqlite.define("SQLITE_TEMP_STORE", "3");
    } else {
        sqlite.define("SQLITE_TEMP_STORE", "2");
    }
    if !target.contains("windows") {
        sqlite.define("HAVE_LOCALTIME_R", None);
    }

    println!("cargo:rustc-link-search=native={}", out.display());
    // Apple static libraries otherwise name SQLCipher without carrying its
    // objects: the Flutter plugin links `libdutiva_bridge.a` alone.
    if target.contains("apple") {
        println!("cargo:rustc-link-lib=static:+bundle=sqlcipher");
    }
    if target.ends_with("windows-gnu") {
        // libtomcrypt's Windows random source (CryptGenRandom) lives in
        // advapi32, and GNU ld resolves left to right: rustc places any
        // `-ladvapi32` this crate asks for ahead of rusqlite's
        // `-lsqlcipher`, so it never satisfies the archive. Instead the
        // objects go in `libsqlcipher_objs.a` and `libsqlcipher.a` is a
        // linker script naming them, then advapi32, in that order. Windows
        // is not a product target; this keeps host tests linking there.
        sqlite.compile("sqlcipher_objs");
        std::fs::write(
            out.join("libsqlcipher.a"),
            "INPUT(-lsqlcipher_objs -ladvapi32)\n",
        )
        .expect("write the linker script");
    } else {
        sqlite.compile("sqlcipher");
        if target.contains("windows") {
            // MSVC: the linker searches every library, in any order.
            println!("cargo:rustc-link-lib=advapi32");
        }
    }
}
