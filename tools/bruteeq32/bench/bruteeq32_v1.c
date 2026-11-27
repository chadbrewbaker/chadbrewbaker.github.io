/* AI-assisted (Claude), human review required.
   bruteeq32 — prove two unary functions on 32-bit values identical by checking all 2^32 inputs, on every core.

   Build:  cc -O3 -march=native -std=c11 -pthread -DFUNCS='"myfuncs.h"' -o bruteeq32 bruteeq32.c
           (Apple clang: use -mcpu=native, or drop -march; the default FUNCS is funcs_example.h)
   Run:    ./bruteeq32 [-t threads] [-c log2_chunk] [-l lo] [-h hi] [-q]
   Exit:   0 = identical on the whole range, 1 = counterexample found (the smallest one is printed), 2 = usage.

   The functions file defines
       static inline uint32_t F(uint32_t x);   static inline uint32_t G(uint32_t x);
   and optionally FUNCS_NAME.  They are compiled into the checker (no function pointers), so the compiler can inline
   and vectorize the inner loop.

   Work split.  The range is cut into chunks of 2^c inputs (default c = 20: 4096 chunks for the full range).  Threads
   take chunks from a shared atomic counter, so fast and slow cores balance automatically.  Inside a chunk the inputs are
   checked in blocks of 4096 with a branch-free OR of F(x) ^ G(x) (vectorizable); only a block with a nonzero OR is
   rescanned for its first mismatch.  The compiler may prove F == G itself and drop the loop (it does for SWAR popcount
   vs __builtin_popcount); that is a proof by the compiler, not by evaluation — build with -DBRUTEEQ_OPAQUE to force
   evaluation, or write a hand-written instruction sequence as __asm__ volatile, which the compiler cannot reason about.  The smallest counterexample found so far is kept in an atomic; chunks entirely above
   it are skipped, so the reported counterexample is the smallest one and the run stops early.

   Chunk size trade-off: one atomic fetch per chunk costs ~10–100 ns; at ≥ 1 ns per input a 2^16 chunk already makes that
   overhead < 0.2 %.  Too-large chunks (2^26+) hurt load balance at the end of the run and early stopping.  2^18–2^22 is
   flat in practice; measure with -c.  This is plain exhaustive evaluation — there is nothing to bit-blast: that word
   belongs to SAT/SMT equivalence checking, which is what you need once the input space exceeds ~2^40 (e.g. binary
   functions on 32-bit pairs, 2^64 inputs). */
#define _GNU_SOURCE        /* Linux: sysconf(_SC_NPROCESSORS_ONLN), clock_gettime */
#define _DARWIN_C_SOURCE   /* macOS: the same (a strict _POSIX_C_SOURCE hides _SC_NPROCESSORS_ONLN) */
#include <stdatomic.h>
#include <inttypes.h>
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

#ifndef FUNCS
#define FUNCS "funcs_example.h"
#endif
#include FUNCS
#ifndef FUNCS_NAME
#define FUNCS_NAME FUNCS
#endif

/* -DBRUTEEQ_OPAQUE hides from the compiler that F and G see the same x, so it cannot prove F == G symbolically and
   skip the loop (clang recognizes SWAR popcount as ctpop and folds F(x) ^ G(x) to 0).  Costs vectorization. */
#ifdef BRUTEEQ_OPAQUE
static inline uint32_t opq(uint32_t x) { __asm__ volatile("" : "+r"(x)); return x; }
#else
static inline uint32_t opq(uint32_t x) { return x; }
#endif

enum { BLOCK = 4096 };
static uint64_t lo = 0, hi = 1ull << 32;        /* half-open range [lo, hi) */
static unsigned logc = 20;
static uint64_t nchunks;
static atomic_uint_fast64_t next_chunk;
static atomic_uint_fast64_t best;               /* smallest mismatching input found, or UINT64_MAX */
static atomic_uint_fast64_t checked;

static double now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec + 1e-9 * t.tv_nsec; }

static void note_mismatch(uint64_t x) {
    uint64_t cur = atomic_load(&best);
    while (x < cur && !atomic_compare_exchange_weak(&best, &cur, x)) { }
}

static void *worker(void *arg) {
    (void)arg;
    uint64_t done = 0;
    for (;;) {
        uint64_t c = atomic_fetch_add(&next_chunk, 1);
        if (c >= nchunks) break;
        uint64_t a = lo + (c << logc), b = a + (1ull << logc);
        if (b > hi) b = hi;
        if (a >= atomic_load_explicit(&best, memory_order_relaxed)) break;   /* chunks are handed out in order */
        for (uint64_t s = a; s < b; s += BLOCK) {
            uint64_t e = s + BLOCK < b ? s + BLOCK : b;
            uint32_t acc = 0;
            for (uint64_t x = s; x < e; x++) acc |= F((uint32_t)x) ^ G(opq((uint32_t)x));
            if (acc) {
                for (uint64_t x = s; x < e; x++) if (F((uint32_t)x) != G(opq((uint32_t)x))) { note_mismatch(x); break; }
                done += e - s;
                goto next;                 /* later inputs of this chunk are larger than the mismatch */
            }
            done += e - s;
        }
    next:;
    }
    atomic_fetch_add(&checked, done);
    return NULL;
}

static uint64_t parse(const char *s) { return strtoull(s, NULL, 0); }

int main(int argc, char **argv) {
    long th = sysconf(_SC_NPROCESSORS_ONLN);
    int quiet = 0;
    for (int i = 1; i < argc; i++) {
        if (!strcmp(argv[i], "-t") && i + 1 < argc) th = atol(argv[++i]);
        else if (!strcmp(argv[i], "-c") && i + 1 < argc) logc = (unsigned)atoi(argv[++i]);
        else if (!strcmp(argv[i], "-l") && i + 1 < argc) lo = parse(argv[++i]);
        else if (!strcmp(argv[i], "-h") && i + 1 < argc) hi = parse(argv[++i]) + 1;   /* inclusive upper end */
        else if (!strcmp(argv[i], "-q")) quiet = 1;
        else { fprintf(stderr, "usage: %s [-t threads] [-c log2_chunk (10..30)] [-l lo] [-h hi] [-q]\n", argv[0]); return 2; }
    }
    if (th < 1) th = 1;
    if (logc < 10 || logc > 30 || lo >= hi || hi > (1ull << 32)) { fprintf(stderr, "bad -c/-l/-h\n"); return 2; }
    nchunks = (hi - lo + (1ull << logc) - 1) >> logc;
    atomic_store(&best, UINT64_MAX);
    pthread_t *tid = malloc(sizeof(pthread_t) * (size_t)th);
    double t0 = now();
    for (long i = 0; i < th; i++) pthread_create(&tid[i], NULL, worker, NULL);
    for (long i = 0; i < th; i++) pthread_join(tid[i], NULL);
    double dt = now() - t0;
    uint64_t b = atomic_load(&best), n = atomic_load(&checked);
    if (!quiet) fprintf(stderr, "%s: %" PRIu64 " inputs in %.3f s on %ld threads (%.2f G inputs/s, chunk 2^%u)\n",
                        FUNCS_NAME, n, dt, th, n / dt / 1e9, logc);
    if (b == UINT64_MAX) {
        printf("IDENTICAL on [0x%08" PRIx64 ", 0x%08" PRIx64 "]\n", lo, hi - 1);
        return 0;
    }
    uint32_t x = (uint32_t)b;
    printf("DIFFER: smallest counterexample x = 0x%08" PRIx32 " (%" PRIu32 "): F(x) = 0x%08" PRIx32 ", G(x) = 0x%08" PRIx32 "\n",
           x, x, F(x), G(x));
    return 1;
}
