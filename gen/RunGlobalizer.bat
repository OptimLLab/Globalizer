@echo off
REM ============================================================================
REM  RunGlobalizer.bat - запуск уже собранного Globalizer на компьютере, где нет ни
REM  Visual Studio, ни conda, ни MPI (сборка - gen\StartVS-no_mp-No_MPI.bat и сборка
REM  решения в Visual Studio в конфигурации Release на другом компьютере; папка Globalizer
REM  скопирована целиком, вместе с _bin и build_64\Globalizer_env).
REM
REM  Использование:
REM    gen\RunGlobalizer.bat                          - список программ и примеры
REM    gen\RunGlobalizer.bat <программа> [ключи]      - программа из _bin (.exe можно не писать)
REM    gen\RunGlobalizer.bat [ключи Globalizer]       - GlobalizerMain.exe с этими ключами
REM    gen\RunGlobalizer.bat python <скрипт.py> [...] - Python окружения (PYGlobalizer, примеры)
REM
REM  Примеры:
REM    gen\RunGlobalizer.bat -lib rastrigin.dll -N 2 -r 3.5 -E 0.01
REM    gen\RunGlobalizer.bat GlobalizerSampleMain
REM    gen\RunGlobalizer.bat python examples\example_optimize_interface.py
REM
REM  Что делает:
REM    * окружение Python - build_64\Globalizer_env (другое - GLOBALIZER_ENV): conda-окружение
REM      переносимо (PYTHONHOME = окружение); venv - только если на компьютере есть его
REM      базовый Python (home в pyvenv.cfg);
REM    * PATH - _bin, окружение (python3XX.dll, vcruntime140.dll, msvcp140.dll), Library\bin;
REM      PYTHONPATH - _bin, PYGlobalizer, third_party\Problems\Problems;
REM    * проверяет библиотеки времени выполнения: Release-сборке нужны vcruntime140.dll,
REM      msvcp140.dll (есть в conda-окружении) и vcomp140.dll (OpenMP; System32 - Visual C++
REM      Redistributable, _bin или копия в окружении, например sklearn\.libs). Debug-сборке
REM      (имена *_d.exe) нужны отладочные библиотеки, которые есть только с Visual Studio.
REM  Рабочая папка программ из _bin - _bin (там библиотеки задач для -lib); Python-скрипт
REM  запускается из текущей папки.
REM ============================================================================
setlocal EnableExtensions EnableDelayedExpansion

for %%I in ("%~dp0..") do set "ROOT_DIR=%%~fI"
set "START_DIR=%cd%"
set "BIN_DIR=%ROOT_DIR%\_bin"
if defined GLOBALIZER_ENV (set "ENV_DIR=%GLOBALIZER_ENV%") else (set "ENV_DIR=%ROOT_DIR%\build_64\Globalizer_env")
for %%I in ("%ENV_DIR%") do set "ENV_DIR=%%~fI"

if not exist "%BIN_DIR%\" (
    echo [ERROR] %BIN_DIR% not found: build Globalizer first ^(gen\StartVS-no_mp-No_MPI.bat, Release^).
    goto fail
)

REM --- программа ---------------------------------------------------------------------
set "PROG="
set "MODE=exe"
set "ARGS="
if /i "%~1"=="python" (
    set "MODE=python"
    goto take_args_from_2
)
if "%~1"=="" goto usage
set "FIRST=%~1"
if /i "%~x1"==".exe" if exist "%BIN_DIR%\%~nx1" set "PROG=%~nx1"
if not defined PROG if exist "%BIN_DIR%\%FIRST%.exe" set "PROG=%FIRST%.exe"
if defined PROG goto take_args_from_2
REM не ключ (без "-") - имя программы, которой нет
if not "%FIRST:~0,1%"=="-" (
    echo [ERROR] Program %FIRST% not found in %BIN_DIR%. Programs:
    for %%F in ("%BIN_DIR%\*.exe") do echo   %%~nxF
    goto fail
)
REM первый аргумент - ключ Globalizer: GlobalizerMain
call :pick_program GlobalizerMain
if not defined PROG goto no_program
goto take_args_from_1

:take_args_from_2
shift
:take_args_from_1
if "%~1"=="" goto args_done
set ARGS=!ARGS! %1
shift
goto take_args_from_1
:args_done

if "%MODE%"=="exe" if not defined PROG goto no_program

REM --- Python окружения ----------------------------------------------------------------
set "PY_EXE="
set "PY_HOME="
if exist "%ENV_DIR%\python.exe" (
    REM conda: окружение самодостаточно
    set "PY_EXE=%ENV_DIR%\python.exe"
    set "PY_HOME=%ENV_DIR%"
    set "PATH=%ENV_DIR%;%ENV_DIR%\Library\bin;%ENV_DIR%\DLLs;%ENV_DIR%\Scripts;!PATH!"
) else if exist "%ENV_DIR%\pyvenv.cfg" (
    REM venv: стандартная библиотека и python3XX.dll - в базовом Python (home)
    for /f "tokens=1,* delims==" %%A in ('findstr /b /i "home" "%ENV_DIR%\pyvenv.cfg"') do (
        set "VHOME=%%B"
        for /f "tokens=* delims= " %%H in ("!VHOME!") do set "PY_HOME=%%H"
    )
    if not exist "!PY_HOME!\python.exe" (
        echo [ERROR] %ENV_DIR% is a venv of !PY_HOME!, which is not on this computer.
        echo         A venv cannot be copied to another computer: build with a conda environment
        echo         ^(gen\StartVS-no_mp-No_MPI.bat finds conda^) or install that Python here.
        goto fail
    )
    set "PY_EXE=%ENV_DIR%\Scripts\python.exe"
    set "PATH=!PY_HOME!;!PY_HOME!\DLLs;%ENV_DIR%\Scripts;!PATH!"
    set "PYTHONPATH=%ENV_DIR%\Lib\site-packages;!PYTHONPATH!"
)
if defined PY_HOME (
    set "PYTHONHOME=!PY_HOME!"
    echo [Python] !PY_EXE!
) else (
    echo [WARNING] Python environment %ENV_DIR% not found - problems in Python and plots will not work.
    if "%MODE%"=="python" goto fail
)
set "PATH=%BIN_DIR%;!PATH!"
set "PYTHONPATH=%BIN_DIR%;%ROOT_DIR%\PYGlobalizer;%ROOT_DIR%\third_party\Problems\Problems;!PYTHONPATH!"
set "PYTHONNOUSERSITE=1"

REM --- библиотеки времени выполнения ---------------------------------------------------
if "%MODE%"=="exe" (
    set "IS_DEBUG=0"
    if /i "!PROG:~-6!"=="_d.exe" set "IS_DEBUG=1"
    if "!IS_DEBUG!"=="1" (
        call :find_dll ucrtbased.dll
        if not defined FOUND (
            echo [ERROR] !PROG! is a Debug build: it needs the debug C++ runtime ^(ucrtbased.dll,
            echo         vcruntime140d.dll^), which exists only with Visual Studio. Build the
            echo         Release configuration on the build computer and copy _bin again.
            goto fail
        )
    ) else (
        for %%D in (vcruntime140.dll vcruntime140_1.dll msvcp140.dll) do (
            call :find_dll %%D
            if not defined FOUND (
                echo [ERROR] %%D not found: install Microsoft Visual C++ Redistributable 2015-2022 x64
                echo         ^(vc_redist.x64.exe^) or copy %%D into %BIN_DIR%.
                goto fail
            )
        )
        call :find_dll vcomp140.dll
        if not defined FOUND (
            REM OpenMP: копия в окружении Python (например sklearn\.libs) - её папку в PATH
            for /f "delims=" %%F in ('dir /b /s "%ENV_DIR%\vcomp140.dll" 2^>nul') do if not defined FOUND (
                set "FOUND=%%~dpF"
                set "PATH=!PATH!;%%~dpF"
                echo [Info] vcomp140.dll ^(OpenMP^) from %%~dpF
            )
        )
        if not defined FOUND (
            echo [ERROR] vcomp140.dll ^(OpenMP runtime^) not found: install Microsoft Visual C++
            echo         Redistributable 2015-2022 x64 ^(vc_redist.x64.exe^) or copy vcomp140.dll
            echo         into %BIN_DIR% ^(on the build computer it is in
            echo         Visual Studio\...\VC\Redist\MSVC\^<version^>\x64\Microsoft.VC*.OpenMP^).
            goto fail
        )
    )
)

REM --- запуск ---------------------------------------------------------------------------
if "%MODE%"=="python" (
    echo "!PY_EXE!"!ARGS!
    "!PY_EXE!"!ARGS!
) else (
    cd /d "%BIN_DIR%"
    echo !PROG!!ARGS!
    "%BIN_DIR%\!PROG!"!ARGS!
)
set "RC=!errorlevel!"
REM 0xC0000135 (STATUS_DLL_NOT_FOUND) / 0xC000007B (не та разрядность DLL): программа не запустилась
if "!RC!"=="-1073741515" (
    echo [ERROR] !PROG! did not start: a DLL is missing. A build with Python ^(GLOBALIZER_PYTHON=ON^)
    echo         needs python3XX.dll of the environment %ENV_DIR%; check that the environment was
    echo         copied together with _bin ^(or set GLOBALIZER_ENV^).
)
if "!RC!"=="-1073741701" echo [ERROR] !PROG! did not start: a DLL of the wrong bitness ^(32/64^) was found in PATH.
cd /d "%START_DIR%"
endlocal & exit /b %RC%


REM ============================================================================
:usage
echo Globalizer: %BIN_DIR%
echo Python environment: %ENV_DIR%
echo.
echo Usage:
echo   gen\RunGlobalizer.bat ^<program^> [Globalizer keys]   - program from _bin
echo   gen\RunGlobalizer.bat [Globalizer keys]             - GlobalizerMain.exe
echo   gen\RunGlobalizer.bat python ^<script.py^> [args]     - Python of the environment
echo Examples:
echo   gen\RunGlobalizer.bat -lib rastrigin.dll -N 2 -r 3.5 -E 0.01
echo   gen\RunGlobalizer.bat GlobalizerSampleMain
echo   gen\RunGlobalizer.bat python examples\example_optimize_interface.py
echo.
echo Programs in _bin:
for %%F in ("%BIN_DIR%\*.exe") do echo   %%~nxF
endlocal & exit /b 0

:no_program
echo [ERROR] GlobalizerMain.exe not found in %BIN_DIR%: build the Release configuration
echo         ^(gen\StartVS-no_mp-No_MPI.bat, then Release in Visual Studio^), or give a program name.
goto fail

:fail
cd /d "%START_DIR%"
endlocal & exit /b 1

REM ============================================================================
REM  :pick_program <имя> - PROG: Release (<имя>.exe), иначе Debug (<имя>_d.exe)
REM ============================================================================
:pick_program
if exist "%BIN_DIR%\%~1.exe" (set "PROG=%~1.exe" & exit /b 0)
if exist "%BIN_DIR%\%~1_d.exe" (set "PROG=%~1_d.exe" & exit /b 0)
exit /b 0

REM ============================================================================
REM  :find_dll <имя> - FOUND: папка, где Windows найдёт DLL (папка программы, System32, PATH)
REM ============================================================================
:find_dll
set "FOUND="
if exist "%BIN_DIR%\%~1" (set "FOUND=%BIN_DIR%" & exit /b 0)
if exist "%SystemRoot%\System32\%~1" (set "FOUND=%SystemRoot%\System32" & exit /b 0)
for %%P in ("%~1") do if not "%%~$PATH:P"=="" set "FOUND=%%~dp$PATH:P"
exit /b 0
