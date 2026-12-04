set(PROJECT_NAME_STR GLOBALIZER_tests)
project (${PROJECT_NAME_STR})

set(TESTS_OUTPUT_DIRECTORY ${GLOBALIZER_OUTPUT_DIRECTORY})

include_directories(${GLOBALIZER_COMMON_SRC_DIR})
file(GLOB SRC_FILES ${CMAKE_CURRENT_SOURCE_DIR}/src/*.cpp ${CMAKE_CURRENT_SOURCE_DIR}/src/*.h)

set(TESTDATA_BIN_PATH ${TESTS_OUTPUT_DIRECTORY})
set(TESTDATA_PATH ${CMAKE_CURRENT_SOURCE_DIR}/data)
configure_file(${CMAKE_CURRENT_SOURCE_DIR}/templates/gtest_config.h.in ${CMAKE_CURRENT_BINARY_DIR}/config/test_config.h)
include_directories(${CMAKE_CURRENT_BINARY_DIR}/config)

include_directories(${PROJECT_SOURCE_DIR}/third_party/gtest/googletest/include)


add_executable(${PROJECT_NAME_STR} ${SRC_FILES})
if(TARGET gklsC_mco)
  add_dependencies(${PROJECT_NAME_STR} gklsC_mco)
  target_compile_definitions(${PROJECT_NAME_STR} PRIVATE GKLS_MCO_LIBRARY="$<TARGET_FILE:gklsC_mco>")
endif()
set_target_properties(${PROJECT_NAME_STR} PROPERTIES RUNTIME_OUTPUT_DIRECTORY ${TESTS_OUTPUT_DIRECTORY})

# --- Диагностика памяти для тестов ---
option(GLOBALIZER_TESTS_ASAN "Build tests with AddressSanitizer" OFF)
if (GLOBALIZER_TESTS_ASAN)
  message(STATUS "[tests] AddressSanitizer ENABLED")
  if (MSVC)
    target_compile_options(${PROJECT_NAME_STR} PRIVATE /fsanitize=address /Zi)
    target_link_options(${PROJECT_NAME_STR} PRIVATE /INCREMENTAL:NO)
  else()
    target_compile_options(${PROJECT_NAME_STR} PRIVATE -fsanitize=address -fno-omit-frame-pointer -g)
    target_link_options(${PROJECT_NAME_STR} PRIVATE -fsanitize=address)
  endif()
endif()

set_target_properties(${PROJECT_NAME_STR} PROPERTIES RUNTIME_OUTPUT_DIRECTORY ${TESTS_OUTPUT_DIRECTORY})
target_link_libraries(${PROJECT_NAME_STR}
  ${GLOBALIZER_LIB_NAME}
  ${GLOBALIZER_MPI_LIB}
  ${GLOBALIZER_MPFR_LIB}
  ${GLOBALIZER_MPIR_LIB}
  # Solver -> Plotters использует Python C-API (при USE_PYTHON); пусто без Python.
  ${Python_LIBRARIES}
  gtest)

if(CMAKE_CXX_COMPILER_ID MATCHES "GNU" AND MINGW)
  # В MinGW нет libdl.
  set_target_properties(${PROJECT_NAME_STR} PROPERTIES LINK_FLAGS "-lm -lpthread")
elseif(CMAKE_CXX_COMPILER_ID MATCHES "GNU")
  set_target_properties(${PROJECT_NAME_STR} PROPERTIES LINK_FLAGS "-lm -Wl,--no-as-needed -ldl -lpthread")
endif()

add_test(all_tests ${TESTS_OUTPUT_DIRECTORY}/${PROJECT_NAME_STR})

# Тесты линкуются с Python (через Solver -> Plotters): на Windows для запуска
# нужна pythonXY.dll, она лежит рядом с интерпретатором.
set(_tests_path_mod "")
if (WIN32 AND Python_EXECUTABLE)
  get_filename_component(_tests_python_dir "${Python_EXECUTABLE}" DIRECTORY)
  list(APPEND _tests_path_mod "PATH=path_list_prepend:${_tests_python_dir}")
endif()
# Сборка с MPI: impi.dll / msmpi.dll лежат рядом с mpiexec
if (WIN32 AND GLOBALIZER_USE_MPI AND MPIEXEC_EXECUTABLE)
  get_filename_component(_tests_mpi_dir "${MPIEXEC_EXECUTABLE}" DIRECTORY)
  list(APPEND _tests_path_mod "PATH=path_list_prepend:${_tests_mpi_dir}")
endif()
if (_tests_path_mod)
  set_tests_properties(all_tests PROPERTIES ENVIRONMENT_MODIFICATION "${_tests_path_mod}")
endif()