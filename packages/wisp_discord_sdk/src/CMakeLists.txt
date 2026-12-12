cmake_minimum_required(VERSION 3.14)

project(wisp_discord_bridge LANGUAGES CXX)

add_library(wisp_discord_bridge SHARED
  "wisp_discord_bridge.cpp"
)

target_compile_features(wisp_discord_bridge PRIVATE cxx_std_20)
set_target_properties(wisp_discord_bridge PROPERTIES
  CXX_STANDARD 20
  CXX_STANDARD_REQUIRED ON
  CXX_EXTENSIONS OFF
  CXX_VISIBILITY_PRESET hidden
)

set(WISP_DISCORD_NATIVE_DIR "${CMAKE_CURRENT_SOURCE_DIR}/../native")

target_include_directories(wisp_discord_bridge PRIVATE
  "${CMAKE_CURRENT_SOURCE_DIR}"
)
target_include_directories(wisp_discord_bridge SYSTEM PRIVATE
  "${WISP_DISCORD_NATIVE_DIR}/include"
)

if(WIN32)
  set_target_properties(wisp_discord_bridge PROPERTIES
    WINDOWS_EXPORT_ALL_SYMBOLS OFF
  )
  target_compile_definitions(wisp_discord_bridge PRIVATE
    WIN32_LEAN_AND_MEAN
    NOMINMAX
  )
  if(MSVC)
    target_compile_options(wisp_discord_bridge PRIVATE /EHsc /W3)
  endif()

  if(CMAKE_GENERATOR_PLATFORM MATCHES "^[Aa][Rr][Mm]64$" OR CMAKE_SYSTEM_PROCESSOR MATCHES "^(ARM64|aarch64)$")
    set(WISP_DISCORD_WIN_ARCH "arm64")
  else()
    set(WISP_DISCORD_WIN_ARCH "x64")
  endif()

  target_link_libraries(wisp_discord_bridge PRIVATE
    "${WISP_DISCORD_NATIVE_DIR}/windows/${WISP_DISCORD_WIN_ARCH}/discord_partner_sdk.lib"
  )
elseif(ANDROID)
  find_package(discord_partner_sdk REQUIRED CONFIG)
  find_library(ANDROID_LOG_LIB log)
  target_link_libraries(wisp_discord_bridge PRIVATE
    discord_partner_sdk::discord_partner_sdk
    ${ANDROID_LOG_LIB}
  )
elseif(UNIX AND NOT APPLE)
  set_target_properties(wisp_discord_bridge PROPERTIES
    BUILD_RPATH "$ORIGIN"
    INSTALL_RPATH "$ORIGIN"
  )
  target_link_libraries(wisp_discord_bridge PRIVATE
    "${WISP_DISCORD_NATIVE_DIR}/linux/x64/libdiscord_partner_sdk.so"
    pthread
  )
endif()
