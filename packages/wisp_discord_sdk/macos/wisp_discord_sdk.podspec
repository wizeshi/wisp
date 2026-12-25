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
  s.dependency 'FlutterMacOS'

  s.platform         = :osx, '11.0'
  s.vendored_libraries = 'Frameworks/libdiscord_partner_sdk.dylib'
  s.libraries        = 'c++'
  s.pod_target_xcconfig = {
    'DEFINES_MODULE' => 'YES',
    'CLANG_CXX_LANGUAGE_STANDARD' => 'c++20',
    'CLANG_CXX_LIBRARY' => 'libc++',
    'HEADER_SEARCH_PATHS' => '"$(PODS_TARGET_SRCROOT)/../src" "$(PODS_TARGET_SRCROOT)/../native/include"',
    'LIBRARY_SEARCH_PATHS' => '"$(PODS_TARGET_SRCROOT)/Frameworks"',
    'STRIP_STYLE' => 'non-global',
    'DEAD_CODE_STRIPPING' => 'NO',
    'OTHER_LDFLAGS' => '-ldiscord_partner_sdk -Wl,-u,_wisp_discord_init -Wl,-rpath,@loader_path/../Frameworks -Wl,-rpath,@executable_path/../Frameworks'
  }

  s.script_phase = {
    :name => 'Embed and sign libdiscord_partner_sdk.dylib',
    :script => <<-SCRIPT,
set -e
SRC="${PODS_TARGET_SRCROOT}/Frameworks/libdiscord_partner_sdk.dylib"
DEST_DIR="${TARGET_BUILD_DIR}/${FRAMEWORKS_FOLDER_PATH}"
# Only embed into the final .app bundle; CocoaPods already links the vendored dylib
# and copying into the pod framework target would duplicate the 24 MB binary inside
# wisp_discord_sdk.framework.
if [ "${WRAPPER_EXTENSION}" = "app" ] && [ -n "${FRAMEWORKS_FOLDER_PATH}" ] && [ -f "${SRC}" ]; then
  mkdir -p "${DEST_DIR}"
  cp -Lf "${SRC}" "${DEST_DIR}/libdiscord_partner_sdk.dylib"
  install_name_tool -id "@rpath/libdiscord_partner_sdk.dylib" "${DEST_DIR}/libdiscord_partner_sdk.dylib" 2>/dev/null || true
  if [ "${CODE_SIGNING_ALLOWED}" != "NO" ] && [ -n "${EXPANDED_CODE_SIGN_IDENTITY}" ]; then
    /usr/bin/codesign --force --sign "${EXPANDED_CODE_SIGN_IDENTITY}" --timestamp=none --preserve-metadata=identifier,entitlements "${DEST_DIR}/libdiscord_partner_sdk.dylib"
  fi
fi
    SCRIPT
    :execution_position => :after_compile
  }
end
