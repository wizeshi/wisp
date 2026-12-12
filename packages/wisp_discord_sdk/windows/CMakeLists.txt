cmake_minimum_required(VERSION 3.14)

set(PROJECT_NAME "wisp_discord_sdk")
project(${PROJECT_NAME} LANGUAGES CXX)

cmake_policy(VERSION 3.14...3.25)

# Intentionally do NOT call apply_standard_settings() from the runner, because
# it forces cxx_std_17 and _HAS_EXCEPTIONS=0 which are incompatible with the
# C++20 Discord Social SDK wrapper.
add_subdirectory("${CMAKE_CURRENT_SOURCE_DIR}/../src" "${CMAKE_CURRENT_BINARY_DIR}/shared")

if(CMAKE_GENERATOR_PLATFORM MATCHES "^[Aa][Rr][Mm]64$" OR CMAKE_SYSTEM_PROCESSOR MATCHES "^(ARM64|aarch64)$")
  set(WISP_DISCORD_WIN_ARCH "arm64")
else()
  set(WISP_DISCORD_WIN_ARCH "x64")
endif()

set(wisp_discord_sdk_bundled_libraries
  $<TARGET_FILE:wisp_discord_bridge>
  "${CMAKE_CURRENT_SOURCE_DIR}/../native/windows/${WISP_DISCORD_WIN_ARCH}/discord_partner_sdk.dll"
  PARENT_SCOPE
)
