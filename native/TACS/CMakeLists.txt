# The TACS native mod. Builds TACS.dll, which UE4SS loads from ue4ss/Mods/TACS/dlls/main.dll.
set(TARGET TACS)
add_library(${TARGET} SHARED
    dllmain.cpp
    Scan.cpp
    Game.cpp
    Teams.cpp
    Picture.cpp
)
target_include_directories(${TARGET} PRIVATE .)
target_link_libraries(${TARGET} PUBLIC UE4SS windowscodecs ole32)

# picture_test: the tests of Picture.cpp, on their own (no game, no UE4SS). native\build.bat test builds and runs it.
add_executable(picture_test tests/picture_test.cpp Picture.cpp)
target_include_directories(picture_test PRIVATE .)
target_link_libraries(picture_test PRIVATE windowscodecs ole32)
target_compile_features(picture_test PRIVATE cxx_std_20)
