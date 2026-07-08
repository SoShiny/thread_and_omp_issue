# OpenMP worker-thread accumulation reproducer

Minimal reproducer for a runtime-side worker-thread leak observed with the
Intel `libiomp5` shipped in oneAPI 2026.0 / 2026.1.

The reproducer is built with each of `g++`, `clang++`, and `icpx`, linked
against each of `libgomp`, LLVM `libomp`, and Intel `libiomp5` where the
combination is meaningful (`clang++`/`icpx` with `libgomp` is skipped because
those front-ends emit no parallel codegen against `libgomp`). A second phase
LD_PRELOADs different `libiomp5.so` versions into the same binary to bisect
the offending runtime version.

## Symptom

Each `std::thread` that enters an OpenMP parallel region spawns a fresh team
of `OMP_NUM_THREADS` workers. `OMP_NUM_THREADS - 1` of those workers remain
alive after the `std::thread` joins. Repeating the pattern in a loop leaks
`(OMP_NUM_THREADS - 1)` worker threads per iteration. Only
`omp_pause_resource_all(omp_pause_hard)` reclaims them; `omp_pause_soft` does
not.

## Files

| Path | Purpose |
|------|---------|
| [omp_leak_repro.cpp](omp_leak_repro.cpp) | Reproducer (100 short-lived `std::thread` iterations, reports live task count from `/proc/self/task`) |
| [CMakeLists.txt](CMakeLists.txt) | Compiler-aware + `OMP_RUNTIME`-aware CMake config |
| [run_sweep.sh](run_sweep.sh) | Sweeps `OMP_NUM_THREADS ∈ {1,2,4}` × modes `{none, soft, hard}` for one binary; optional `LD_PRELOAD` argument |
| [run_all.sh](run_all.sh) | Builds all 7 supported (compiler × runtime) combinations, runs phase 1 and phase 2, tees logs to `results/` |
| `iomp_libs/oneAPI-<ver>/libiomp5.so` | Bundled Intel `libiomp5.so` releases used for the run-time swap |

## Build matrix

The CMake variable `OMP_RUNTIME` selects the runtime library independently of
the compiler. The auto default is `gomp` for `g++`, `libomp` for `clang++`,
and `iomp` for `icpx`.

| Compiler   | `OMP_RUNTIME=gomp`          | `OMP_RUNTIME=libomp`   | `OMP_RUNTIME=iomp`                                   |
|------------|-----------------------------|------------------------|------------------------------------------------------|
| `g++`      | `-fopenmp` (default)        | `-fopenmp` + `-lomp` at link, no `-fopenmp` at link | `-fopenmp` + `-liomp5 -L$IOMP_LIB_DIR -Wl,-rpath,...` |
| `clang++`  | *rejected by CMake* (\*)    | `-fopenmp=libomp`      | `-fopenmp=libiomp5 -L$IOMP_LIB_DIR -Wl,-rpath,...`    |
| `icpx`     | *rejected by CMake* (\*)    | `-fopenmp=libomp`      | `-fiopenmp` (Intel default)                           |

(\*) Modern `clang++` / `icpx` accept `-fopenmp=libgomp` at the command line
but emit **no** parallel-region calls, so `#pragma omp parallel` collapses to
a single thread. The CMake configuration rejects that combination to keep
the reproducer honest.

`IOMP_LIB_DIR` defaults to `/opt/intel/oneapi/2026.1/lib`; override with
`-DIOMP_LIB_DIR=...` if your oneAPI install lives elsewhere.

## Running

```bash
./run_all.sh
```

The script assumes:

- `g++`, `clang++` in `PATH` (override with `GXX`, `CLXX`)
- `icpx` at `/opt/intel/oneapi/2026.1/bin/icpx` (override with `ICPX`)
- `/opt/intel/oneapi/setvars.sh` available (sourced automatically)

Logs are written to `results/phase1_native.txt` and
`results/phase2_iomp_swap.txt` in addition to stdout.

To build a single configuration by hand:

```bash
cmake -S . -B build/gxx-iomp \
    -DCMAKE_CXX_COMPILER=g++ \
    -DOMP_RUNTIME=iomp \
    -DIOMP_LIB_DIR=/opt/intel/oneapi/2026.1/lib
cmake --build build/gxx-iomp -j
./run_sweep.sh build/gxx-iomp/omp_leak_repro
# and to test with a different libiomp5 at run time:
./run_sweep.sh build/gxx-iomp/omp_leak_repro iomp_libs/oneAPI-2025.0.0/libiomp5.so
```

## Observed results

Numbers are `threads_after_100_iters` from `/proc/self/task` after running
100 short-lived `std::thread`s, each of which enters one `#pragma omp
parallel for` region. Rows abbreviated as `N/S/H` for modes `none/soft/hard`.

### Phase 1 — link-time (compiler × runtime)

| Compiler / runtime  | T=1  N/S/H | T=2  N/S/H | T=4  N/S/H |
|---------------------|:----------:|:----------:|:----------:|
| `g++` + `gomp`      | 1 / 1 / 1  | 1 / 1 / 1  | 1 / 1 / 1  |
| `clang++` + `libomp`| 1 / 1 / 1  | 2 / 2 / 1  | 4 / 4 / 1  |
| `icpx` + `iomp`     | 1 / 1 / 1  | **101 / 101 / 1** | **301 / 301 / 1** |
| `g++` + `iomp`      | 1 / 1 / 1  | **101 / 101 / 1** | **301 / 301 / 1** |
| `clang++` + `iomp`  | 1 / 1 / 1  | **101 / 101 / 1** | **301 / 301 / 1** |
| `g++` + `libomp`    | 1 / 1 / 1  | 2 / 2 / 1  | 4 / 4 / 1  |
| `icpx` + `libomp`   | 1 / 1 / 1  | 2 / 2 / 1  | 4 / 4 / 1  |

Conclusion for phase 1: the leak is **independent of the compiler** and
tracks the runtime library. All three `iomp` binaries leak identically;
`gomp` and `libomp` do not leak.

### Phase 2 — run-time `libiomp5.so` swap (same binary, `LD_PRELOAD`)

Same `icpx`-built `omp_leak_repro` binary, with the shipped
`iomp_libs/*/libiomp5.so` injected via `LD_PRELOAD`:

| oneAPI package | libiomp5 build ID       | T=1  N/S/H | T=2  N/S/H | T=4  N/S/H |
|----------------|-------------------------|:----------:|:----------:|:----------:|
| 2023.0.0       | `5.0.20221004`          | 1 / 1 / 1  | 2 / 2 / 1  | 4 / 4 / 1  |
| 2024.1         | `5.0.20231212`          | 1 / 1 / 1  | 2 / 2 / 1  | 4 / 4 / 1  |
| 2025.0.0       | `5.0.20240820`          | 1 / 1 / 1  | 2 / 2 / 1  | 4 / 4 / 1  |
| **2026.1**     | **`5.0.20260213`**      | 1 / 1 / 1  | **101 / 101 / 1** | **301 / 301 / 1** |

Conclusion for phase 2: the regression sits between `libiomp5 5.0.20240820`
(oneAPI 2025.0.0, no leak) and `libiomp5 5.0.20260213` (oneAPI 2026.0 /
2026.1, leaks). Only `omp_pause_resource_all(omp_pause_hard)` reclaims the
leaked workers.
