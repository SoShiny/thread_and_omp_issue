# OpenMP worker-thread accumulation reproducer

Minimal reproducer for a runtime-side worker-thread leak observed with the
Intel libiomp5 shipped in oneAPI 2026.0 / 2026.1.

## Symptom

Each `std::thread` that enters an OpenMP parallel region spawns a fresh team
of `OMP_NUM_THREADS` workers. `OMP_NUM_THREADS - 1` of those workers remain
alive after the `std::thread` joins. Repeating the pattern in a loop leaks
`(OMP_NUM_THREADS - 1)` worker threads per iteration. Only
`omp_pause_resource_all(omp_pause_hard)` reclaims them; `omp_pause_soft` does
not.

The behaviour does **not** reproduce with:

- Intel libiomp5 shipped with oneAPI 2022.x (version string
  `@(#) Intel(R) OMP version: 5.0.20221004`)
- LLVM libomp (Ubuntu `libomp-dev`)
- GCC libgomp

The affected runtime identifies itself as
`@(#) Intel(R) OMP version: 5.0.20260213` and is byte-identical between
`/opt/intel/oneapi/compiler/2026.0/lib/libiomp5.so` and
`/opt/intel/oneapi/compiler/2026.1/lib/libiomp5.so`.

## Files

- `omp_leak_repro.cpp` – reproducer (100 short-lived `std::thread` iterations,
  reports live task count from `/proc/self/task`)
- `CMakeLists.txt`    – compiler-aware CMake config
- `run_sweep.sh`      – runs one binary across `OMP_NUM_THREADS ∈ {1,2,4}` and
  modes `{none, soft, hard}`; prints the resolved OpenMP runtime version
- `build_and_run_intel.sh` – icpx from `/opt/intel/oneapi/setvars.sh`
- `build_and_run_clang.sh` – system `clang++` + LLVM libomp
- `build_and_run_gcc.sh`   – GCC 13.3 (or system `g++`) + libgomp

## Expected output

With libiomp5 5.0.20260213, the `none` and `soft` modes report
`threads_after_100_iters ≈ 1 + (OMP_NUM_THREADS - 1) * 100` and only `hard`
mode returns to `1`.

With any of libiomp5 5.0.20221004, LLVM libomp, or libgomp, all modes stay at
a small constant (`≈ OMP_NUM_THREADS`).
