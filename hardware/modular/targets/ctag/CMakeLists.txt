cmake_minimum_required(VERSION 3.16)
project(SymbiosisCTAGCheck LANGUAGES C CXX)
set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

# Run upstream discovery and factory generation over just this processor.
# No SDK sources or simulator state are changed in the checkout.
set(TBD_SIM ON)
set(SP "${CTAG_SDK}/components/ctagSoundProcessor")
set(FAKE "${CTAG_SDK}/simulator/fake-idf")
set(COMPONENT_DIR "${SP}")
set(CHECK "${CMAKE_CURRENT_BINARY_DIR}/one-processor")
file(MAKE_DIRECTORY "${CHECK}")
configure_file("${SP}/CMakeLists.txt" "${CHECK}/CMakeLists.txt" COPYONLY)
foreach(ext cpp hpp)
    set(source "ctagSoundProcessor${PLUGIN_CODE}.${ext}")
    configure_file("${OVERLAY}/components/ctagSoundProcessor/${source}" "${CHECK}/${source}" COPYONLY)
endforeach()
add_compile_definitions(TBD_SIM=1 N_CVS=4 N_TRIGS=2 RAPIDJSON_HAS_STDSTRING=1
                        RAPIDJSON_ALLOCATOR_DEFAULT_CHUNK_CAPACITY=16384)
include_directories("${SP}" "${FAKE}" "${CTAG_SDK}/components/rapidjson"
                    "${OVERLAY}/components/ctagSoundProcessor"
                    "${CMAKE_BINARY_DIR}/gen_include")
add_subdirectory("${CHECK}" processor)
target_sources(ctagsp PRIVATE "${SP}/ctagSPAllocator.cpp" "${SP}/ctagSPDataModel.cpp"
               "${SP}/ctagDataModelBase.cpp" "${FAKE}/esp_heap_caps.c")
add_executable(check_plugin check_plugin.cpp)
target_link_libraries(check_plugin PRIVATE ctagsp)
