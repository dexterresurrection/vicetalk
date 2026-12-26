# The check of tree.ps1: a precompiled header, a generated header and three sources, of which one changes between two builds.
cmake_minimum_required(VERSION 3.25)
project(treetest CXX)
set(CMAKE_MSVC_DEBUG_INFORMATION_FORMAT "")
add_custom_command(OUTPUT ${CMAKE_BINARY_DIR}/gen/gen.h
    COMMAND ${CMAKE_COMMAND} -E copy ${CMAKE_SOURCE_DIR}/gen.txt ${CMAKE_BINARY_DIR}/gen/gen.h
    DEPENDS ${CMAKE_SOURCE_DIR}/gen.txt)
add_library(part STATIC one.cpp two.cpp)
add_executable(treetest three.cpp ${CMAKE_BINARY_DIR}/gen/gen.h)
target_include_directories(treetest PRIVATE ${CMAKE_BINARY_DIR}/gen)
target_precompile_headers(part PRIVATE pch.h)
target_precompile_headers(treetest PRIVATE pch.h)
target_link_libraries(treetest PRIVATE part)
