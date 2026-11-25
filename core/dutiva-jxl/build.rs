//! Builds libjxl's static libraries from the source `tool/fetch_libjxl.sh`
//! fetched, then the C shim over its encoder.

use std::env;
use std::path::{Path, PathBuf};

fn main() {
    let manifest = PathBuf::from(env::var("CARGO_MANIFEST_DIR").expect("manifest dir"));
    println!("cargo:rerun-if-env-changed=DUTIVA_LIBJXL_DIR");
    println!("cargo:rerun-if-changed=src/shim.c");
    let source = env::var_os("DUTIVA_LIBJXL_DIR")
        .map_or_else(|| manifest.join("../../third_party/libjxl"), PathBuf::from);
    assert!(
        source.join("CMakeLists.txt").is_file()
            && source.join("third_party/highway/CMakeLists.txt").is_file(),
        "libjxl's source is not at {}: run tool/fetch_libjxl.sh",
        source.display()
    );

    let mut config = cmake::Config::new(&source);
    for (k, v) in [
        ("BUILD_SHARED_LIBS", "OFF"),
        ("BUILD_TESTING", "OFF"),
        ("JPEGXL_STATIC", "OFF"),
        ("JPEGXL_ENABLE_TOOLS", "OFF"),
        ("JPEGXL_ENABLE_JPEGLI", "OFF"),
        ("JPEGXL_ENABLE_DOXYGEN", "OFF"),
        ("JPEGXL_ENABLE_MANPAGES", "OFF"),
        ("JPEGXL_ENABLE_BENCHMARK", "OFF"),
        ("JPEGXL_ENABLE_EXAMPLES", "OFF"),
        ("JPEGXL_ENABLE_JNI", "OFF"),
        ("JPEGXL_ENABLE_SJPEG", "OFF"),
        ("JPEGXL_ENABLE_OPENEXR", "OFF"),
        ("JPEGXL_ENABLE_PLUGINS", "OFF"),
        ("JPEGXL_ENABLE_VIEWERS", "OFF"),
        ("JPEGXL_ENABLE_DEVTOOLS", "OFF"),
        ("JPEGXL_ENABLE_FUZZERS", "OFF"),
        ("JPEGXL_ENABLE_SKCMS", "ON"),
        ("JPEGXL_ENABLE_TRANSCODE_JPEG", "ON"),
        ("JPEGXL_ENABLE_BOXES", "ON"),
        ("JPEGXL_BUNDLE_LIBPNG", "OFF"),
        ("JPEGXL_FORCE_SYSTEM_BROTLI", "OFF"),
        ("JPEGXL_FORCE_SYSTEM_HWY", "OFF"),
        ("JPEGXL_FORCE_SYSTEM_LCMS2", "OFF"),
        ("JPEGXL_WARNINGS_AS_ERRORS", "OFF"),
        ("HWY_ENABLE_TESTS", "OFF"),
        ("HWY_ENABLE_EXAMPLES", "OFF"),
        ("HWY_ENABLE_CONTRIB", "OFF"),
        ("BROTLI_DISABLE_TESTS", "ON"),
        ("CMAKE_INSTALL_LIBDIR", "lib"),
    ] {
        config.define(k, v);
    }
    if let Ok(p) = std::thread::available_parallelism() {
        config.env("CMAKE_BUILD_PARALLEL_LEVEL", p.to_string());
    }
    // libjxl is always built optimized: an unoptimized encoder takes
    // minutes on a photo, even in a debug build of the app.
    config.profile("Release");
    let out = config.build();

    cc::Build::new()
        .file("src/shim.c")
        .include(out.join("include"))
        .define("JXL_STATIC_DEFINE", None)
        .define("JXL_CMS_STATIC_DEFINE", None)
        .compile("dutiva_jxl_shim");

    link_libraries(&out.join("lib"));
}

/// Links libjxl and what it was built with, in the order a linker needs:
/// each library before those it uses.
fn link_libraries(lib: &Path) {
    println!("cargo:rustc-link-search=native={}", lib.display());
    for name in [
        "jxl",
        "jxl_cms",
        "hwy",
        "brotlienc",
        "brotlidec",
        "brotlicommon",
    ] {
        println!("cargo:rustc-link-lib=static={name}");
    }
    // skcms is built into jxl_cms in some libjxl versions and on its own
    // in others.
    if lib.join("libskcms.a").is_file() || lib.join("skcms.lib").is_file() {
        println!("cargo:rustc-link-lib=static=skcms");
    }
    let os = env::var("CARGO_CFG_TARGET_OS").unwrap_or_default();
    let target_env = env::var("CARGO_CFG_TARGET_ENV").unwrap_or_default();
    match (os.as_str(), target_env.as_str()) {
        ("android", _) => println!("cargo:rustc-link-lib=c++_static"),
        ("macos" | "ios" | "freebsd", _) => println!("cargo:rustc-link-lib=c++"),
        ("windows", "msvc") => {}
        _ => println!("cargo:rustc-link-lib=stdc++"),
    }
}
