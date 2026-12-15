# Globalizer: сборка под Linux и macOS

Скрипты лежат в `gen/`, работают на обеих ОС (платформа определяется по `uname`).
Генератор выбирается автоматически: Ninja, если установлен, иначе Unix Makefiles;
на macOS с `--xcode` — Xcode. Каталог сборки в конце открывается через `open`
(macOS) или `xdg-open` (Linux); если xdg-open нет, просто печатается путь.

- `build_test_and_open.sh` — полный цикл. Подтягивает сабмодули (рекурсивно),
  создаёт conda-окружение с Python 3.12 в `build_64/Globalizer_env` (один раз,
  дальше переиспользуется), ставит pip-зависимости из requirements проекта
  и сабмодулей вместе с pybind11, конфигурирует CMake со всеми проектами
  и тестами, собирает решение и Python-модуль, прогоняет модульные тесты
  (`GLOBALIZER_tests`), затем интеграционные через ctest. Сборка идёт
  в `build_64`, бинарники — в `_bin`. По умолчанию Release; в конце
  открывается каталог сборки.
  Аналог `BuildTestAndOpenVS`.
- `configure_no_mp_no_mpi.sh` — только конфигурация без Python/MP/MPI и открытие. Сабмодули подтягиваются без `--recursive`. Не собирает
  и не тестирует, пока не передан `--build` (сборка всегда Release).
  Ключа `--clean` нет — для переконфигурации с нуля удалите `build_64_nmmp`.
  Аналог `build_64_nmmp`.

## Требования

- g++ или clang; на macOS — Xcode Command Line Tools (`xcode-select --install`)
- cmake, git
- ninja — опционально
- conda (Miniconda / Anaconda / Miniforge) — только для `build_test_and_open.sh`

На macOS удобно ставить через Homebrew: `brew install cmake ninja`.

## Пример запуска

```bash
chmod +x gen/build_test_and_open.sh gen/configure_no_mp_no_mpi.sh

./gen/build_test_and_open.sh  
./gen/configure_no_mp_no_mpi.sh  
```

Ключи `build_test_and_open.sh`:

| Ключ | Описание |
|------|----------|
| `--debug` | конфигурация Debug (по умолчанию Release) |
| `--clean` | очистить кэш CMake перед конфигурацией |
| `--notest` | собрать без тестов |
| `--noopen` | не открывать каталог сборки в конце |
| `--jobs N` | число потоков сборки, по умолчанию — по числу ядер |
| `--xcode` | macOS: генератор Xcode и открытие `.xcodeproj` |

Ключи `configure_no_mp_no_mpi.sh`:

| Ключ | Описание |
|------|----------|
| `--build` | собрать после конфигурации (Release) |
| `--noopen` | не открывать каталог сборки |
| `--xcode` | macOS: генератор Xcode и открытие `.xcodeproj` |
| `--jobs N` | потоки сборки при `--build`, по умолчанию — по числу ядер |

Оба скрипта возвращают `0` при успехе и `1` при ошибке.

Например, отладочная сборка в 8 потоков без тестов:
`./gen/build_test_and_open.sh --debug --jobs 8 --notest`

## Примечания

- conda ищется в PATH, затем в `~/miniconda3`, `~/anaconda3`, `~/miniforge3`,
  `/opt/miniconda3`, `/opt/anaconda3`, `/opt/homebrew/anaconda3`,
  `/usr/local/miniconda3`, `/usr/local/anaconda3`.
- Чтобы пересоздать окружение `build_64/Globalizer_env`, удалите каталог.
  При недоступности основных каналов conda скрипт пробует запасные зеркала.
- Скрипты рассчитаны на пакет интеграционных тестов integration_tests/ версии v4 и новее (там раннер корректно работает с кодировкой вывода под ctest).