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
if(TARGET debugelf AND TARGET plugin)
    # The Makefile generator can otherwise link and strip the same ELF twice.
    add_dependencies(debugelf plugin)
endif()
if(TARGET plugin)
    # On macOS /tmp is a symlink. The SDK archives an absolute path, which
    # can leave parent directories in the tar. Always pack the slug alone.
    add_custom_command(TARGET plugin POST_BUILD
        COMMAND "${CMAKE_COMMAND}" -E tar cf "dist/${slug}.mmplugin" "${slug}"
        WORKING_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}" VERBATIM)
endif()
