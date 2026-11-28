Pod::Spec.new do |s|
  s.name             = 'dutiva_device_ai'
  s.version          = '0.0.1'
  s.summary          = 'A model on this device for an app\'s assistant (Apple Foundation Models).'
  s.description      = 'Thin wrapper over Apple Foundation Models for Dutiva\'s apps (ADR-0015).'
  s.homepage         = 'https://dutiva.ca'
  s.license          = { :type => 'Proprietary' }
  s.author           = { 'Dutiva' => 'https://dutiva.ca' }
  s.source           = { :path => '.' }
  s.source_files     = 'Classes/**/*'
  s.dependency 'Flutter'
  s.platform         = :ios, '13.0'
  # Foundation Models is weak-linked: the code checks for iOS 26 itself.
  s.weak_frameworks  = 'FoundationModels'
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES' }
  # Swift 5 language mode: the platform channel's non-Sendable closures predate
  # Swift 6's complete concurrency checking.
  s.swift_version    = '5.0'
end
