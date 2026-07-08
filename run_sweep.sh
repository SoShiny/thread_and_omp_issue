#!/usr/bin/env bash
# Sweep OMP_NUM_THREADS in {1,2,4} x modes {none,soft,hard} for a single
# binary. Prints the resolved runtime library and version before the sweep.
#
# Usage:  run_sweep.sh <path-to-omp_leak_repro-binary> [ld_preload_lib]
set -euo pipefail

BIN="${1:?path to binary required}"
PRELOAD="${2:-}"

echo "----- ldd $BIN -----"
ldd "$BIN" | grep -E 'libiomp5|libomp|libgomp' || true

if [[ -n "$PRELOAD" ]]; then
    echo "----- LD_PRELOAD: $PRELOAD -----"
    VER=$(strings "$PRELOAD" 2>/dev/null | grep -m1 -E 'OMP version:|libgomp .* GCC' || true)
    echo "  version: $VER"
else
    for LIB in $(ldd "$BIN" | awk '/libiomp5|libomp\.|libgomp/ {print $3}'); do
        if [[ -f "$LIB" ]]; then
            VER=$(strings "$LIB" | grep -m1 -E 'OMP version:|libgomp .* GCC' || true)
            echo "  runtime: $LIB"
            echo "    version: $VER"
        fi
    done
fi
echo

for T in 1 2 4; do
    for MODE in none soft hard; do
        if [[ -n "$PRELOAD" ]]; then
            OMP_NUM_THREADS=$T LD_PRELOAD="$PRELOAD" "$BIN" "$MODE"
        else
            OMP_NUM_THREADS=$T "$BIN" "$MODE"
        fi
    done
done
