cmake_minimum_required(VERSION 3.14)

set(PROJECT_NAME "wisp_discord_sdk")
project(${PROJECT_NAME} LANGUAGES CXX)

# Intentionally do NOT call apply_standard_settings() from the runner, because
# it forces cxx_std_14 which is incompatible with the C++20 Discord Social SDK.
add_subdirectory("${CMAKE_CURRENT_SOURCE_DIR}/../src" "${CMAKE_CURRENT_BINARY_DIR}/shared")

set(wisp_discord_sdk_bundled_libraries
  $<TARGET_FILE:wisp_discord_bridge>
  "${CMAKE_CURRENT_SOURCE_DIR}/../native/linux/x64/libdiscord_partner_sdk.so"
  PARENT_SCOPE
)
