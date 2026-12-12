Pod::Spec.new do |s|
  s.name             = 'wisp_discord_sdk'
  s.version          = '0.1.0'
  s.summary          = 'Cross-platform Flutter FFI bindings for the Discord Social SDK.'
  s.description      = <<-DESC
Cross-platform Flutter FFI bindings for the Discord Social SDK (C++20).
                       DESC
  s.homepage         = 'https://github.com/wizeshi/wisp'
  s.license          = { :file => '../LICENSE' }
  s.author           = { 'wizeshi' => 'dev@wizeshi.dev' }

  s.source           = { :path => '.' }
  s.source_files     = 'Classes/**/*'
  s.dependency 'FlutterMacOS'

  s.platform         = :osx, '11.0'
  s.vendored_libraries = '../native/macos/libdiscord_partner_sdk.dylib'
  s.libraries        = 'c++'
  s.pod_target_xcconfig = {
    'DEFINES_MODULE' => 'YES',
    'CLANG_CXX_LANGUAGE_STANDARD' => 'c++20',
    'CLANG_CXX_LIBRARY' => 'libc++',
    'HEADER_SEARCH_PATHS' => '"$(PODS_TARGET_SRCROOT)/../src" "$(PODS_TARGET_SRCROOT)/../native/include"',
    'LIBRARY_SEARCH_PATHS' => '"$(PODS_TARGET_SRCROOT)/../native/macos"',
    'OTHER_LDFLAGS' => '-ldiscord_partner_sdk -Wl,-rpath,@loader_path/../Frameworks -Wl,-rpath,@executable_path/../Frameworks'
  }
end
