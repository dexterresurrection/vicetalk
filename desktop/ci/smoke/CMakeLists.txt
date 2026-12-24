# A tiny program with the link options of Telegram Desktop: the check of build_exe.ps1 before the five hours of the real build.
cmake_minimum_required(VERSION 3.25)
project(smoke CXX)
set(CMAKE_MSVC_DEBUG_INFORMATION_FORMAT Embedded)
add_executable(smoke main.cpp)
target_link_options(smoke PRIVATE /DEBUG /OPT:REF /INCREMENTAL:NO /DEPENDENTLOADFLAG:0x800 /PDBPAGESIZE:8192)
if (FLAKY)   # the first link «runs out of memory»
    add_custom_command(TARGET smoke PRE_LINK COMMAND ${CMAKE_COMMAND} -DFLAG=${CMAKE_BINARY_DIR}/tried -P ${CMAKE_CURRENT_SOURCE_DIR}/flaky.cmake)
endif()
if (BROKEN)
    target_compile_definitions(smoke PRIVATE BROKEN)
endif()
