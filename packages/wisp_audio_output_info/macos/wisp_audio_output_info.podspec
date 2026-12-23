Pod::Spec.new do |s|
  s.name             = 'wisp_audio_output_info'
  s.version          = '0.0.1'
  s.summary          = 'Audio output device information plugin for macOS.'
  s.description      = <<-DESC
Reports available and active CoreAudio output devices and streams changes to Dart.
                       DESC
  s.homepage         = 'https://github.com/wizeshi/wisp'
  s.license          = { :type => 'GPL-3.0' }
  s.author           = { 'wizeshi' => 'dev@wizeshi.dev' }

  s.source           = { :path => '.' }
  s.source_files = 'wisp_audio_output_info/Sources/wisp_audio_output_info/**/*'

  s.dependency 'FlutterMacOS'
  s.frameworks = 'CoreAudio', 'AudioToolbox'

  s.platform = :osx, '12.0'
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES' }
  s.swift_version = '5.0'
end
