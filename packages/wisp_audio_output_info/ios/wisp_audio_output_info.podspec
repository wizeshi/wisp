Pod::Spec.new do |s|
  s.name             = 'wisp_audio_output_info'
  s.version          = '0.0.1'
  s.summary          = 'Audio output device information plugin for iOS.'
  s.description      = <<-DESC
Reports active AVAudioSession output routes and streams route changes to Dart.
                       DESC
  s.homepage         = 'https://github.com/wizeshi/wisp'
  s.license          = { :type => 'GPL-3.0' }
  s.author           = { 'wizeshi' => 'dev@wizeshi.dev' }

  s.source           = { :path => '.' }
  s.source_files = 'wisp_audio_output_info/Sources/wisp_audio_output_info/**/*'
  s.dependency 'Flutter'
  s.frameworks = 'AVFoundation'
  s.platform = :ios, '15.0'

  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES', 'EXCLUDED_ARCHS[sdk=iphonesimulator*]' => 'i386' }
  s.swift_version = '5.0'
end
