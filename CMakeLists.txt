cmake_minimum_required(VERSION 3.20)
project(omp_leak_repro CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)

add_executable(omp_leak_repro omp_leak_repro.cpp)
target_compile_options(omp_leak_repro PRIVATE -O2)
target_link_libraries(omp_leak_repro PRIVATE pthread)

# Pick the correct OpenMP flag / runtime for the active compiler.
#   - IntelLLVM (icpx):  -fiopenmp        -> libiomp5
#   - Clang:             -fopenmp=libomp  -> LLVM libomp
#   - GCC:               -fopenmp         -> libgomp
if (CMAKE_CXX_COMPILER_ID STREQUAL "IntelLLVM")
    target_compile_options(omp_leak_repro PRIVATE -fiopenmp)
    target_link_options(omp_leak_repro    PRIVATE -fiopenmp)
elseif (CMAKE_CXX_COMPILER_ID STREQUAL "Clang")
    target_compile_options(omp_leak_repro PRIVATE -fopenmp=libomp)
    target_link_options(omp_leak_repro    PRIVATE -fopenmp=libomp)
elseif (CMAKE_CXX_COMPILER_ID STREQUAL "GNU")
    target_compile_options(omp_leak_repro PRIVATE -fopenmp)
    target_link_options(omp_leak_repro    PRIVATE -fopenmp)
else()
    message(FATAL_ERROR
        "Unsupported compiler ${CMAKE_CXX_COMPILER_ID}. "
        "Use icpx (IntelLLVM), clang++, or g++.")
endif()

message(STATUS "Building omp_leak_repro with ${CMAKE_CXX_COMPILER_ID} "
               "(${CMAKE_CXX_COMPILER})")
