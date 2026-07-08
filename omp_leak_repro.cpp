// Reproducer: worker-thread accumulation when a short-lived std::thread
// enters an OpenMP parallel region.
//
// Behaviour observed with Intel libiomp5 5.0.20260213 (oneAPI 2026.0 / 2026.1):
//   Each std::thread that hits an omp parallel region spawns a fresh team of
//   OMP_NUM_THREADS workers, and OMP_NUM_THREADS - 1 of them remain alive
//   after the std::thread joins. Repeatedly launching such threads leaks
//   (OMP_NUM_THREADS - 1) worker threads per iteration.
//
// Baseline with libiomp5 5.0.20221004 (oneAPI 2022 stack), LLVM libomp, and
// GCC libgomp: at most a single pool of OMP_NUM_THREADS workers is retained
// and reused across successive std::threads.
//
// Usage:
//   ./omp_leak_repro [mode]
//   mode = none | soft | hard
//     none : no mitigation
//     soft : omp_pause_resource_all(omp_pause_soft) at end of each thread
//     hard : omp_pause_resource_all(omp_pause_hard) at end of each thread
#include <omp.h>

#include <cstdio>
#include <cstdlib>
#include <dirent.h>
#include <string>
#include <thread>

static int countLiveThreads()
{
    int n = 0;
    DIR * d = opendir("/proc/self/task");
    if (d == nullptr)
    {
        return -1;
    }
    while (readdir(d) != nullptr)
    {
        ++n;
    }
    closedir(d);
    return n - 2;  // subtract "." and ".."
}

static void doWork()
{
    volatile double s = 0.0;
    #pragma omp parallel for reduction(+ : s)
    for (int i = 0; i < 1000; ++i)
    {
        s += i * 0.1;
    }
    (void)s;
}

int main(int argc, char ** argv)
{
    std::string mode = (argc > 1) ? argv[1] : "none";
    const int iters = 100;

    for (int i = 0; i < iters; ++i)
    {
        std::thread t([&mode]() {
            doWork();
#ifdef _OPENMP
            if (mode == "soft")
            {
                omp_pause_resource_all(omp_pause_soft);
            }
            else if (mode == "hard")
            {
                omp_pause_resource_all(omp_pause_hard);
            }
#endif
        });
        t.join();
    }

    const char * runtime = "unknown";
#if defined(__INTEL_LLVM_COMPILER)
    runtime = "libiomp5 (built with icpx)";
#elif defined(__clang__)
    runtime = "libomp/libiomp5 (built with clang)";
#elif defined(__GNUC__)
    runtime = "libgomp (built with gcc)";
#endif

    std::printf(
        "%-40s  OMP_NUM_THREADS=%-2d  mode=%-4s  threads_after_%d_iters=%d\n",
        runtime,
        omp_get_max_threads(),
        mode.c_str(),
        iters,
        countLiveThreads());
    return 0;
}
