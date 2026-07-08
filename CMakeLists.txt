cmake_minimum_required(VERSION 3.20)
project(omp_leak_repro CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)

add_executable(omp_leak_repro omp_leak_repro.cpp)

if (NOT MSVC)
    target_compile_options(omp_leak_repro PRIVATE -O2)
    target_link_libraries(omp_leak_repro PRIVATE pthread)
else()
    target_compile_options(omp_leak_repro PRIVATE /O2 /EHsc)
endif()

# Pick the correct OpenMP flag / runtime for the active compiler.
#   - IntelLLVM (icpx):  -fiopenmp                    -> libiomp5
#   - Clang:             -fopenmp=libomp              -> LLVM libomp
#   - GCC:               -fopenmp                     -> libgomp
#   - MSVC cl.exe:       /openmp:llvm + libiomp5md    -> Intel libiomp5md.dll
#     (MSVC's /openmp:llvm emits LLVM-libomp-ABI __kmpc_* calls; Intel's
#      libiomp5md exports the same ABI, so it can be substituted for MSVC's
#      libomp140.x86_64.dll at link and load time.)
if (CMAKE_CXX_COMPILER_ID STREQUAL "IntelLLVM")
    target_compile_options(omp_leak_repro PRIVATE -fiopenmp)
    target_link_options(omp_leak_repro    PRIVATE -fiopenmp)
elseif (CMAKE_CXX_COMPILER_ID STREQUAL "Clang")
    target_compile_options(omp_leak_repro PRIVATE -fopenmp=libomp)
    target_link_options(omp_leak_repro    PRIVATE -fopenmp=libomp)
elseif (CMAKE_CXX_COMPILER_ID STREQUAL "GNU")
    target_compile_options(omp_leak_repro PRIVATE -fopenmp)
    target_link_options(omp_leak_repro    PRIVATE -fopenmp)
elseif (MSVC)
    if (NOT IOMP_LIB)
        message(FATAL_ERROR
            "MSVC build requires -DIOMP_LIB=<path to libiomp5md.lib> "
            "(and typically -DIOMP_INCLUDE=<Intel omp.h dir>).")
    endif()
    target_compile_options(omp_leak_repro PRIVATE /openmp:llvm)
    # Intel's omp.h (if provided) takes precedence over MSVC's, so we skip
    # the vcomp #pragma comment(lib, ...) in MSVC's omp.h.
    if (IOMP_INCLUDE)
        target_include_directories(omp_leak_repro BEFORE PRIVATE "${IOMP_INCLUDE}")
    endif()
    # Prevent auto-linking of MSVC's OpenMP runtimes so libiomp5md is the
    # only OpenMP DLL resolved at load time.
    target_link_options(omp_leak_repro PRIVATE
        /nodefaultlib:vcomp
        /nodefaultlib:vcompd
        /nodefaultlib:libomp140.x86_64.lib
        /nodefaultlib:libomp140d.x86_64.lib)
    target_link_libraries(omp_leak_repro PRIVATE "${IOMP_LIB}")
else()
    message(FATAL_ERROR
        "Unsupported compiler ${CMAKE_CXX_COMPILER_ID}. "
        "Use icpx (IntelLLVM), clang++, g++, or MSVC cl.exe.")
endif()

message(STATUS "Building omp_leak_repro with ${CMAKE_CXX_COMPILER_ID} "
               "(${CMAKE_CXX_COMPILER})")
