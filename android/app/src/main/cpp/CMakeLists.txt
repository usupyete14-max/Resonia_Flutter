cmake_minimum_required(VERSION 3.10)

project(resonia_lame VERSION 1.0.0 LANGUAGES C)

if(ANDROID)
    if(ANDROID_ABI STREQUAL "arm64-v8a" OR ANDROID_ABI STREQUAL "x86_64")
        add_definitions(-DPAGE_SIZE=16384)
        set(CMAKE_C_FLAGS "${CMAKE_C_FLAGS} -DPAGE_SIZE=16384")
        set(CMAKE_SHARED_LINKER_FLAGS "${CMAKE_SHARED_LINKER_FLAGS} -Wl,-z,max-page-size=16384")
    endif()
endif()

add_subdirectory(lame)
target_compile_definitions(mp3lame PUBLIC DART_SHARED_LIB)
