cmake_minimum_required(VERSION 3.20)
project(omp_leak_repro CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)

# Pick the correct OpenMP flavour based on the compiler in use.
# - icpx      -> -fiopenmp, links libiomp5
# - clang++   -> -fopenmp=libomp (LLVM libomp) OR -fopenmp=libiomp5 (Intel)
# - g++       -> -fopenmp, links libgomp
if (CMAKE_CXX_COMPILER_ID STREQUAL "IntelLLVM")
    set(OMP_COMPILE_OPTIONS -fiopenmp)
    set(OMP_LINK_OPTIONS    -fiopenmp)
elseif (CMAKE_CXX_COMPILER_ID STREQUAL "Clang")
    # Default LLVM libomp. To force Intel libiomp5, pass
    #   -DOMP_LIBRARY=libiomp5 to cmake.
    set(OMP_LIBRARY "libomp" CACHE STRING "OpenMP library flavour for clang")
    set(OMP_COMPILE_OPTIONS -fopenmp=${OMP_LIBRARY})
    set(OMP_LINK_OPTIONS    -fopenmp=${OMP_LIBRARY})
elseif (CMAKE_CXX_COMPILER_ID STREQUAL "GNU")
    set(OMP_COMPILE_OPTIONS -fopenmp)
    set(OMP_LINK_OPTIONS    -fopenmp)
else()
    message(FATAL_ERROR "Unsupported compiler: ${CMAKE_CXX_COMPILER_ID}")
endif()

add_executable(omp_leak_repro omp_leak_repro.cpp)
target_compile_options(omp_leak_repro PRIVATE -O2 ${OMP_COMPILE_OPTIONS})
target_link_options   (omp_leak_repro PRIVATE ${OMP_LINK_OPTIONS})
target_link_libraries (omp_leak_repro PRIVATE pthread)

message(STATUS "Compiler:        ${CMAKE_CXX_COMPILER_ID} (${CMAKE_CXX_COMPILER})")
message(STATUS "OMP compile:     ${OMP_COMPILE_OPTIONS}")
message(STATUS "OMP link:        ${OMP_LINK_OPTIONS}")
