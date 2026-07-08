#!/usr/bin/env bash
# Sweep the reproducer across OMP_NUM_THREADS in {1,2,4} and modes
# {none, soft, hard}. Prints one line per configuration plus a header
# showing the resolved OpenMP runtime library.
#
# Usage:  run_sweep.sh <path-to-omp_leak_repro-binary>
set -euo pipefail

BIN="${1:?path to binary required}"

echo "----- ldd $BIN -----"
ldd "$BIN" | grep -E 'libiomp5|libomp|libgomp' || true

for LIB in $(ldd "$BIN" | awk '/libiomp5|libomp\.|libgomp/ {print $3}'); do
    if [[ -f "$LIB" ]]; then
        VER=$(strings "$LIB" | grep -m1 -E 'OMP version:|libgomp .* GCC' || true)
        echo "  runtime: $LIB"
        echo "    version: $VER"
    fi
done
echo

for T in 1 2 4; do
    for MODE in none soft hard; do
        OMP_NUM_THREADS=$T "$BIN" "$MODE"
    done
done
