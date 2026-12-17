@echo off
setlocal enabledelayedexpansion

set START_DIR=%cd%
set ROOT_DIR=%~dp0\..

cd /d "%ROOT_DIR%"

if not exist "build_64" mkdir build_64
cd build_64

git submodule init
git submodule update

echo.
echo ========================================
echo [1-3/6] Python environment and packages (conda or installed Python)...
echo ========================================
REM gen\SetupPythonEnv.bat: готовое окружение build_64\Globalizer_env; иначе conda (PATH,
REM CONDA_EXE, стандартные папки установки); иначе установленный Python 3.11+ -> venv.
REM requirements.txt - Globalizer libraries; iOptProblemSimple - the problem built below (-DiOptProblemSimple_build=ON).
call "%~dp0SetupPythonEnv.bat" "%ROOT_DIR%\build_64\Globalizer_env" "%ROOT_DIR%\requirements.txt" "%ROOT_DIR%\third_party\Problems\Problems\iOptProblemSimple\requirements.txt"
if errorlevel 1 (
    echo [ERROR] No Python for the build - see the messages above.
    goto error
)
echo [OK] Python: %PY_EXE% ^(%PY_ENV_KIND%^)

echo.
echo ========================================
echo [4/6] Visual Studio and Intel OneAPI...
echo ========================================
REM Самая новая Visual Studio с C++ (vswhere; VS 2026 - папка ...\Microsoft Visual Studio\18\...)
call "%~dp0FindVS.bat"
if errorlevel 1 goto error
echo [Using] %VS_GENERATOR% ^(%VS_PATH%^)
set "ONEAPI_VS="
if "%VS_VERSION%"=="2022" set "ONEAPI_VS=vs2022"
if "%VS_VERSION%"=="2019" set "ONEAPI_VS=vs2019"
REM setvars.bat ищет Visual Studio через vswhere.exe из PATH
if exist "%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe" set "PATH=%ProgramFiles(x86)%\Microsoft Visual Studio\Installer;%PATH%"
call "C:\Program Files (x86)\Intel\oneAPI\setvars.bat" intel64 %ONEAPI_VS%
if %errorlevel% neq 0 (
    echo [WARNING] Intel OneAPI initialization had issues. Continuing...
)

echo.
echo ========================================
echo [5/6] CMake Configuration...
echo ========================================
call cmake -G "%VS_GENERATOR%" -A x64 ^
  -DGLOBALIZER_BUILD_PROBLEMS=ON ^
  -DGLOBALIZER_USE_MP=ON ^
  -DGLOBALIZER_BUILD_GCGEN=ON ^
  -DGLOBALIZER_MAX_DIMENSION=130 ^
  -DGLOBALIZER_MAX_Number_Of_Function=70 ^
  -DGLOBALIZER_BUILD_TESTS=ON ^
  -DGLOBALIZER_USE_MPI=ON ^
  -DGLOBALIZER_MPI=intel ^
  -DGLOBALIZER_PYTHON=ON ^
  -DPython_FIND_DEBUG=OFF ^
  -Drastrigin_build=ON ^
  -DrastriginInt_build=ON ^
  -DX2_build=ON ^
  -Dpython_objective_build=ON ^
  -Dstronginc3_build=ON ^
  -DrastriginC1_build=ON ^
  -DiOptProblemSimple_build=ON ^
  -DPython_EXECUTABLE="%PY_EXE%" ^
  -DPython_ROOT_DIR="%PY_ENV_DIR%" ^
  -DPython_FIND_STRATEGY=LOCATION ^
  ..

if %errorlevel% neq 0 goto error

echo.
echo ========================================
echo [6/6] Opening Visual Studio...
echo ========================================
if exist "globalizer.sln" (
    start "" "globalizer.sln"
) else if exist "globalizer.slnx" (
    start "" "globalizer.slnx"
) else (
    echo [ERROR] globalizer solution file not found!
    goto error
)

cd /d "%START_DIR%"
exit /b 0

REM ========================================
REM ERROR HANDLER
REM ========================================
:error
echo.
echo ========================================
echo  BUILD CONFIGURATION FAILED (errorlevel %errorlevel%)
echo  Смотрите сообщения выше.
echo ========================================
echo.
echo Troubleshooting:
echo  1. Check your internet connection; without conda an installed Python 3.11+ is used
echo     ^(or set GLOBALIZER_PYTHON=^<path to python.exe^>^)
echo  2. Try running the script again (different mirror may work)
echo  3. Check firewall/proxy settings
echo  4. For offline installation, see README.md
echo.
cd /d "%START_DIR%"
pause
exit /b 1
