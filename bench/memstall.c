// memstall.c: like jitter.c, but every step first reads one cache line from a
// buffer far bigger than the CPU's caches, so the loop keeps going out to main
// memory. Each read normally takes around 100 ns; any gap over the threshold is a
// stall somewhere between the core and DRAM.
//
// If memstall sees the ~345 us stall and jitter does not, the memory path is the
// suspect. If neither sees it, it is the network card or PCIe.
//
// Build:  make -C bench
// Run:    taskset -c 3 bench/memstall [seconds=10] [threshold_ns=1000] [buffer_MB=64]
//         A buffer_MB below 1 fits in the caches: a control run that never reaches DRAM.
#define _GNU_SOURCE
#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <string.h>
#include <time.h>
#include <sys/mman.h>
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

#define LINE 64
#define MAXEV 2000000
static uint64_t at[MAXEV], len[MAXEV];
static double lens[MAXEV];
static long spacing[5001];
static uint64_t bstart[MAXEV], bend[MAXEV];
static long bcount[MAXEV];
static double bvals[MAXEV];
static long bspacing[5001];

int main(int argc, char **argv) {
    double secs = argc > 1 ? atof(argv[1]) : 10;
    double thr_ns = argc > 2 ? atof(argv[2]) : 1000;
    double mb = argc > 3 ? atof(argv[3]) : 64;

    size_t size = (size_t)(mb * 1024 * 1024) / LINE * LINE;
    size_t n = size / LINE;
    if (n < 2) { fprintf(stderr, "buffer too small\n"); return 1; }
    size_t align = 2 * 1024 * 1024;
    char *buf = aligned_alloc(align, (size + align - 1) / align * align);
    if (!buf) { perror("aligned_alloc"); return 1; }
    madvise(buf, size, MADV_HUGEPAGE);  // fewer TLB misses, so gaps are about memory itself
    memset(buf, 0, size);

    // One random cycle through every cache line (Sattolo's shuffle), so the
    // prefetcher can't guess the next address and each read really goes to memory.
    size_t *order = malloc(n * sizeof *order);
    for (size_t i = 0; i < n; i++) order[i] = i;
    srand(12345);
    for (size_t i = n - 1; i > 0; i--) {
        size_t j = ((size_t)rand() * RAND_MAX + rand()) % i;
        size_t t = order[i]; order[i] = order[j]; order[j] = t;
    }
    for (size_t i = 0; i < n; i++)
        *(void **)(buf + order[i] * LINE) = buf + order[(i + 1) % n] * LINE;
    free(order);

    double t0 = now();
    uint64_t c0 = __rdtsc();
    while (now() - t0 < 0.5)
        ;
    double ghz = (__rdtsc() - c0) / ((now() - t0) * 1e9);

    void *p = buf;
    for (size_t i = 0; i < n; i++) p = *(void **)p;  // warm up: one full lap

    // Touch the result arrays before measuring. Otherwise the first stall we
    // record also pays for the kernel finding and zeroing fresh memory for
    // them, which shows up as one fake stall of a few hundred microseconds.
    memset(at, 0xff, sizeof at);
    memset(len, 0xff, sizeof len);

    uint64_t thr = thr_ns * ghz, start = __rdtsc(), end = start + (uint64_t)(secs * 1e9 * ghz);
    long n_ev = 0, reads = 0;
    uint64_t prev = __rdtsc();
    for (;;) {
        p = *(void **)p;                          // one dependent read from memory
        uint64_t c = __rdtsc();
        reads++;
        if (c - prev > thr && n_ev < MAXEV) {
            at[n_ev] = prev;
            len[n_ev] = c - prev;
            n_ev++;
        }
        prev = c;
        if (c > end)
            break;
    }
    uint64_t total = prev - start;

    printf("clock %.3f GHz, ran %.0f s, threshold %.0f ns, buffer %.2f MB\n", ghz, secs, thr_ns, mb);
    printf("reads: %.1f million per second, %.0f ns each on average%s\n",
           reads / secs / 1e6, total / ghz / reads, p == NULL ? "!" : "");
    printf("stalls: %ld = %.0f per second\n", n_ev, n_ev / secs);
    if (n_ev == 0)
        return 0;

    long b[4] = {0};
    for (long i = 0; i < n_ev; i++) {
        lens[i] = len[i] / ghz / 1000.0;
        b[lens[i] < 2 ? 0 : lens[i] < 5 ? 1 : lens[i] < 10 ? 2 : 3]++;
    }
    printf("length: 1-2 us %ld, 2-5 us %ld, 5-10 us %ld, over 10 us %ld\n", b[0], b[1], b[2], b[3]);
    qsort(lens, n_ev, sizeof(double), cmp);
    printf("length: median %.2f us, longest %.2f us\n", lens[n_ev / 2], lens[n_ev - 1]);

    for (long i = 1; i < n_ev; i++) {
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

    // Group stalls into bursts: a new burst starts when a stall begins more than
    // 20 us after the previous one ended. The gap between bursts is the rhythm.
    uint64_t gap = (uint64_t)(20e3 * ghz);
    long nb = 0;
    for (long i = 0; i < n_ev; i++) {
        if (nb == 0 || at[i] > bend[nb - 1] + gap) {
            bstart[nb] = at[i];
            bend[nb] = at[i] + len[i];
            bcount[nb] = 1;
            nb++;
        } else {
            bend[nb - 1] = at[i] + len[i];
            bcount[nb - 1]++;
        }
    }
    printf("bursts: %ld = %.0f per second\n", nb, nb / secs);
    for (long i = 0; i < nb; i++) bvals[i] = bcount[i];
    qsort(bvals, nb, sizeof(double), cmp);
    double med_count = bvals[nb / 2];
    for (long i = 0; i < nb; i++) bvals[i] = (bend[i] - bstart[i]) / ghz / 1000.0;
    qsort(bvals, nb, sizeof(double), cmp);
    printf("burst: median %.0f stalls, median length %.1f us\n", med_count, bvals[nb / 2]);
    long near = 0;
    for (long i = 1; i < nb; i++) {
        long s2 = (long)((bstart[i] - bstart[i - 1]) / ghz / 1000.0 + 0.5);
        bspacing[s2 > 5000 ? 5000 : s2]++;
        if (s2 >= 340 && s2 <= 360) near++;
    }
    printf("commonest spacing between bursts (us: count):");
    for (int k = 0; k < 6; k++) {
        int best = 0;
        for (int s2 = 1; s2 < 5000; s2++)
            if (bspacing[s2] > bspacing[best])
                best = s2;
        if (bspacing[best] == 0)
            break;
        printf("  %d: %ld", best, bspacing[best]);
        bspacing[best] = 0;
    }
    printf("\n");
    if (nb > 1)
        printf("bursts 340-360 us after the previous one: %.0f%%\n", 100.0 * near / (nb - 1));
    return 0;
}
