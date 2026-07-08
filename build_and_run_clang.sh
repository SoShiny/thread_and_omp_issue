#!/usr/bin/env bash
# Build and run the reproducer with the system clang++ and LLVM libomp
# (Ubuntu's libomp-dev package).
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BUILD_DIR="$HERE/build-clang"

CLANG_CXX="${CLANG_CXX:-clang++}"
if ! command -v "$CLANG_CXX" >/dev/null; then
    echo "clang++ not found in PATH (set CLANG_CXX to override)" >&2
    exit 1
fi

rm -rf "$BUILD_DIR"
cmake -S "$HERE" -B "$BUILD_DIR" \
    -DCMAKE_CXX_COMPILER="$CLANG_CXX" \
    -DCMAKE_BUILD_TYPE=Release \
    -DOMP_LIBRARY=libomp
cmake --build "$BUILD_DIR" -j

echo
echo "===== System clang++ + LLVM libomp ====="
"$HERE/run_sweep.sh" "$BUILD_DIR/omp_leak_repro"
