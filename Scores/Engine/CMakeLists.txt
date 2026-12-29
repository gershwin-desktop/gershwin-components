# SPDX-License-Identifier: GPL-3.0-only
# Builds score-engine from a MuseScore source tree, without Qt:
#   cmake -S . -B build -G Ninja -DMUSESCORE_DIR=/path/to/MuseScore
cmake_minimum_required(VERSION 3.16)
project(score_engine LANGUAGES C CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_SCAN_FOR_MODULES OFF)
set(CMAKE_POSITION_INDEPENDENT_CODE ON)

set(MUSESCORE_DIR "" CACHE PATH "MuseScore source tree with its muse and muse_deps submodules")
if (NOT EXISTS "${MUSESCORE_DIR}/src/engraving/CMakeLists.txt")
    message(FATAL_ERROR "Set -DMUSESCORE_DIR to a MuseScore source tree")
endif()

set(MU_ROOT ${MUSESCORE_DIR})
set(MUSE_FRAMEWORK_PATH ${MU_ROOT}/muse)
set(MUSE_FRAMEWORK_SRC_PATH ${MUSE_FRAMEWORK_PATH}/framework)
list(PREPEND CMAKE_MODULE_PATH
    ${MU_ROOT}/buildscripts
    ${MU_ROOT}/buildscripts/cmake
    ${MUSE_FRAMEWORK_PATH}/buildscripts/cmake
    ${MUSE_FRAMEWORK_SRC_PATH}/cmake)

include(GetCompilerInfo)
include(SetupBuildEnvironment)
include(GetPlatformInfo)
include_directories(${MU_ROOT}/src)

set(MUSE_QT_SUPPORT OFF)
set(MUSE_MODULE_GLOBAL_RETCODE_AS_INT ON)
# FreeType font metrics, which Qt would otherwise provide
set(MUSE_MODULE_DRAW ON)
set(MUSE_MODULE_DRAW_USE_FONTFACE_FT ON)
include(${MUSE_FRAMEWORK_SRC_PATH}/cmake/MuseSetupConfiguration.cmake)
set(EXTDEPS_DIR "${MU_ROOT}/muse_deps")
include(${EXTDEPS_DIR}/buildtools/manifest.cmake)
include(${MUSE_FRAMEWORK_PATH}/buildscripts/cmake/ExtDepsManifest.cmake)

set(GLOBAL_NO_INTERNAL ON)
add_subdirectory(${MUSE_FRAMEWORK_SRC_PATH}/global global)
add_subdirectory(${MUSE_FRAMEWORK_SRC_PATH}/draw draw)
set(ENGRAVING_NO_INTERNAL ON)
set(ENGRAVING_NO_ACCESSIBILITY ON)
add_subdirectory(${MU_ROOT}/src/engraving engraving)

# The music font classes are left out of the library by ENGRAVING_NO_INTERNAL.
set(INTERNAL ${MU_ROOT}/src/engraving/internal)
add_executable(score-engine
    main.cpp
    ${INTERNAL}/engravingfont.cpp)
target_include_directories(score-engine PRIVATE
    ${CMAKE_CURRENT_BINARY_DIR}
    ${MUSE_FRAMEWORK_SRC_PATH}/draw
    ${MU_ROOT}/src/engraving/infrastructure
    ${MU_ROOT}/src/engraving
    ${MUSE_FRAMEWORK_SRC_PATH}
    ${MUSE_FRAMEWORK_SRC_PATH}/global)
target_link_libraries(score-engine engraving muse::draw muse::global
    freetype::freetype harfbuzz::harfbuzz)

find_package(Python3 REQUIRED COMPONENTS Interpreter)
add_custom_command(TARGET score-engine POST_BUILD
    COMMAND ${Python3_EXECUTABLE} -I ${CMAKE_CURRENT_SOURCE_DIR}/mkdata.py
            ${MU_ROOT} $<TARGET_FILE_DIR:score-engine>/data)
