@echo off
REM ============================================================================
REM  SetupPythonEnv.bat - окружение Python для сборки Globalizer (вызывается из StartVS*.bat).
REM
REM    call "%~dp0SetupPythonEnv.bat" "<папка окружения>" [requirements.txt ...]
REM
REM  Порядок:
REM    1. Окружение уже есть и работает (python.exe - conda, Scripts\python.exe - venv) -
REM       используется как есть (без сети).
REM    2. Иначе conda: из PATH, по CONDA_EXE или в стандартных папках установки
REM       (miniconda3, anaconda3, miniforge3, mambaforge - в профиле, LOCALAPPDATA,
REM       ProgramData, C:\) - conda create python=%GLOBALIZER_PY_VER% (3.12 по умолчанию;
REM       каналы по умолчанию, затем зеркала).
REM    3. Иначе установленный Python 3.11 или новее: GLOBALIZER_PYTHON, py-лаунчер
REM       (GLOBALIZER_PY_VER, затем 3.12, 3.13, 3.14, 3.11), python из PATH (кроме заглушки
REM       Microsoft Store),
REM       стандартные папки установки - python -m venv.
REM    4. Пакеты: python -m pip install -r <requirements> (только существующие файлы).
REM
REM  Результат (переменные вызывающего скрипта):
REM    PY_EXE      - интерпретатор окружения;
REM    PY_ENV_DIR  - папка окружения;
REM    PY_ENV_KIND - conda | venv;
REM    PY_VERSION  - версия Python окружения (3.12);
REM    PY_BASE_DIR - базовая установка Python (sys.base_prefix: там pythonXY.dll; у conda -
REM                  само окружение);
REM    PY_CONDA_BAT - condabin\conda.bat найденной conda (пусто, если conda нет).
REM  Код возврата: 0 - окружение готово (ошибки pip - предупреждение), 1 - Python не найден.
REM  Переменные: GLOBALIZER_PYTHON - python.exe для venv (если conda нет или не нужна);
REM              GLOBALIZER_NO_CONDA=1 - не искать conda;
REM              GLOBALIZER_PY_VER - версия Python для conda и предпочтительная для py-лаунчера.
REM ============================================================================
setlocal EnableExtensions EnableDelayedExpansion

set "ENV_DIR=%~f1"
if "%ENV_DIR%"=="" (
    echo [ERROR] SetupPythonEnv.bat: environment folder is not given.
    endlocal & exit /b 1
)
shift
set "REQS="
:collect_reqs
if "%~1"=="" goto reqs_done
if exist "%~f1" (
    set "REQS=!REQS! -r "%~f1""
) else (
    echo [WARNING] %~1 not found - skipped.
)
shift
goto collect_reqs
:reqs_done

set "PY_EXE="
set "KIND="
set "WANT_VER=%GLOBALIZER_PY_VER%"
if not defined WANT_VER set "WANT_VER=3.12"

REM --- 1. готовое окружение ---------------------------------------------------------
if exist "%ENV_DIR%\python.exe" call :check_python "%ENV_DIR%\python.exe" && (
    set "PY_EXE=%ENV_DIR%\python.exe" & set "KIND=conda"
)
if not defined PY_EXE if exist "%ENV_DIR%\Scripts\python.exe" call :check_python "%ENV_DIR%\Scripts\python.exe" && (
    set "PY_EXE=%ENV_DIR%\Scripts\python.exe" & set "KIND=venv"
)
if defined PY_EXE (
    echo [OK] Existing Python environment: !ENV_DIR! ^(!KIND!^)
    set "CONDA_BAT="
    if not "%GLOBALIZER_NO_CONDA%"=="1" call :find_conda
    goto packages
)
if exist "%ENV_DIR%" (
    echo [Info] %ENV_DIR% exists but has no working Python 3.11+ - it is recreated.
    rmdir /s /q "%ENV_DIR%"
)

REM --- 2. conda ---------------------------------------------------------------------
set "CONDA_BAT="
if not "%GLOBALIZER_NO_CONDA%"=="1" call :find_conda
if defined CONDA_BAT (
    echo [Conda] !CONDA_BAT!
    for %%S in (default yandex aliyun tsinghua) do (
        if not defined PY_EXE (
            call :conda_create %%S
            if exist "%ENV_DIR%\python.exe" call :check_python "%ENV_DIR%\python.exe" && (
                set "PY_EXE=%ENV_DIR%\python.exe" & set "KIND=conda"
                echo [OK] Conda environment created from %%S
            )
        )
    )
    if not defined PY_EXE (
        echo [WARNING] conda could not create the environment ^(internet?^) - trying an installed Python.
        if exist "%ENV_DIR%" rmdir /s /q "%ENV_DIR%"
    )
) else (
    echo [Info] conda not found - using an installed Python ^(venv^).
)
if defined PY_EXE goto packages

REM --- 3. установленный Python -> venv ------------------------------------------------
set "BASE_PY="
call :find_python
if not defined BASE_PY (
    echo [ERROR] Neither conda nor Python 3.11+ found. Install Miniconda/Miniforge or Python 3.12
    echo         ^(https://www.python.org/downloads/^), or set GLOBALIZER_PYTHON=^<path to python.exe^>.
    endlocal & exit /b 1
)
echo [Python] !BASE_PY! - creating venv %ENV_DIR%
"!BASE_PY!" -m venv "%ENV_DIR%"
if errorlevel 1 (
    echo [ERROR] python -m venv failed.
    endlocal & exit /b 1
)
call :check_python "%ENV_DIR%\Scripts\python.exe" || (
    echo [ERROR] venv %ENV_DIR% has no working python.exe.
    endlocal & exit /b 1
)
set "PY_EXE=%ENV_DIR%\Scripts\python.exe"
set "KIND=venv"

REM --- 4. пакеты ------------------------------------------------------------------------
:packages
REM conda без activate: DLL окружения (ssl для pip) - через PATH
if /i "%KIND%"=="conda" set "PATH=%ENV_DIR%;%ENV_DIR%\Library\bin;%ENV_DIR%\Scripts;%PATH%"
if /i "%KIND%"=="venv" set "PATH=%ENV_DIR%\Scripts;%PATH%"
for /f "delims=" %%V in ('call "!PY_EXE!" -c "import sys; print(sys.version.split()[0])"') do echo [Python] %%V: !PY_EXE!
if defined REQS (
    "!PY_EXE!" -m pip install --timeout 60 --retries 2 !REQS!
    if errorlevel 1 echo [WARNING] Some packages may have failed to install ^(internet?^). Continuing...
)
set "VERSION="
set "BASE_DIR="
for /f "delims=" %%V in ('call "!PY_EXE!" -c "import sys; print(*sys.version_info[:2], sep=chr(46))"') do set "VERSION=%%V"
for /f "delims=" %%B in ('call "!PY_EXE!" -c "import sys; print(sys.base_prefix)"') do set "BASE_DIR=%%B"
endlocal & set "PY_EXE=%PY_EXE%" & set "PY_ENV_DIR=%ENV_DIR%" & set "PY_ENV_KIND=%KIND%" & set "PY_VERSION=%VERSION%" & set "PY_BASE_DIR=%BASE_DIR%" & set "PY_CONDA_BAT=%CONDA_BAT%" & set "PATH=%PATH%" & exit /b 0


REM ============================================================================
REM  :check_python <python.exe> - 0, если запускается и версия 3.11 или новее
REM ============================================================================
:check_python
if not exist "%~1" exit /b 1
"%~1" -c "import sys; sys.exit(0 if sys.version_info >= (3, 11) else 1)" >nul 2>&1
exit /b %errorlevel%

REM ============================================================================
REM  :find_conda - CONDA_BAT (condabin\conda.bat)
REM ============================================================================
:find_conda
for /f "delims=" %%C in ('where conda.bat 2^>nul') do if not defined CONDA_BAT set "CONDA_BAT=%%~fC"
if not defined CONDA_BAT for /f "delims=" %%C in ('where conda 2^>nul') do (
    if not defined CONDA_BAT if /i "%%~xC"==".bat" set "CONDA_BAT=%%~fC"
    if not defined CONDA_BAT if exist "%%~dpC..\condabin\conda.bat" for %%D in ("%%~dpC..\condabin\conda.bat") do set "CONDA_BAT=%%~fD"
)
if not defined CONDA_BAT if defined CONDA_EXE if exist "%CONDA_EXE%" (
    for %%D in ("%CONDA_EXE%\..\..\condabin\conda.bat") do if exist "%%~fD" set "CONDA_BAT=%%~fD"
)
if defined CONDA_BAT exit /b 0
for %%P in ("%USERPROFILE%\miniconda3" "%USERPROFILE%\anaconda3" "%USERPROFILE%\miniforge3" "%USERPROFILE%\mambaforge" "%LOCALAPPDATA%\miniconda3" "%LOCALAPPDATA%\anaconda3" "%LOCALAPPDATA%\miniforge3" "%ProgramData%\miniconda3" "%ProgramData%\anaconda3" "%ProgramData%\Anaconda3" "%ProgramData%\miniforge3" "C:\miniconda3" "C:\anaconda3" "C:\miniforge3" "C:\tools\miniconda3" "C:\tools\anaconda3") do (
    if not defined CONDA_BAT if exist "%%~P\condabin\conda.bat" set "CONDA_BAT=%%~P\condabin\conda.bat"
)
exit /b 0

REM ============================================================================
REM  :conda_create <default|yandex|aliyun|tsinghua>
REM ============================================================================
:conda_create
echo.
echo [Attempt] conda create from: %~1
if /i "%~1"=="default" call "%CONDA_BAT%" create -p "%ENV_DIR%" python=%WANT_VER% -y
if /i "%~1"=="yandex" call "%CONDA_BAT%" create -p "%ENV_DIR%" --override-channels ^
    -c https://mirrors.yandex.ru/mirrors/anaconda/cloud/conda-forge/ ^
    -c https://mirrors.yandex.ru/mirrors/anaconda/pkgs/main/ python=%WANT_VER% -y
if /i "%~1"=="aliyun" call "%CONDA_BAT%" create -p "%ENV_DIR%" --override-channels ^
    -c https://mirrors.aliyun.com/anaconda/pkgs/main/ ^
    -c https://mirrors.aliyun.com/anaconda/pkgs/free/ python=%WANT_VER% -y
if /i "%~1"=="tsinghua" call "%CONDA_BAT%" create -p "%ENV_DIR%" --override-channels ^
    -c https://mirrors.tuna.tsinghua.edu.cn/anaconda/pkgs/main/ ^
    -c https://mirrors.tuna.tsinghua.edu.cn/anaconda/pkgs/free/ python=%WANT_VER% -y
exit /b 0

REM ============================================================================
REM  :find_python - BASE_PY: установленный Python 3.11+ (не из окружения ENV_DIR)
REM ============================================================================
:find_python
if defined GLOBALIZER_PYTHON (
    call :check_python "%GLOBALIZER_PYTHON%" && set "BASE_PY=%GLOBALIZER_PYTHON%" && exit /b 0
    echo [WARNING] GLOBALIZER_PYTHON=%GLOBALIZER_PYTHON% is not a working Python 3.11+ - ignored.
)
REM py-лаунчер: предпочтительно 3.12 (как у conda), затем более новые, затем 3.11
where py >nul 2>&1
if not errorlevel 1 (
    for %%V in (%WANT_VER% 3.12 3.13 3.14 3.11 3) do (
        if not defined BASE_PY (
            for /f "delims=" %%E in ('py -%%V -c "import sys; print(sys.executable)" 2^>nul') do (
                if not defined BASE_PY call :check_python "%%E" && set "BASE_PY=%%E"
            )
        )
    )
)
if defined BASE_PY exit /b 0
REM python из PATH (WindowsApps\python.exe - заглушка Microsoft Store, не Python)
for /f "delims=" %%E in ('where python 2^>nul') do (
    if not defined BASE_PY (
        echo %%E | findstr /i /c:"WindowsApps" >nul
        if errorlevel 1 call :check_python "%%E" && set "BASE_PY=%%E"
    )
)
if defined BASE_PY exit /b 0
REM стандартные папки установки python.org
for %%R in ("%LOCALAPPDATA%\Programs\Python" "%ProgramFiles%\Python" "%ProgramFiles%" "C:") do (
    for %%V in (312 313 314 311) do (
        if not defined BASE_PY if exist "%%~R\Python%%V\python.exe" call :check_python "%%~R\Python%%V\python.exe" && set "BASE_PY=%%~R\Python%%V\python.exe"
    )
)
exit /b 0
