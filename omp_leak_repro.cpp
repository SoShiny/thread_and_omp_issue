// Minimal reproducer: worker-thread leak in Intel libiomp5 5.0.20260213
// (oneAPI 2026.0 / 2026.1).
//
// Each std::thread that enters `#pragma omp parallel` spawns a fresh team of
// OMP_NUM_THREADS workers. With libiomp5 5.0.20260213, OMP_NUM_THREADS - 1 of
// those workers remain alive after the std::thread joins, so the process
// accumulates (OMP_NUM_THREADS - 1) * iters extra worker threads.
//
// The identical program run against libiomp5 5.0.20240820 (oneAPI 2025.0.0)
// releases the workers on team dissolution and does not accumulate threads.
//
// Usage:
//   OMP_NUM_THREADS=4 ./omp_leak_repro
//
// Output: one line per iteration reporting the observed team size, followed
// by the final live-thread count read from /proc/self/task.

#include <omp.h>

#include <cstdio>
#include <cstdlib>
#include <dirent.h>
#include <thread>

static int countLiveThreads()
{
    int n = 0;
    DIR * d = opendir("/proc/self/task");
    if (d == nullptr) return -1;
    while (readdir(d) != nullptr) ++n;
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

int main()
{
    // NOTE: no OpenMP query on the main thread before the loop, and none on
    // the std::thread outside doWork()'s parallel region. Touching the
    // runtime from those contexts registers pthread-TSD destructors that
    // cause secondary crashes and mask the leak we want to observe.
    const char * env = std::getenv("OMP_NUM_THREADS");
    const int expected = (env != nullptr && *env != '\0') ? std::atoi(env) : 0;
    const int iters = 5;

    std::printf("OMP_NUM_THREADS=%s  expected_team_size=%d  iters=%d\n",
                env ? env : "(unset)", expected, iters);

    for (int i = 0; i < iters; ++i)
    {
        std::thread t([i]() {
            const int teamSize = doWork();
            std::printf("  iter=%d  omp_get_num_threads()=%d\n", i, teamSize);
        });
        t.join();
    }

    std::printf("====> threads_after_%d_iters=%d\n", iters, countLiveThreads());
    return 0;
}
