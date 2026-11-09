#
# Builds the Rust crate (../rust) with cargokit as a static library and
# links it into the iOS app.
#
Pod::Spec.new do |s|
  s.name             = 'dutiva_bridge'
  s.version          = '0.1.0'
  s.summary          = 'The Flutter binding over dutiva-core.'
  s.description      = 'flutter_rust_bridge adapter exposing dutiva-core to the Dutiva Flutter apps.'
  s.homepage         = 'https://dutiva.ca'
  s.license          = { :file => '../LICENSE' }
  s.author           = { 'Dutiva' => 'dev@dutiva.ca' }

  s.source           = { :path => '.' }
  s.source_files     = 'Classes/**/*'
  s.dependency 'Flutter'
  s.platform         = :ios, '15.0'
  s.swift_version    = '5.0'

  s.script_phase = {
    :name => 'Build Rust library',
    # First argument: path to the Rust crate, relative to this podspec.
    :script => 'sh "$PODS_TARGET_SRCROOT/../cargokit/build_pod.sh" ../rust dutiva_bridge',
    :execution_position => :before_compile,
    :input_files => ['${BUILT_PRODUCTS_DIR}/cargokit_phony'],
    # Never produced: forces the phase to run every build; cargo decides what to rebuild.
    :output_files => ["${BUILT_PRODUCTS_DIR}/libdutiva_bridge.a"],
  }
  s.pod_target_xcconfig = {
    'DEFINES_MODULE' => 'YES',
    # Flutter.framework does not contain an i386 slice.
    'EXCLUDED_ARCHS[sdk=iphonesimulator*]' => 'i386',
    'OTHER_LDFLAGS' => '-force_load ${BUILT_PRODUCTS_DIR}/libdutiva_bridge.a',
  }
end
