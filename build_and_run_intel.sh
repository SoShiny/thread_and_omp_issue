#!/usr/bin/env bash
# Build and run the reproducer with the Intel oneAPI 2026.1 toolchain
# (icpx + libiomp5 from /opt/intel/oneapi).
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BUILD_DIR="$HERE/build-intel"
SETVARS="${ONEAPI_SETVARS:-/opt/intel/oneapi/setvars.sh}"

if [[ ! -f "$SETVARS" ]]; then
    echo "oneAPI setvars.sh not found at $SETVARS" >&2
    exit 1
fi

# oneapi-vars.sh trips 'set -u'.
set +u
# shellcheck disable=SC1090
source "$SETVARS" --force >/dev/null
set -u

rm -rf "$BUILD_DIR"
cmake -S "$HERE" -B "$BUILD_DIR" \
    -DCMAKE_CXX_COMPILER=icpx \
    -DCMAKE_BUILD_TYPE=Release
cmake --build "$BUILD_DIR" -j

echo
echo "===== Intel oneAPI (icpx + libiomp5) ====="
"$HERE/run_sweep.sh" "$BUILD_DIR/omp_leak_repro"
