# Compile the processor for the original four-CV, two-trigger ESP32 target.
idf_component_register(SRCS "${PLUGIN}"
    INCLUDE_DIRS "${CTAG_SDK}/components/ctagSoundProcessor" "${CTAG_SDK}/components/rapidjson"
    REQUIRES heap log)
target_compile_definitions(${COMPONENT_LIB} PRIVATE RAPIDJSON_ALLOCATOR_DEFAULT_CHUNK_CAPACITY=4096
    RAPIDJSON_HAS_STDSTRING=1 N_CVS=4 N_TRIGS=2)
target_compile_options(${COMPONENT_LIB} PRIVATE -Wno-unused-local-typedefs -ffast-math)
