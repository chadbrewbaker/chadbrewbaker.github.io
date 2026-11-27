/* AI-assisted (Claude), human review required.  Part of the lemire8 superoptimization search; see README.md. */
/* Enumerate K (bytes 1..3) for 3-op predicate forms over d = digits at bytes 1..3 (byte0 = 0) and the 64-bit
   product P = d * 0x640a01 (which the parser computes anyway for the value).  valid(d) <=> (u & Z) == 0, with
   Z = AND over valid inputs of ~u (the largest usable mask).  Forms:
     0: u = (d + K) | P        1: u = (d + K) ^ P        2: u = (P + K) | P       3: u = (P + K) | d
     4: u = (d + K) | (P>>32)  5: u = (d - K) | P        6: u = (P - K) | P  */
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <pthread.h>
static int SH;
static inline uint64_t U(int f, uint64_t d, uint64_t K) {
    uint64_t P = d * 0x640a01ull;
    switch (f) { case 0: return (d + K) | P; case 1: return (d + K) ^ P; case 2: return (P + K) | P;
                 case 3: return (P + K) | d; case 4: return (d + K) | (P >> 32); case 5: return (d - K) | P;
                 case 6: return (P - K) | P; case 7: return (d + K) | d | P; case 8: return (d + K) | d | (P >> SH); default: return (d + K) | d | (P << SH); }
}
static uint32_t V[256]; static int nv;
static uint32_t *INV; static size_t ninv;
static int FORM; static int NT;
#define CEX 4096
static uint32_t cex[CEX]; static volatile int ncex;
static void *work(void *arg) {
    long id = (long)arg;
    for (uint64_t k = id; k < (1u << 24); k += NT) {
        uint64_t K = k << 8, Z = ~0ull;
        for (int i = 0; i < nv; i++) Z &= ~U(FORM, V[i], K);
        if (!Z) continue;
        int bad = 0, nc = ncex;
        for (int i = 0; i < nc && !bad; i++) if (!(U(FORM, cex[i], K) & Z)) bad = 1;
        if (bad) continue;
        for (size_t i = 0; i < ninv; i++) if (!(U(FORM, INV[i], K) & Z)) {
            bad = 1; int c = __sync_fetch_and_add(&ncex, 1); if (c < CEX) cex[c] = INV[i]; else ncex = CEX; break; }
        if (!bad) printf("FORM %d SH %d K=0x%08llx  Z=0x%016llx\n", FORM, SH, (unsigned long long)K, (unsigned long long)Z), fflush(stdout);
    }
    return 0;
}
int main(int argc, char **argv) {
    FORM = atoi(argv[1]); SH = argc > 3 ? atoi(argv[3]) : 0; NT = argc > 2 ? atoi(argv[2]) : 2;
    INV = malloc(4u << 24);
    for (uint32_t a = 0; a < 256; a++) for (uint32_t b = 0; b < 256; b++) for (uint32_t c = 0; c < 256; c++) {
        uint32_t d = a << 8 | b << 16 | c << 24;
        if (a <= 9 && b <= 9 && c <= 9 && 100 * a + 10 * b + c <= 255) V[nv++] = d; else INV[ninv++] = d;
    }
    pthread_t th[64]; for (long t = 0; t < NT; t++) pthread_create(&th[t], 0, work, (void *)t);
    for (int t = 0; t < NT; t++) pthread_join(th[t], 0);
    fprintf(stderr, "form %d done, %d valid, %zu invalid, %d counterexamples cached\n", FORM, nv, ninv, ncex);
}
