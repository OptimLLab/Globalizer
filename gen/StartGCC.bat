@echo off
REM ============================================================================
REM  StartGCC.bat - аналог StartVS.bat для сборки компилятором GCC (MinGW-w64,
REM  например w64devkit) без Visual Studio.
REM
REM  Отличия от StartVS.bat:
REM   * генератор Ninja + gcc/g++ вместо "Visual Studio 17 2022";
REM   * вместо Intel oneAPI MPI используется MS-MPI (SDK, если установлен,
REM     иначе пакет msmpi из базового conda); если MPI не найден - stub-MPI;
REM   * вместо открытия .sln проект сразу собирается (cmake --build).
REM
REM  Каталог сборки: build_gcc_64, результат: _bin (как и для VS).
REM
REM  Путь к GCC: переменная окружения GCC_DIR (папка с gcc.exe).
REM  По умолчанию: <папка над репозиторием>\w64devkit\bin.
REM  Тип сборки: первый аргумент (Release по умолчанию, или Debug).
REM ============================================================================
setlocal enabledelayedexpansion
chcp 65001 >nul

set "START_DIR=%cd%"
for %%I in ("%~dp0..") do set "ROOT_DIR=%%~fI"
set "BUILD_DIR=%ROOT_DIR%\build_gcc_64"

set "BUILD_TYPE=%~1"
if "%BUILD_TYPE%"=="" set "BUILD_TYPE=Release"

if "%GCC_DIR%"=="" (
    for %%I in ("%ROOT_DIR%\..\w64devkit\bin") do set "GCC_DIR=%%~fI"
)

cd /d "%ROOT_DIR%"

if not exist "%BUILD_DIR%" mkdir "%BUILD_DIR%"
cd /d "%BUILD_DIR%"

git submodule init
git submodule update

echo.
echo ========================================
echo [1-3/6] Python environment and packages (conda or installed Python)...
echo ========================================
REM gen\SetupPythonEnv.bat: готовое окружение; иначе conda (PATH, CONDA_EXE, стандартные папки
REM установки); иначе установленный Python 3.11+ -> venv (GLOBALIZER_PYTHON - явный python.exe).
REM requirements.txt - Globalizer libraries; iOptProblemSimple - the problem built below (-DiOptProblemSimple_build=ON).
call "%~dp0SetupPythonEnv.bat" "%BUILD_DIR%\Globalizer_env" "%ROOT_DIR%\requirements.txt" "%ROOT_DIR%\third_party\Problems\Problems\iOptProblemSimple\requirements.txt"
if errorlevel 1 (
    echo [ERROR] No Python for the build - see the messages above.
    goto error
)
echo [OK] Python %PY_VERSION%: %PY_EXE% ^(%PY_ENV_KIND%^)

REM Базовый каталог conda (если conda найдена) - для MS-MPI из пакета msmpi.
set "CONDA_BASE="
if defined PY_CONDA_BAT for %%B in ("%PY_CONDA_BAT%\..\..") do set "CONDA_BASE=%%~fB"

echo.
echo ========================================
echo [4/6] Setting up GCC toolchain and MPI...
echo ========================================
if not exist "%GCC_DIR%\g++.exe" (
    echo [ERROR] g++.exe not found in "%GCC_DIR%".
    echo Set GCC_DIR to the folder containing gcc.exe / g++.exe / ninja.exe.
    goto error
)
set "PATH=%GCC_DIR%;%PATH%"
echo   GCC: %GCC_DIR%
for /f "delims=" %%V in ('g++ -dumpfullversion') do echo   GCC version: %%V

set "GENERATOR=Ninja"
where ninja >nul 2>&1
if %errorlevel% neq 0 (
    echo [WARNING] ninja not found, using "MinGW Makefiles".
    set "GENERATOR=MinGW Makefiles"
)

REM --- MS-MPI ---------------------------------------------------------------
REM Если установлен MS-MPI SDK, его переменные MSMPI_INC / MSMPI_LIB64 уже
REM заданы. Иначе берём MS-MPI из базового conda (пакет msmpi). Копируем
REM ТОЛЬКО файлы MPI в отдельную папку: в Anaconda\Library\include лежат
REM также DLL-версии gmp.h / mpfr.h, которые перекрыли бы заголовки из
REM third_party\mpfr_gmp_mpir и сломали бы линковку.
set "USE_MPI=ON"
set "MSMPI_DLL_DIR="
if defined MSMPI_INC if defined MSMPI_LIB64 (
    echo   MPI: MS-MPI SDK from environment: !MSMPI_INC!
    goto mpi_ready
)
set "CONDA_MPI=%CONDA_BASE%\Library"
if defined CONDA_BASE if exist "%CONDA_MPI%\include\mpi.h" if exist "%CONDA_MPI%\lib\msmpi.lib" (
    set "LOCAL_MPI=%BUILD_DIR%\msmpi"
    if not exist "!LOCAL_MPI!\include" mkdir "!LOCAL_MPI!\include"
    if not exist "!LOCAL_MPI!\lib" mkdir "!LOCAL_MPI!\lib"
    for %%F in (mpi.h mpif.h mpifptr.h mpio.h mpiwarning.h) do (
        if exist "%CONDA_MPI%\include\%%F" copy /y "%CONDA_MPI%\include\%%F" "!LOCAL_MPI!\include\" >nul
    )
    copy /y "%CONDA_MPI%\lib\msmpi.lib" "!LOCAL_MPI!\lib\" >nul
    set "MSMPI_INC=!LOCAL_MPI!\include"
    set "MSMPI_LIB64=!LOCAL_MPI!\lib"
    set "MSMPI_LIB32=!LOCAL_MPI!\lib"
    set "MSMPI_DLL_DIR=%CONDA_MPI%\bin"
    echo   MPI: MS-MPI from conda: !CONDA_MPI!
    goto mpi_ready
)
echo [WARNING] MS-MPI not found ^(install MS-MPI SDK or "conda install msmpi"^).
echo           Building with stub MPI ^(GLOBALIZER_USE_MPI=OFF^).
set "USE_MPI=OFF"
:mpi_ready

echo.
echo ========================================
echo [5/6] CMake Configuration...
echo ========================================
call cmake -S "%ROOT_DIR%" -B "%BUILD_DIR%" -G "%GENERATOR%" ^
  -DCMAKE_BUILD_TYPE=%BUILD_TYPE% ^
  -DCMAKE_C_COMPILER=gcc ^
  -DCMAKE_CXX_COMPILER=g++ ^
  -DGLOBALIZER_BUILD_PROBLEMS=ON ^
  -DGLOBALIZER_USE_MP=ON ^
  -DGLOBALIZER_BUILD_GCGEN=ON ^
  -DGLOBALIZER_MAX_DIMENSION=130 ^
  -DGLOBALIZER_MAX_Number_Of_Function=70 ^
  -DGLOBALIZER_BUILD_TESTS=ON ^
  -DGLOBALIZER_USE_MPI=%USE_MPI% ^
  -DGLOBALIZER_MPI=ms ^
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
  -DPython_FIND_STRATEGY=LOCATION

if %errorlevel% neq 0 goto error

echo.
echo ========================================
echo [6/6] Building (%BUILD_TYPE%)...
echo ========================================
call cmake --build "%BUILD_DIR%" --parallel %NUMBER_OF_PROCESSORS%
if %errorlevel% neq 0 goto error

REM Рантайм MS-MPI рядом с исполняемыми файлами (не весь Anaconda\Library\bin
REM в PATH - там много посторонних DLL).
if defined MSMPI_DLL_DIR if exist "%MSMPI_DLL_DIR%\msmpi.dll" (
    copy /y "%MSMPI_DLL_DIR%\msmpi.dll" "%ROOT_DIR%\_bin\" >nul
)

echo.
echo ========================================
echo  BUILD SUCCEEDED
echo  Binaries: %ROOT_DIR%\_bin
echo  Примеры используют DLL Python %PY_VERSION% - перед запуском добавьте в PATH:
echo    set "PATH=%PY_BASE_DIR%;%%PATH%%"
echo ========================================
cd /d "%START_DIR%"
exit /b 0


:error
echo.
echo ========================================
echo  BUILD FAILED (errorlevel %errorlevel%)
echo  Смотрите сообщения выше.
echo ========================================
echo.
echo Troubleshooting:
echo  1. Check GCC_DIR (folder with gcc.exe, g++.exe, ninja.exe)
echo  2. Check your internet connection (conda / pip); without conda an installed Python 3.11+
echo     is used ^(or set GLOBALIZER_PYTHON=^<path to python.exe^>^)
echo  3. For MPI install MS-MPI SDK or run: conda install msmpi
echo  4. Delete build_gcc_64\CMakeCache.txt and retry
echo.
cd /d "%START_DIR%"
pause
exit /b 1
