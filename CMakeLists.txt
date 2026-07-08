cmake_minimum_required(VERSION 3.20)
project(omp_leak_repro CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)

# Independent selection of the OpenMP runtime library.
#   gomp   -> GCC libgomp
#   libomp -> LLVM libomp (Ubuntu libomp-dev)
#   iomp   -> Intel libiomp5 (from ${IOMP_LIB_DIR})
set(OMP_RUNTIME "auto" CACHE STRING "OpenMP runtime library: gomp | libomp | iomp | auto")
set_property(CACHE OMP_RUNTIME PROPERTY STRINGS auto gomp libomp iomp)

set(IOMP_LIB_DIR "/opt/intel/oneapi/2026.1/lib" CACHE PATH
    "Directory containing libiomp5.so used at link time (RPATH is embedded)")

if (OMP_RUNTIME STREQUAL "auto")
    if (CMAKE_CXX_COMPILER_ID STREQUAL "GNU")
        set(OMP_RUNTIME "gomp")
    elseif (CMAKE_CXX_COMPILER_ID STREQUAL "IntelLLVM")
        set(OMP_RUNTIME "iomp")
    else()
        set(OMP_RUNTIME "libomp")
    endif()
endif()

set(OMP_COMPILE_OPTIONS "")
set(OMP_LINK_OPTIONS "")
set(OMP_LINK_DIRS "")
set(OMP_LINK_LIBS "")

if (CMAKE_CXX_COMPILER_ID STREQUAL "GNU")
    # g++ only emits GOMP_* calls, but libomp/libiomp5 both provide a GOMP
    # compatibility layer, so the object can be linked against any of the three
    # runtimes. To keep libgomp from being pulled in implicitly we omit
    # -fopenmp from the link line for the non-gomp variants.
    list(APPEND OMP_COMPILE_OPTIONS -fopenmp)
    if (OMP_RUNTIME STREQUAL "gomp")
        list(APPEND OMP_LINK_OPTIONS -fopenmp)
    elseif (OMP_RUNTIME STREQUAL "libomp")
        list(APPEND OMP_LINK_LIBS omp)
    elseif (OMP_RUNTIME STREQUAL "iomp")
        list(APPEND OMP_LINK_DIRS "${IOMP_LIB_DIR}")
        list(APPEND OMP_LINK_LIBS iomp5)
        list(APPEND OMP_LINK_OPTIONS "-Wl,-rpath,${IOMP_LIB_DIR}")
    else()
        message(FATAL_ERROR "Unknown OMP_RUNTIME=${OMP_RUNTIME}")
    endif()
elseif (CMAKE_CXX_COMPILER_ID STREQUAL "Clang" OR CMAKE_CXX_COMPILER_ID STREQUAL "IntelLLVM")
    # clang++ and icpx both accept -fopenmp=<lib>. -fopenmp=libgomp is
    # rejected here because modern clang/icpx emit no parallel codegen for
    # that combination (parallel regions collapse to a single thread) and
    # such runs add no signal to the reproducer.
    if (OMP_RUNTIME STREQUAL "iomp")
        if (CMAKE_CXX_COMPILER_ID STREQUAL "IntelLLVM")
            list(APPEND OMP_COMPILE_OPTIONS -fiopenmp)
            list(APPEND OMP_LINK_OPTIONS    -fiopenmp)
        else()
            list(APPEND OMP_COMPILE_OPTIONS -fopenmp=libiomp5)
            list(APPEND OMP_LINK_OPTIONS    -fopenmp=libiomp5)
            list(APPEND OMP_LINK_DIRS "${IOMP_LIB_DIR}")
            list(APPEND OMP_LINK_OPTIONS "-Wl,-rpath,${IOMP_LIB_DIR}")
        endif()
    elseif (OMP_RUNTIME STREQUAL "libomp")
        list(APPEND OMP_COMPILE_OPTIONS -fopenmp=libomp)
        list(APPEND OMP_LINK_OPTIONS    -fopenmp=libomp)
    elseif (OMP_RUNTIME STREQUAL "gomp")
        message(FATAL_ERROR
            "OMP_RUNTIME=gomp is not supported with ${CMAKE_CXX_COMPILER_ID}: "
            "-fopenmp=libgomp compiles but emits no parallel codegen.")
    else()
        message(FATAL_ERROR "Unknown OMP_RUNTIME=${OMP_RUNTIME}")
    endif()
else()
    message(FATAL_ERROR "Unsupported compiler: ${CMAKE_CXX_COMPILER_ID}")
endif()

add_executable(omp_leak_repro omp_leak_repro.cpp)
target_compile_options(omp_leak_repro PRIVATE -O2 ${OMP_COMPILE_OPTIONS})
target_compile_definitions(omp_leak_repro PRIVATE
    BUILD_COMPILER="${CMAKE_CXX_COMPILER_ID}"
    BUILD_OMP_RUNTIME="${OMP_RUNTIME}")
target_link_options(omp_leak_repro PRIVATE ${OMP_LINK_OPTIONS})
if (OMP_LINK_DIRS)
    target_link_directories(omp_leak_repro PRIVATE ${OMP_LINK_DIRS})
endif()
target_link_libraries(omp_leak_repro PRIVATE ${OMP_LINK_LIBS} pthread)

message(STATUS "Compiler:      ${CMAKE_CXX_COMPILER_ID} (${CMAKE_CXX_COMPILER})")
message(STATUS "OMP runtime:   ${OMP_RUNTIME}")
message(STATUS "OMP compile:   ${OMP_COMPILE_OPTIONS}")
message(STATUS "OMP link:      ${OMP_LINK_OPTIONS}")
message(STATUS "OMP link dirs: ${OMP_LINK_DIRS}")
message(STATUS "OMP link libs: ${OMP_LINK_LIBS}")
