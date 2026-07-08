#!/usr/bin/env bash
# Build and run the reproducer for the seven (compiler x omp-runtime)
# combinations that actually produce parallel code, then swap libiomp5.so
# versions at run time to see when the behaviour changes.
#
# The link-time configurations are:
#   native:    g++/gomp     clang++/libomp   icpx/iomp
#   iomp set:  g++/iomp     clang++/iomp     (icpx/iomp reused from native)
#   libomp:    g++/libomp   icpx/libomp      (clang++/libomp reused)
#
# clang++/gomp and icpx/gomp are omitted: modern clang/icpx accept
# -fopenmp=libgomp but emit no parallel codegen, so those combinations run
# serially and add no signal to the reproducer.
#
# Results are streamed to stdout and saved under results/.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RESULTS_DIR="$HERE/results"
BUILD_ROOT="$HERE/build"

GXX="${GXX:-g++}"
CLXX="${CLXX:-clang++}"
ICPX="${ICPX:-/opt/intel/oneapi/2026.1/bin/icpx}"
IOMP_LIB_DIR="${IOMP_LIB_DIR:-/opt/intel/oneapi/2026.1/lib}"

mkdir -p "$RESULTS_DIR" "$BUILD_ROOT"

# Set up the icpx environment (adds oneAPI to PATH, sets INCLUDE, etc.). We do
# this in the current shell so subsequent cmake calls that use icpx pick up its
# headers. setvars.sh trips on `set -u`, so temporarily disable it.
if [[ -f /opt/intel/oneapi/setvars.sh ]]; then
    set +u
    # shellcheck disable=SC1091
    source /opt/intel/oneapi/setvars.sh --force >/dev/null
    set -u
fi

# List of (label, cxx-compiler, omp-runtime) triples to build.
CONFIGS=(
    "gxx-gomp    ${GXX}   gomp"
    "clangxx-libomp ${CLXX} libomp"
    "icpx-iomp   ${ICPX}  iomp"
    "gxx-iomp    ${GXX}   iomp"
    "clangxx-iomp ${CLXX} iomp"
    "gxx-libomp  ${GXX}   libomp"
    "icpx-libomp ${ICPX}  libomp"
)

build_one() {
    local label="$1" cxx="$2" rt="$3"
    local build_dir="$BUILD_ROOT/$label"
    echo "=========================================================="
    echo " BUILD  $label  ($cxx + $rt)"
    echo "=========================================================="
    rm -rf "$build_dir"
    cmake -S "$HERE" -B "$build_dir" \
        -DCMAKE_CXX_COMPILER="$cxx" \
        -DCMAKE_BUILD_TYPE=Release \
        -DOMP_RUNTIME="$rt" \
        -DIOMP_LIB_DIR="$IOMP_LIB_DIR" \
        > "$build_dir.cmake.log" 2>&1 || {
            echo "cmake failed for $label; see $build_dir.cmake.log"; return 1; }
    cmake --build "$build_dir" -j > "$build_dir.build.log" 2>&1 || {
            echo "build failed for $label; see $build_dir.build.log"; return 1; }
    echo "  binary: $build_dir/omp_leak_repro"
}

# Phase 1: build all configurations.
for cfg in "${CONFIGS[@]}"; do
    # shellcheck disable=SC2086
    set -- $cfg
    build_one "$1" "$2" "$3"
done

# Phase 2: run the sweep for every configuration using the linked runtime.
{
    echo "###########################################################"
    echo "# Phase 1: link-time (compiler x runtime) sweep"
    echo "###########################################################"
    for cfg in "${CONFIGS[@]}"; do
        # shellcheck disable=SC2086
        set -- $cfg
        label="$1"; cxx="$2"; rt="$3"
        echo
        echo "===== $label  ($cxx + $rt) ====="
        "$HERE/run_sweep.sh" "$BUILD_ROOT/$label/omp_leak_repro" || \
            echo "  [sweep failed for $label: exit=$?]"
    done
} | tee "$RESULTS_DIR/phase1_native.txt"

# Phase 3: run-time swap of libiomp5 versions.
#
# We pick the icpx/iomp binary as the representative and re-run the sweep with
# each of the bundled libiomp5.so versions injected through LD_PRELOAD. The
# same-behaviour-across-compilers property was already demonstrated in phase 1;
# here we isolate the effect of the runtime version alone.
IOMP_BIN="$BUILD_ROOT/icpx-iomp/omp_leak_repro"
{
    echo "###########################################################"
    echo "# Phase 2: run-time libiomp5.so swap (LD_PRELOAD)"
    echo "# binary: $IOMP_BIN"
    echo "###########################################################"
    for LIB in "$HERE"/iomp_libs/*/libiomp5.so; do
        [[ -f "$LIB" ]] || continue
        VER_TAG=$(basename "$(dirname "$LIB")")
        echo
        echo "===== $VER_TAG :: $LIB ====="
        "$HERE/run_sweep.sh" "$IOMP_BIN" "$LIB" || \
            echo "  [sweep failed for $VER_TAG: exit=$?]"
    done
} | tee "$RESULTS_DIR/phase2_iomp_swap.txt"

echo
echo "Done. Logs saved under $RESULTS_DIR/"
