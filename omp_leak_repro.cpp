// Reproducer: worker-thread accumulation when a short-lived std::thread
// enters an OpenMP parallel region.
//
// Behaviour observed with Intel libiomp5 5.0.20260213 (oneAPI 2026.0 / 2026.1):
//   Each std::thread that hits an omp parallel region spawns a fresh team of
//   OMP_NUM_THREADS workers, and OMP_NUM_THREADS - 1 of them remain alive
//   after the std::thread joins. Repeatedly launching such threads leaks
//   (OMP_NUM_THREADS - 1) worker threads per iteration.
//
// The build tag (compiler + OMP runtime selected at CMake time) is injected
// through the BUILD_COMPILER / BUILD_OMP_RUNTIME macros.
//
// Usage:
//   ./omp_leak_repro [mode]
//     mode = none | soft | hard
#include <omp.h>

#include <atomic>
#include <cstdio>
#include <cstdlib>
#include <dirent.h>
#include <string>
#include <thread>

#ifndef BUILD_COMPILER
#define BUILD_COMPILER "unknown"
#endif
#ifndef BUILD_OMP_RUNTIME
#define BUILD_OMP_RUNTIME "unknown"
#endif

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

static int doWork()
{
    volatile double s = 0.0;
    int numThreads = 0;
    #pragma omp parallel
    {
        if (omp_get_thread_num() == 0)
        {
            numThreads = omp_get_num_threads();
        }
        #pragma omp for reduction(+ : s)
        for (int i = 0; i < 1000; ++i)
        {
            s += i * 0.1;
        }
    }
    (void)s;
    return numThreads;
}

int main(int argc, char ** argv)
{
    std::string mode = (argc > 1) ? argv[1] : "none";
    const int iters = 5;

    // Do not call any OpenMP query function on the main thread before the
    // loop: doing so eagerly initializes libiomp5 global state and registers
    // the main thread as an OMP root, which in combination with the std::thread
    // that also becomes a root plus omp_pause_resource_all(omp_pause_hard)
    // trips an internal assertion in libiomp5 (and a similar TSD-destructor
    // SIGSEGV in Ubuntu libomp) on thread exit. The env-var value is what we
    // need to compare against anyway.
    const char * envStr = std::getenv("OMP_NUM_THREADS");
    const int expectedTeamSize = (envStr != nullptr && *envStr != '\0')
        ? std::atoi(envStr)
        : 0;   // 0 means "unknown, don't warn"

    std::printf(
        "compiler=%s omp=%s  OMP_NUM_THREADS=%s  expected_team_size=%d  "
        "mode=%s  iters=%d\n",
        BUILD_COMPILER,
        BUILD_OMP_RUNTIME,
        (envStr != nullptr) ? envStr : "(unset)",
        expectedTeamSize,
        mode.c_str(),
        iters);

    for (int i = 0; i < iters; ++i)
    {
        std::thread t([&, i]() {
            // NOTE: we deliberately do not call any OpenMP query function on
            // this std::thread outside of doWork()'s parallel region. Touching
            // the runtime from a raw std::thread (e.g. omp_get_max_threads())
            // registers a pthread-TSD destructor for it; combined with
            // omp_pause_resource_all(omp_pause_hard) below, that TSD destructor
            // runs against a freed runtime on thread exit and crashes
            // (SIGSEGV in Ubuntu libomp, internal assertion in libiomp5).
            const int teamSize = doWork();

            std::printf(
                "  iter=%3d  omp_get_num_threads()=%d\n",
                i,
                teamSize);
            std::fflush(stdout);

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

    std::printf(
        "====> threads_after_%d_iters=%d\n",
        iters,
        countLiveThreads());
    return 0;
}
