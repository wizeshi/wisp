Pod::Spec.new do |s|
  s.name             = 'wisp_discord_sdk'
  s.version          = '0.1.0'
  s.summary          = 'Cross-platform Flutter FFI bindings for the Discord Social SDK.'
  s.description      = <<-DESC
Cross-platform Flutter FFI bindings for the Discord Social SDK (C++20).
                       DESC
  s.homepage         = 'https://github.com/wizeshi/wisp'
  s.license          = { :type => 'GPL-3.0' }
  s.author           = { 'wizeshi' => 'dev@wizeshi.dev' }

  s.source           = { :path => '.' }
  s.source_files     = 'Classes/**/*'
  s.dependency 'Flutter'

  s.platform         = :ios, '15.0'
  s.vendored_frameworks = 'Frameworks/discord_partner_sdk.xcframework'
  s.libraries        = 'c++'
  s.pod_target_xcconfig = {
    'DEFINES_MODULE' => 'YES',
    'EXCLUDED_ARCHS[sdk=iphonesimulator*]' => 'i386 x86_64',
    'CLANG_CXX_LANGUAGE_STANDARD' => 'c++20',
    'CLANG_CXX_LIBRARY' => 'libc++',
    'HEADER_SEARCH_PATHS' => '"$(PODS_TARGET_SRCROOT)/../src" "$(PODS_TARGET_SRCROOT)/../native/include"',
    'STRIP_STYLE' => 'non-global',
    'DEAD_CODE_STRIPPING' => 'NO',
    'OTHER_LDFLAGS' => '-framework discord_partner_sdk -Wl,-u,_wisp_discord_init'
  }
end
