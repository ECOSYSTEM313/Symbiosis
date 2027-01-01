cmake_minimum_required(VERSION 3.22)
project(SymbiosisS3 LANGUAGES C CXX)
set(CMAKE_C_STANDARD 11)
set(CMAKE_CXX_STANDARD 20)
enable_testing()

# The two upstream trees use overlapping CMake target names; build them
# in independent build directories, each with its own regression suite.
if(HOST_ROOT AND NOT SCALAR_ROOT)
    add_subdirectory("${HOST_ROOT}" host)
    if(ZIG_VOICE)
        return() # Zig produces a native dynamic library for host_render.
    endif()
    add_library(sym_plugin MODULE plugin.c)
    target_include_directories(sym_plugin PRIVATE "${HOST_ROOT}/sdk")
    target_compile_options(sym_plugin PRIVATE -Wall -Wextra -fno-fast-math)
    add_executable(check_panel check_panel.cpp plugin.c)
    # Match Zig's separate multiply and add in the generated DSP. Leave the
    # external SDK's renderer and reference binaries on their own settings.
    foreach(target sym_plugin check_panel)
        target_compile_options(${target} PRIVATE
            $<$<COMPILE_LANG_AND_ID:C,AppleClang,Clang,GNU>:-ffp-contract=off>
            $<$<COMPILE_LANG_AND_ID:CXX,AppleClang,Clang,GNU>:-ffp-contract=off>)
    endforeach()
    target_link_libraries(check_panel PRIVATE host_plugin_runtime)
    add_test(NAME sym_panel COMMAND check_panel)
elseif(SCALAR_ROOT AND NOT HOST_ROOT)
    add_subdirectory("${SCALAR_ROOT}" scalar)
    add_executable(scalar_panel scalar_panel.cpp)
    target_link_libraries(scalar_panel PRIVATE scalar_dsp)
    if(ROUTER_OBJECT)
        add_executable(check_router check_router.cpp "${ROUTER_OBJECT}")
        target_link_libraries(check_router PRIVATE scalar_dsp)
        add_test(NAME zig_vs_scalar_router COMMAND check_router)
    endif()
else()
    message(FATAL_ERROR "Supply one SDK at a time with HOST_ROOT or SCALAR_ROOT.")
endif()
