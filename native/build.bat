@echo off
rem Builds the TACS native mod (native\TACS) together with UE4SS.
rem
rem   native\build.bat            configure (first time) and build
rem   native\build.bat fresh      configure again from scratch, then build (after updating Rust or MSVC)
rem   native\build.bat test       build and run the native tests (tests\picture_test.cpp); exit code 0 = pass
rem
rem Settings (environment variables, optional):
rem   UE4SS_SOURCE_DIR  RE-UE4SS checkout matching your installed UE4SS   default C:\dev\tacs\RE-UE4SS
rem   TACS_BUILD_DIR    where build output goes (keep it outside OneDrive) default C:\dev\tacs\build
rem   TACS_MSVC         MSVC toolset version to use                         default 14.44
rem
rem Needs: Visual Studio 2022+ or its Build Tools with the MSVC v143 build tools, a Windows SDK and
rem "C++ CMake tools for Windows"; a Rust toolchain (UE4SS builds patternsleuth with it). See native\README.md.
setlocal
if "%UE4SS_SOURCE_DIR%"=="" set "UE4SS_SOURCE_DIR=C:\dev\tacs\RE-UE4SS"
if "%TACS_BUILD_DIR%"=="" set "TACS_BUILD_DIR=C:\dev\tacs\build"
if "%TACS_MSVC%"=="" set "TACS_MSVC=14.44"

set "VSWHERE=%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe"
for /f "usebackq delims=" %%i in (`"%VSWHERE%" -latest -products * -property installationPath`) do set "VSDIR=%%i"
if not defined VSDIR (echo Visual Studio / Build Tools not found & exit /b 1)

rem VsDevCmd.bat exists in every Visual Studio and Build Tools install (vcvars64.bat does not always).
call "%VSDIR%\Common7\Tools\VsDevCmd.bat" -arch=amd64 -host_arch=amd64 -vcvars_ver=%TACS_MSVC% -no_logo || (echo VsDevCmd failed & exit /b 1)
where cl >nul 2>nul || (echo MSVC compiler %TACS_MSVC% not found - install the MSVC v143 build tools & exit /b 1)

rem "fresh" re-runs the configure step from scratch. Needed after updating Rust or MSVC, because the
rem configure step caches tool versions and the libraries Rust code must link against.
set "FRESH="
if /i "%~1"=="fresh" set "FRESH=--fresh"
set "BUILD_TARGET=TACS"
if /i "%~1"=="test" set "BUILD_TARGET=picture_test"
if defined FRESH goto configure
if exist "%TACS_BUILD_DIR%\build.ninja" goto build
:configure
cmake %FRESH% -S "%~dp0." -B "%TACS_BUILD_DIR%" -G Ninja -DCMAKE_BUILD_TYPE=Game__Shipping__Win64 "-DUE4SS_SOURCE_DIR=%UE4SS_SOURCE_DIR%" || exit /b 1
:build
rem When a CMakeLists.txt changes, Ninja re-runs CMake by itself, and UE4SS's CMake setup fails in that
rem mode ("Unknown CMake command organize_targets"). A fresh configure works, so retry once that way.
set "BUILDLOG=%TACS_BUILD_DIR%\last_build.log"
cmake --build "%TACS_BUILD_DIR%" --target %BUILD_TARGET% > "%BUILDLOG%" 2>&1
set "BUILD_EXIT=%ERRORLEVEL%"
type "%BUILDLOG%"
if "%BUILD_EXIT%"=="0" goto built
if defined RETRIED exit /b 1
findstr /c:"rebuilding 'build.ninja'" "%BUILDLOG%" >nul || exit /b 1
echo.
echo CMake's automatic re-run failed; configuring from scratch and building again.
set "RETRIED=1"
set "FRESH=--fresh"
goto configure
:built
if /i "%BUILD_TARGET%"=="picture_test" goto runtests
echo.
echo Built: & dir /s /b "%TACS_BUILD_DIR%\TACS.dll"
exit /b 0
:runtests
set "TESTEXE="
for /f "delims=" %%f in ('dir /s /b "%TACS_BUILD_DIR%\picture_test.exe"') do set "TESTEXE=%%f"
if not defined TESTEXE (echo picture_test.exe not found & exit /b 1)
"%TESTEXE%"
exit /b %ERRORLEVEL%
