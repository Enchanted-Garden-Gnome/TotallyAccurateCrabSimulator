# Top-level build for the native (C++) part of Totally Accurate Crab Simulator.
#
# The mod is built together with the UE4SS source, at the same version as the UE4SS you have installed
# (v4.0.0 for Crab Champions today). The UE4SS source is NOT part of this repository: it pulls in Unreal
# Engine headers that may only be downloaded by GitHub accounts linked to Epic Games, and must not be
# redistributed. Point UE4SS_SOURCE_DIR at your own checkout (see native/README.md; native\build.bat builds it).
# UE4SS_SOURCE_DIR is cached: after changing it, configure again from scratch (native\build.bat fresh).
cmake_minimum_required(VERSION 3.22)
project(TACSNative)

set(UE4SS_SOURCE_DIR "C:/dev/tacs/RE-UE4SS" CACHE PATH "Path to a RE-UE4SS checkout (with submodules) matching the installed UE4SS version")
if(NOT EXISTS "${UE4SS_SOURCE_DIR}/CMakeLists.txt")
    message(FATAL_ERROR "UE4SS source not found at '${UE4SS_SOURCE_DIR}'. See native/README.md, or set -DUE4SS_SOURCE_DIR=...")
endif()

add_subdirectory("${UE4SS_SOURCE_DIR}" RE-UE4SS)
add_subdirectory(TACS)
