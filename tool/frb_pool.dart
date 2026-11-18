// frb_pool: starts flutter_rust_bridge's web worker pool small (ADR-0008,
// speed). frb's generated handler starts one worker per CPU thread
// (`navigator.hardwareConcurrency`), each loading the glue and the core's
// Wasm before the first call; the pool already adds workers whenever all
// are busy. Starting two made the vault ready about 250 ms sooner, and
// steadier, in Chrome (the Wellness wiki page, Speed). Devices keep
// frb's own handler.
//
// codegen rewrites frb_generated.rs, so run this after it:
//
//   cd packages/dutiva_bridge && flutter_rust_bridge_codegen generate && cd ../.. \
//     && dart run tool/frb_pool.dart && cargo fmt --all
//   dart run tool/frb_pool.dart --check      # in the pre-commit gate

import 'dart:io';

const _path = 'packages/dutiva_bridge/rust/src/frb_generated.rs';
const _stock = 'flutter_rust_bridge::frb_generated_default_handler!();\n';
const _mark = '// frb_pool: the web worker pool starts small';

/// Workers started up front; more come when every one is busy.
const _start = 2;

const _handler =
    '''$_mark (tool/frb_pool.dart writes
// this after codegen; the pool grows when every worker is busy).
#[cfg(not(target_family = "wasm"))]
flutter_rust_bridge::for_generated::lazy_static! {
    pub static ref FLUTTER_RUST_BRIDGE_HANDLER: flutter_rust_bridge::DefaultHandler<flutter_rust_bridge::for_generated::SimpleThreadPool> = {
        assert_eq!(
            FLUTTER_RUST_BRIDGE_CODEGEN_VERSION,
            flutter_rust_bridge::for_generated::FLUTTER_RUST_BRIDGE_RUNTIME_VERSION,
            "Please ensure flutter_rust_bridge's codegen ({}) and runtime ({}) versions are the same",
            FLUTTER_RUST_BRIDGE_CODEGEN_VERSION,
            flutter_rust_bridge::for_generated::FLUTTER_RUST_BRIDGE_RUNTIME_VERSION,
        );
        flutter_rust_bridge::DefaultHandler::new_simple(Default::default())
    };
}

#[cfg(target_family = "wasm")]
thread_local! {
    pub static THREAD_POOL: flutter_rust_bridge::for_generated::SimpleThreadPool =
        flutter_rust_bridge::for_generated::SimpleThreadPool::new(Some($_start), None, None, None)
            .expect("fail to create WorkerPool");
}

#[cfg(target_family = "wasm")]
flutter_rust_bridge::for_generated::lazy_static! {
    pub static ref FLUTTER_RUST_BRIDGE_HANDLER: flutter_rust_bridge::DefaultHandler<&'static std::thread::LocalKey<flutter_rust_bridge::for_generated::SimpleThreadPool>>
        = flutter_rust_bridge::DefaultHandler::new_simple(&THREAD_POOL);
}
''';

void main(List<String> args) {
  final check = args.contains('--check');
  final file = File(_path);
  final source = file.readAsStringSync();
  if (source.contains(_mark)) {
    stdout.writeln('frb_pool: in place');
    return;
  }
  if (check) {
    stderr.writeln('frb_pool: $_path has frb\'s stock handler; run dart run tool/frb_pool.dart');
    exit(1);
  }
  if (!source.contains(_stock)) {
    stderr.writeln('frb_pool: frb\'s handler line was not found in $_path');
    exit(1);
  }
  file.writeAsStringSync(source.replaceFirst(_stock, _handler));
  stdout.writeln('frb_pool: the web pool starts with $_start workers');
}
