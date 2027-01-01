cmake_minimum_required(VERSION 3.22)
if(NOT EXISTS "${METAMODULE_SDK}/plugin.cmake")
    message(FATAL_ERROR "Pass -DMETAMODULE_SDK=/absolute/path/to/metamodule-plugin-sdk")
endif()
include("${METAMODULE_SDK}/plugin.cmake")
project(LabDevice VERSION 1.0 LANGUAGES C CXX ASM)
add_library(LabDevice STATIC plugin.cpp)
file(READ "${CMAKE_CURRENT_SOURCE_DIR}/plugin.json" manifest)
string(JSON slug GET "${manifest}" slug)
create_plugin(
    SOURCE_LIB LabDevice
    PLUGIN_NAME ${slug}
    PLUGIN_JSON "${CMAKE_CURRENT_SOURCE_DIR}/plugin.json"
    SOURCE_ASSETS "${CMAKE_CURRENT_SOURCE_DIR}/assets"
    DESTINATION "${CMAKE_CURRENT_BINARY_DIR}/dist"
)
