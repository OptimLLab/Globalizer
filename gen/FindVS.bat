@echo off
REM ============================================================================
REM  FindVS.bat - генератор CMake для установленной Visual Studio с C++ (из StartVS*.bat).
REM
REM    call "%~dp0FindVS.bat"   ->  VS_GENERATOR ("Visual Studio 18 2026" ...), VS_VERSION (2026 ...),
REM                                 VS_PATH (папка установки); код 1 - Visual Studio с C++ нет.
REM
REM  Ищет через vswhere (ставится установщиком Visual Studio) самую новую установку с
REM  компонентом C++ (любая редакция: Community, Professional, Enterprise, Build Tools) и
REM  по её основному номеру выбирает генератор: 18 - VS 2026, 17 - VS 2022, 16 - VS 2019.
REM  Без vswhere - проверка стандартных папок (в том числе ...\Microsoft Visual Studio\18\...).
REM  Переменная GLOBALIZER_VS_GENERATOR задаёт генератор явно.
REM ============================================================================
setlocal EnableExtensions EnableDelayedExpansion
set "GEN="
set "VER="
set "VSP="
if defined GLOBALIZER_VS_GENERATOR (
    set "GEN=%GLOBALIZER_VS_GENERATOR%"
    set "VER=custom"
    goto done
)

set "VSWHERE=%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe"
set "MAJOR="
if exist "%VSWHERE%" (
    for /f "usebackq delims=" %%P in (`"%VSWHERE%" -latest -prerelease -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath`) do if not defined VSP set "VSP=%%P"
    for /f "usebackq delims=" %%V in (`"%VSWHERE%" -latest -prerelease -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationVersion`) do if not defined MAJOR set "MAJOR=%%V"
)
if defined MAJOR for /f "tokens=1 delims=." %%M in ("!MAJOR!") do set "MAJOR=%%M"

if not defined MAJOR (
    REM без vswhere: стандартные папки (VS 2026 ставится в ...\Microsoft Visual Studio\18\...)
    for %%E in (Community Professional Enterprise BuildTools) do (
        if not defined MAJOR if exist "%ProgramFiles%\Microsoft Visual Studio\18\%%E\VC\Auxiliary\Build\vcvars64.bat" set "MAJOR=18" & set "VSP=%ProgramFiles%\Microsoft Visual Studio\18\%%E"
        if not defined MAJOR if exist "%ProgramFiles%\Microsoft Visual Studio\2026\%%E\VC\Auxiliary\Build\vcvars64.bat" set "MAJOR=18" & set "VSP=%ProgramFiles%\Microsoft Visual Studio\2026\%%E"
    )
    for %%E in (Community Professional Enterprise BuildTools) do (
        if not defined MAJOR if exist "%ProgramFiles%\Microsoft Visual Studio\2022\%%E\VC\Auxiliary\Build\vcvars64.bat" set "MAJOR=17" & set "VSP=%ProgramFiles%\Microsoft Visual Studio\2022\%%E"
    )
    for %%E in (Community Professional Enterprise BuildTools) do (
        if not defined MAJOR if exist "%ProgramFiles(x86)%\Microsoft Visual Studio\2019\%%E\VC\Auxiliary\Build\vcvars64.bat" set "MAJOR=16" & set "VSP=%ProgramFiles(x86)%\Microsoft Visual Studio\2019\%%E"
    )
)

if "%MAJOR%"=="18" set "GEN=Visual Studio 18 2026" & set "VER=2026"
if "%MAJOR%"=="17" set "GEN=Visual Studio 17 2022" & set "VER=2022"
if "%MAJOR%"=="16" set "GEN=Visual Studio 16 2019" & set "VER=2019"
if not defined GEN if defined MAJOR (
    echo [ERROR] Visual Studio %MAJOR% is not supported by this script - set GLOBALIZER_VS_GENERATOR.
    endlocal & exit /b 1
)

:done
if not defined GEN (
    echo [ERROR] No Visual Studio with C++ tools found ^(Desktop development with C++^).
    endlocal & exit /b 1
)
endlocal & set "VS_GENERATOR=%GEN%" & set "VS_VERSION=%VER%" & set "VS_PATH=%VSP%" & exit /b 0
