@echo off
setlocal

set START_DIR=%cd%
set ROOT_DIR=%~dp0\..


cd /d "%ROOT_DIR%"

if not exist "build_64_iOptProblem" mkdir build_64_iOptProblem
cd build_64_iOptProblem

git submodule init
git submodule update

echo [1-3/5] Python environment and iOptProblem libraries (conda or installed Python)...
REM gen\SetupPythonEnv.bat: готовое окружение; иначе conda (PATH, CONDA_EXE, стандартные папки
REM установки); иначе установленный Python 3.11+ -> venv (GLOBALIZER_PYTHON - явный python.exe).
call "%~dp0SetupPythonEnv.bat" "%ROOT_DIR%\build_64_iOptProblem\Globalizer_env" "%ROOT_DIR%\third_party\Problems\Problems\iOptProblem\requirements.txt"
if errorlevel 1 goto error
call "%PY_EXE%" "%ROOT_DIR%\third_party\Problems\Problems\iOptProblem\Tests\data\loader.py"
call "%PY_EXE%" "%ROOT_DIR%\third_party\Problems\Problems\iOptProblem\SVC_3D_Transformator.py"

echo [4/5] Visual Studio and Intel OneAPI
REM Самая новая Visual Studio с C++ (vswhere; VS 2026 - папка ...\Microsoft Visual Studio\18\...)
call "%~dp0FindVS.bat"
if errorlevel 1 goto error
echo [Using] %VS_GENERATOR%
set "ONEAPI_VS="
if "%VS_VERSION%"=="2022" set "ONEAPI_VS=vs2022"
if "%VS_VERSION%"=="2019" set "ONEAPI_VS=vs2019"
REM setvars.bat ищет Visual Studio через vswhere.exe из PATH
if exist "%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe" set "PATH=%ProgramFiles(x86)%\Microsoft Visual Studio\Installer;%PATH%"
call "C:\Program Files (x86)\Intel\oneAPI\setvars.bat" intel64 %ONEAPI_VS%

echo [5/5] CMake Configuration...
call cmake -G "%VS_GENERATOR%" -A x64 -DGLOBALIZER_BUILD_PROBLEMS=ON -DGLOBALIZER_USE_MP=ON -DGLOBALIZER_BUILD_GCGEN=ON -DBUILD_ALL_TASK=ON -DGLOBALIZER_MAX_DIMENSION=130 -DGLOBALIZER_MAX_Number_Of_Function=70 -DGLOBALIZER_BUILD_TESTS=ON -DGLOBALIZER_USE_MPI=ON -DGLOBALIZER_MPI=intel -DGLOBALIZER_PYTHON=ON -DPython_FIND_DEBUG=OFF -DPython_EXECUTABLE="%PY_EXE%" -DPython_ROOT_DIR="%PY_ENV_DIR%" -DPython_FIND_STRATEGY=LOCATION  ..

if %errorlevel% neq 0 goto error

echo [6/6] Opening Visual Studio...
if exist "globalizer.sln" (call "globalizer.sln") else if exist "globalizer.slnx" (call "globalizer.slnx") else echo Error: globalizer not found!


cd /d "%START_DIR%"
exit /b 0

:error
echo.
echo ========================================
echo  BUILD CONFIGURATION FAILED (errorlevel %errorlevel%)
echo  Смотрите сообщения выше.
echo ========================================
cd /d "%START_DIR%"
pause
exit /b 1
