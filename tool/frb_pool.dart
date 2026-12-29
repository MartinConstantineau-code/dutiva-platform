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

const _paths = [
  'packages/dutiva_bridge/rust/src/frb_generated.rs',
  'packages/dutiva_bridge/rust/src/frb_generated_library.rs',
  'packages/dutiva_bridge/rust/src/frb_generated_careers.rs',
  'packages/dutiva_bridge/rust/src/frb_generated_hr.rs',
  'packages/dutiva_bridge/rust/src/frb_generated_invest.rs',
  'packages/dutiva_bridge/rust/src/frb_generated_ops.rs',
  'packages/dutiva_bridge/rust/src/frb_generated_press.rs',
  'packages/dutiva_bridge/rust/src/frb_generated_sentinel.rs',
  'packages/dutiva_bridge/rust/src/frb_generated_wellness.rs',
  'packages/dutiva_bridge/rust/src/frb_generated_economie.rs',
];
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
        flutter_rust_bridge::for_generated::SimpleThreadPool::new(Some($_start), None, Some(crate::web_transport::own_transport_preamble()), None)
            .expect("fail to create WorkerPool");
}

#[cfg(target_family = "wasm")]
flutter_rust_bridge::for_generated::lazy_static! {
    pub static ref FLUTTER_RUST_BRIDGE_HANDLER: flutter_rust_bridge::DefaultHandler<&'static std::thread::LocalKey<flutter_rust_bridge::for_generated::SimpleThreadPool>>
        = flutter_rust_bridge::DefaultHandler::new_simple(&THREAD_POOL);
}
''';

void _patchOwnCancellation(String product, bool check) {
  final path = 'packages/dutiva_bridge/lib/src/rust_${product}/frb_generated.dart';
  final file = File(path);
  if (!file.existsSync()) return;
  var source = file.readAsStringSync();
  const importLine = "import '../own_transport_cancel.dart';\n";
  final productType = product[0].toUpperCase() + product.substring(1);
  final specs = <(String, String)>[
    ('AssistantEvent', 'AssistantOwnSend'),
    if (product == 'wellness') ...[
      ('MiraEvent', 'MiraRetryUnsent'),
      ('MiraEvent', 'MiraSend'),
      ('MiraEvent', 'MiraSendWithPhotos'),
      ('Uint8List', 'SynthesizeWithPermitStream'),
    ],
  ];
  var changed = false;
  for (final (eventType, method) in specs) {
    final marker =
        '  @override\n  Stream<$eventType> crateApi${productType}${productType}Core$method';
    final start = source.indexOf(marker);
    if (start < 0) {
      stderr.writeln('frb_pool: $method stream was not found in $path');
      exit(1);
    }
    final end = source.indexOf('\n  TaskConstMeta get', start);
    if (end < 0) {
      stderr.writeln('frb_pool: $method stream end was not found in $path');
      exit(1);
    }
    final body = source.substring(start, end);
    final hasToken = body.contains('cancelToken ??= nextOwnTransportCancelToken();');
    final hasWrapper = body.contains(
      'return withOwnTransportCancellation(sink.stream, cancelToken);',
    );
    if (hasToken && hasWrapper) {
      continue;
    }
    if (check) {
      stderr.writeln(
        'frb_pool: $path lacks own-transport stream cancellation; run dart run tool/frb_pool.dart',
      );
      exit(1);
    }
    final returned = body.indexOf('return sink.stream;');
    if (returned < 0) {
      stderr.writeln('frb_pool: $method stream return was not found in $path');
      exit(1);
    }
    final sinkCreation = body.indexOf('    final sink =');
    if (sinkCreation < 0) {
      stderr.writeln('frb_pool: $method stream sink creation was not found in $path');
      exit(1);
    }
    var patched = body.replaceFirst(
      '    final sink =',
      '    cancelToken ??= nextOwnTransportCancelToken();\n    final sink =',
    );
    patched = patched.replaceFirst(
      'return sink.stream;',
      'return withOwnTransportCancellation(sink.stream, cancelToken);',
    );
    source = source.substring(0, start) + patched + source.substring(end);
    changed = true;
  }
  if (!source.contains(importLine)) {
    if (check) {
      stderr.writeln(
        'frb_pool: $path lacks the own-transport cancellation import; run dart run tool/frb_pool.dart',
      );
      exit(1);
    }
    source = source.replaceFirst(
      "import 'dart:convert';\n",
      "import 'dart:convert';\n\n$importLine",
    );
    changed = true;
  }
  if (changed) {
    file.writeAsStringSync(source);
    stdout.writeln('frb_pool: own-transport stream cancellation is in place for $product');
  }
}

void main(List<String> args) {
  final check = args.contains('--check');
  var missing = false;
  var wrote = false;
  for (final path in _paths) {
    final file = File(path);
    if (!file.existsSync()) continue;
    final source = file.readAsStringSync();
    const stalePool = 'SimpleThreadPool::new(Some($_start), None, None, None)';
    const currentPool =
        'SimpleThreadPool::new(Some($_start), None, Some(crate::web_transport::own_transport_preamble()), None)';
    if (source.contains(_mark)) {
      if (source.contains(currentPool)) continue;
      if (!source.contains(stalePool)) {
        stderr.writeln('frb_pool: $path has an unrecognized custom handler');
        missing = true;
        continue;
      }
      if (check) {
        stderr.writeln(
          'frb_pool: $path has a stale custom handler; run dart run tool/frb_pool.dart',
        );
        missing = true;
        continue;
      }
      file.writeAsStringSync(source.replaceAll(stalePool, currentPool));
      wrote = true;
      continue;
    }
    if (!source.contains(_stock)) {
      stderr.writeln('frb_pool: frb\'s handler line was not found in $path');
      missing = true;
      continue;
    }
    if (check) {
      stderr.writeln('frb_pool: $path has frb\'s stock handler; run dart run tool/frb_pool.dart');
      missing = true;
      continue;
    }
    file.writeAsStringSync(source.replaceFirst(_stock, _handler));
    wrote = true;
  }
  _patchOwnCancellation('invest', check);
  _patchOwnCancellation('wellness', check);
  if (missing) exit(1);
  stdout.writeln(
    wrote ? 'frb_pool: the web pool starts with $_start workers' : 'frb_pool: in place',
  );
}
