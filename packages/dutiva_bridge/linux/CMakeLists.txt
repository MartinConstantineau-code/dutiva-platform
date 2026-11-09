# Builds the Rust crate (../rust) with cargokit and bundles the library
# with the Linux app.
cmake_minimum_required(VERSION 3.10)

set(PROJECT_NAME "dutiva_bridge")
project(${PROJECT_NAME} LANGUAGES CXX)

include("../cargokit/cmake/cargokit.cmake")
apply_cargokit(${PROJECT_NAME} ../rust dutiva_bridge "")

set(dutiva_bridge_bundled_libraries
  "${${PROJECT_NAME}_cargokit_lib}"
  PARENT_SCOPE
)
