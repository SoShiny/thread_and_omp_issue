#!/usr/bin/env bash
# Build and run the reproducer with GCC (13.3 from /home/aurich/gcc-13.3.0
# if present, otherwise the system g++) and libgomp.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BUILD_DIR="$HERE/build-gcc"

GCC_CXX="${GCC_CXX:-}"
if [[ -z "$GCC_CXX" ]]; then
    if [[ -x /home/aurich/gcc-13.3.0/bin/g++ ]]; then
        GCC_CXX=/home/aurich/gcc-13.3.0/bin/g++
    else
        GCC_CXX=g++
    fi
fi
if ! command -v "$GCC_CXX" >/dev/null && [[ ! -x "$GCC_CXX" ]]; then
    echo "g++ not found (set GCC_CXX to override)" >&2
    exit 1
fi

# If we use a custom GCC install, its libstdc++ must be on LD_LIBRARY_PATH.
GCC_ROOT=$(dirname "$(dirname "$GCC_CXX")")
if [[ -d "$GCC_ROOT/lib64" ]]; then
    export LD_LIBRARY_PATH="$GCC_ROOT/lib64${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
fi

rm -rf "$BUILD_DIR"
cmake -S "$HERE" -B "$BUILD_DIR" \
    -DCMAKE_CXX_COMPILER="$GCC_CXX" \
    -DCMAKE_BUILD_TYPE=Release
cmake --build "$BUILD_DIR" -j

echo
echo "===== GCC ($GCC_CXX) + libgomp ====="
"$HERE/run_sweep.sh" "$BUILD_DIR/omp_leak_repro"
