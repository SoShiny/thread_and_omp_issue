#!/usr/bin/env bash
# Build the reproducer with icpx from oneAPI 2026.1, then run it twice at
# OMP_NUM_THREADS=4:
#   (a) against the libiomp5 shipped in oneAPI 2025.0.0 -> no leak
#   (b) against the libiomp5 shipped in oneAPI 2026.1   -> leak
#
# We swap between them purely with LD_LIBRARY_PATH; readelf -d on the built
# binary shows DT_NEEDED "libiomp5.so" and no RPATH/RUNPATH, so the loader
# picks up whichever libiomp5.so we prepend first.
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ICPX="${ICPX:-/opt/intel/oneapi/2026.1/bin/icpx}"

if [[ ! -x "$ICPX" ]]; then
    echo "icpx not found at $ICPX (override with ICPX=/path/to/icpx)" >&2
    exit 1
fi

# Source setvars for icpx headers/libs; it trips on `set -u`.
if [[ -f /opt/intel/oneapi/setvars.sh ]]; then
    set +u
    # shellcheck disable=SC1091
    source /opt/intel/oneapi/setvars.sh --force >/dev/null
    set -u
fi

BUILD="$HERE/build"
rm -rf "$BUILD"
cmake -S "$HERE" -B "$BUILD" -DCMAKE_CXX_COMPILER="$ICPX" -DCMAKE_BUILD_TYPE=Release >/dev/null
cmake --build "$BUILD" -j >/dev/null
BIN="$BUILD/omp_leak_repro"

run_with() {
    local tag="$1" dir="$2"
    echo "===== $tag :: $dir/libiomp5.so ====="
    strings "$dir/libiomp5.so" | grep -m1 "OMP version:" | sed 's/^/  /'
    OMP_NUM_THREADS=4 LD_LIBRARY_PATH="$dir:${LD_LIBRARY_PATH:-}" "$BIN"
    echo
}

run_with "oneAPI-2025.0.0 (expected: no leak)" "$HERE/iomp_libs/oneAPI-2025.0.0"
run_with "oneAPI-2026.1  (expected: leak)"    "$HERE/iomp_libs/oneAPI-2026.1"
