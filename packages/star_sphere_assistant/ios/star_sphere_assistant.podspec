Pod::Spec.new do |s|
  s.name             = 'star_sphere_assistant'
  s.version          = '0.1.0'
  s.summary          = 'Native incoming calls (PushKit + CallKit) for Star Sphere SDK hosts.'
  s.homepage         = 'https://example.invalid/nexa'
  s.license          = { :type => 'Proprietary' }
  s.author           = { 'NEXA' => 'dev@example.invalid' }
  s.source           = { :path => '.' }
  s.source_files     = 'star_sphere_assistant/Sources/star_sphere_assistant/**/*.swift'
  s.dependency 'Flutter'
  s.frameworks       = 'CallKit', 'PushKit', 'AVFoundation'
  s.platform         = :ios, '13.0'
  s.swift_version    = '5.9'
end
