# Intel `libiomp5` 5.0.20260213 — worker-thread leak on `std::thread` entry into `#pragma omp parallel`

Minimal reproducer for a regression in the OpenMP runtime shipped with Intel
oneAPI 2026.0 and 2026.1 (`libiomp5.so` version stamp `5.0.20260213`). When a
short-lived `std::thread` enters a `#pragma omp parallel` region and then
exits, `OMP_NUM_THREADS - 1` worker threads created for that team are not
released. Repeating the pattern in a loop leaks `(OMP_NUM_THREADS - 1) * iters`
worker threads. The identical program run against the `libiomp5` from oneAPI
2025.0.0 (`5.0.20240820`) or earlier does not leak.

## Environment

- Compiler: `icpx` from Intel oneAPI 2026.1 (`/opt/intel/oneapi/2026.1/bin/icpx`)
- Linked runtime: `libiomp5.so`
- Host: Linux x86_64, glibc NPTL

Windows path (see [Reproduce on Windows](#reproduce-on-windows) below):

- Compiler: `cl.exe` from the MSVC Build Tools 2022 with `/openmp:llvm`
- Linked runtime: Intel `libiomp5md.dll` (import lib `libiomp5md.lib`)
- Host: Windows x86_64

## Reproduce

```bash
./run.sh
```

`run.sh` builds the reproducer once with `icpx -fiopenmp` and then runs the
resulting binary twice with `OMP_NUM_THREADS=4`, once against each bundled
`libiomp5.so` via `LD_LIBRARY_PATH`:

- `iomp_libs/oneAPI-2025.0.0/libiomp5.so` — build stamp `5.0.20240820`
- `iomp_libs/oneAPI-2026.1/libiomp5.so`   — build stamp `5.0.20260213`

The binary has `DT_NEEDED = libiomp5.so` and no `RPATH` / `RUNPATH`, so
prepending a directory to `LD_LIBRARY_PATH` is sufficient to select the
runtime; no relink is needed.

## Observed output

```
===== oneAPI-2025.0.0 :: iomp_libs/oneAPI-2025.0.0/libiomp5.so =====
  @(#) Intel(R) OMP version: 5.0.20240820
OMP_NUM_THREADS=4  expected_team_size=4  iters=5
  iter=0  omp_get_num_threads()=4
  iter=1  omp_get_num_threads()=4
  iter=2  omp_get_num_threads()=4
  iter=3  omp_get_num_threads()=4
  iter=4  omp_get_num_threads()=4
====> threads_after_5_iters=4

===== oneAPI-2026.1  :: iomp_libs/oneAPI-2026.1/libiomp5.so =====
  @(#) Intel(R) OMP version: 5.0.20260213
OMP_NUM_THREADS=4  expected_team_size=4  iters=5
  iter=0  omp_get_num_threads()=4
  iter=1  omp_get_num_threads()=4
  iter=2  omp_get_num_threads()=4
  iter=3  omp_get_num_threads()=4
  iter=4  omp_get_num_threads()=4
====> threads_after_5_iters=16
```

`threads_after_5_iters` is read from `/proc/self/task` on the main thread
after all five `std::thread`s have joined.

- Expected (no leak): a single idle team of `OMP_NUM_THREADS` workers is
  retained, so `threads_after` should be at most `1 + (OMP_NUM_THREADS - 1) =
  OMP_NUM_THREADS`. That is what `libiomp5 5.0.20240820` produces (`= 4`).
- Observed with `libiomp5 5.0.20260213`: `1 + iters * (OMP_NUM_THREADS - 1)`
  worker threads remain — `1 + 5 * 3 = 16` for the settings above. Each of the
  five `std::thread`s spawned a fresh team and did not release those workers
  when it exited.

Scaling with `iters` and `OMP_NUM_THREADS` confirms the pattern: with 100
iterations at `T=4` we observed `threads_after_100_iters = 301`, and at `T=2`
we observed `threads_after_100_iters = 101`.

## Cross-runtime sanity check (identical source, different runtimes)

Building the *same* `omp_leak_repro.cpp` against other OpenMP runtimes does
not exhibit the leak, and each of those runtimes behaves as documented for
its own team-cache policy:

| Toolchain                                | `threads_after_5_iters` at `T=4` | Interpretation                                 |
|------------------------------------------|:---:|------------------------------------------------|
| `g++ -fopenmp` (libgomp, GCC 14.2)       |  1  | libgomp destroys workers on team dissolution.  |
| `clang++ -fopenmp=libomp` (LLVM 21.1.8)  |  4  | LLVM libomp retains one idle team of `T` workers. |
| `icpx -fiopenmp` + `libiomp5 5.0.20240820` (oneAPI 2025.0.0) |  4 | Same idle-team behaviour as LLVM libomp. |
| `icpx -fiopenmp` + `libiomp5 5.0.20260213` (oneAPI 2026.1)   | **16** | **Leak: workers of every parallel team survive `std::thread` exit.** |

The four toolchains use the same compilation unit; only the linked/loaded
OpenMP runtime differs. The leak follows the runtime library and appears
only with `libiomp5 5.0.20260213`.

## Files

| Path | Purpose |
|------|---------|
| [omp_leak_repro.cpp](omp_leak_repro.cpp) | The reproducer (~60 LOC). |
| [CMakeLists.txt](CMakeLists.txt) | Requires `icpx`; passes `-fiopenmp`. |
| [run.sh](run.sh) | Builds once, runs against each bundled `libiomp5.so`. |
| [run.ps1](run.ps1) | Windows: builds with MSVC `cl.exe` + `/openmp:llvm`, runs against each installed Intel `libiomp5md.dll`. |
| `iomp_libs/oneAPI-2025.0.0/libiomp5.so` | Non-leaking baseline (`5.0.20240820`). |
| `iomp_libs/oneAPI-2026.1/libiomp5.so`   | Regressed build (`5.0.20260213`). |

## Reproduce on Windows

`run.ps1` builds and runs the same reproducer on Windows against Intel
`libiomp5md.dll`. It uses `cl.exe` from the MSVC Build Tools with
`/openmp:llvm`, which emits LLVM-libomp-ABI `__kmpc_*` calls that Intel's
`libiomp5md` also exports. The linker step suppresses auto-linking of
`vcomp[d].lib` and `libomp140.x86_64.lib` and pulls in Intel's
`libiomp5md.lib` instead; at runtime the loader picks up whichever
`libiomp5md.dll` sits earliest on `PATH`.

Prerequisites:

- MSVC Build Tools 2022 with `vcvars64.bat`
  (default: `C:\Program Files (x86)\Microsoft Visual Studio\2022\BuildTools\...`).
- Intel oneAPI compiler packages that ship `libiomp5md.dll`
  (default assumes `C:\Program Files (x86)\Intel\oneAPI\compiler\2025.3`
  and `...\compiler\2026.0`).
- CMake on `PATH` (or the copy bundled with the VS Build Tools).

Run from PowerShell:

```powershell
.\run.ps1
```

Override the discovered paths with:

```powershell
.\run.ps1 -Vcvars '...\vcvars64.bat' `
          -IompDir2025 '...\oneAPI\compiler\2025.3' `
          -IompDir2026 '...\oneAPI\compiler\2026.0' `
          -NumThreads 4
```

Observed output (MSVC Build Tools 14.40, Windows x86_64):

```
===== oneAPI 2025.3 (expected: no leak) :: ...\compiler\2025.3\bin\libiomp5md.dll =====
  FileVersion=20250910 ProductVersion=5.0
OMP_NUM_THREADS=4  expected_team_size=4  iters=5
  iter=0  omp_get_num_threads()=4
  ...
====> threads_after_5_iters=5

===== oneAPI 2026.0 (check for leak) :: ...\compiler\2026.0\bin\libiomp5md.dll =====
  FileVersion=20260213 ProductVersion=5.0
OMP_NUM_THREADS=4  expected_team_size=4  iters=5
  iter=0  omp_get_num_threads()=4
  ...
====> threads_after_5_iters=17
```

`threads_after_5_iters` is a `CreateToolhelp32Snapshot(TH32CS_SNAPTHREAD)`
count of threads owned by the current process, which includes the main
thread (Linux's `/proc/self/task`-based count excludes the counting frame's
"." / ".."). The values are therefore off by one from the Linux numbers but
follow the same $1 + \text{iters} \cdot (T-1)$ growth pattern with the
regressed runtime: $1 + 5 \cdot 3 = 16$ leaked workers, plus the main
thread, giving `17`. The 2025.3 runtime retains a single idle team of
`T = 4` workers, so `4 + 1 = 5`.

The regression from `libiomp5 5.0.20260213` observed on Linux therefore
reproduces identically on Windows against Intel's `libiomp5md.dll` from
oneAPI 2026.0.
