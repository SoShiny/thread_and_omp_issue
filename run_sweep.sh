#!/usr/bin/env bash
# Sweep OMP_NUM_THREADS in {1,2,4} x modes {none,soft,hard} for a single
# binary. Prints the resolved runtime library and version before the sweep.
#
# A crashing (T x mode) cell is reported but does not abort the sweep, so
# every remaining cell still runs.
#
# If a second argument is given, it must be a path to a libiomp5.so file (or
# a directory containing one). Its containing directory is prepended to
# LD_LIBRARY_PATH so the dynamic loader resolves libiomp5.so from there
# instead of the version the binary would normally pick up. We use
# LD_LIBRARY_PATH rather than LD_PRELOAD because the binary has DT_NEEDED
# "libiomp5.so" and no RPATH/RUNPATH; LD_LIBRARY_PATH cleanly redirects the
# lookup and only one libiomp5 ends up mapped, avoiding the shutdown-time
# assertion failures that LD_PRELOAD triggered on mode=hard.
#
# Usage:  run_sweep.sh <path-to-omp_leak_repro-binary> [libiomp5-path-or-dir]
set -uo pipefail

BIN="${1:?path to binary required}"
IOMP_ARG="${2:-}"

IOMP_DIR=""
IOMP_LIB=""
if [[ -n "$IOMP_ARG" ]]; then
    if [[ -d "$IOMP_ARG" ]]; then
        IOMP_DIR="$IOMP_ARG"
        IOMP_LIB="$IOMP_DIR/libiomp5.so"
    else
        IOMP_LIB="$IOMP_ARG"
        IOMP_DIR="$(dirname "$IOMP_LIB")"
    fi
fi

echo "----- ldd $BIN -----"
if [[ -n "$IOMP_DIR" ]]; then
    LD_LIBRARY_PATH="$IOMP_DIR:${LD_LIBRARY_PATH:-}" ldd "$BIN" | grep -E 'libiomp5|libomp|libgomp' || true
    echo "----- LD_LIBRARY_PATH override dir: $IOMP_DIR -----"
    VER=$(strings "$IOMP_LIB" 2>/dev/null | grep -m1 -E 'OMP version:|libgomp .* GCC' || true)
    echo "  redirected libiomp5.so: $IOMP_LIB"
    echo "    version: $VER"
else
    ldd "$BIN" | grep -E 'libiomp5|libomp|libgomp' || true
    for LIB in $(ldd "$BIN" | awk '/libiomp5|libomp\.|libgomp/ {print $3}'); do
        if [[ -f "$LIB" ]]; then
            VER=$(strings "$LIB" | grep -m1 -E 'OMP version:|libgomp .* GCC' || true)
            echo "  runtime: $LIB"
            echo "    version: $VER"
        fi
    done
fi
echo

for T in 1 4; do
    for MODE in none soft hard; do
        if [[ -n "$IOMP_DIR" ]]; then
            OMP_NUM_THREADS=$T LD_LIBRARY_PATH="$IOMP_DIR:${LD_LIBRARY_PATH:-}" \
                "$BIN" "$MODE" || \
                echo "  [crashed: OMP_NUM_THREADS=$T mode=$MODE exit=$?]"
        else
            OMP_NUM_THREADS=$T "$BIN" "$MODE" || \
                echo "  [crashed: OMP_NUM_THREADS=$T mode=$MODE exit=$?]"
        fi
    done
done
