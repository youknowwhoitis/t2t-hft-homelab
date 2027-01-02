// jitter.c: spin on one core reading the CPU's time-stamp counter, and report
// every gap between two reads that is longer than a threshold. A gap means the
// core was taken away from us: an interrupt, an SMI, or the hardware stalling.
//
// Build:  make -C bench        (or: gcc -O2 -Wall -o bench/jitter bench/jitter.c)
// Run:    taskset -c 3 bench/jitter [seconds=10] [threshold_ns=1000]
#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <string.h>
#include <time.h>
#include <x86intrin.h>

static double now(void) {
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return t.tv_sec + t.tv_nsec * 1e-9;
}

static int cmp(const void *a, const void *b) {
    double x = *(const double *)a, y = *(const double *)b;
    return (x > y) - (x < y);
}

#define MAXEV 2000000
static uint64_t at[MAXEV], len[MAXEV];
static double lens[MAXEV];
static long spacing[5001];

int main(int argc, char **argv) {
    double secs = argc > 1 ? atof(argv[1]) : 10;
    double thr_ns = argc > 2 ? atof(argv[2]) : 1000;

    // Calibrate the counter against the system clock.
    double t0 = now();
    uint64_t c0 = __rdtsc();
    while (now() - t0 < 0.5)
        ;
    double ghz = (__rdtsc() - c0) / ((now() - t0) * 1e9);

    // Touch the result arrays before measuring. Otherwise the first stall we
    // record also pays for the kernel finding and zeroing fresh memory for
    // them, which shows up as one fake stall of a few hundred microseconds.
    memset(at, 0xff, sizeof at);
    memset(len, 0xff, sizeof len);

    uint64_t thr = thr_ns * ghz, end = __rdtsc() + (uint64_t)(secs * 1e9 * ghz);
    long n = 0;
    uint64_t prev = __rdtsc();
    for (;;) {
        uint64_t c = __rdtsc();
        if (c - prev > thr && n < MAXEV) {
            at[n] = prev;
            len[n] = c - prev;
            n++;
        }
        prev = c;
        if (c > end)
            break;
    }

    printf("clock %.3f GHz, ran %.0f s, threshold %.0f ns\n", ghz, secs, thr_ns);
    printf("stalls: %ld = %.0f per second\n", n, n / secs);
    if (n == 0)
        return 0;

    long b[4] = {0};
    for (long i = 0; i < n; i++) {
        lens[i] = len[i] / ghz / 1000.0;
        b[lens[i] < 2 ? 0 : lens[i] < 5 ? 1 : lens[i] < 10 ? 2 : 3]++;
    }
    printf("length: 1-2 us %ld, 2-5 us %ld, 5-10 us %ld, over 10 us %ld\n", b[0], b[1], b[2], b[3]);
    qsort(lens, n, sizeof(double), cmp);
    printf("length: median %.2f us, longest %.2f us\n", lens[n / 2], lens[n - 1]);

    for (long i = 1; i < n; i++) {
        long s = (long)((at[i] - at[i - 1]) / ghz / 1000.0 + 0.5);
        spacing[s > 5000 ? 5000 : s]++;
    }
    printf("commonest spacing between stalls (us: count):");
    for (int k = 0; k < 6; k++) {
        int best = 0;
        for (int s = 1; s < 5000; s++)
            if (spacing[s] > spacing[best])
                best = s;
        if (spacing[best] == 0)
            break;
        printf("  %d: %ld", best, spacing[best]);
        spacing[best] = 0;
    }
    printf("\n");
    return 0;
}
