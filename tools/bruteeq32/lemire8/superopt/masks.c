/* AI-assisted (Claude), human review required.  Part of the lemire8 superoptimization search; see README.md. */
/* For each form-7 solution (K, Z), find AArch64 64-bit logical immediates M subset of Z with full coverage. */
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
static uint64_t imms[6000]; static int nimm;
static void gen(void) {                      /* all 64-bit logical immediates: element size e, run length r, rotation */
    for (int e = 2; e <= 64; e <<= 1) for (int r = 1; r < e; r++) for (int rot = 0; rot < e; rot++) {
        uint64_t el = (r == 64 ? ~0ull : ((1ull << r) - 1));
        el = ((el >> rot) | (el << (e - rot))) & (e == 64 ? ~0ull : ((1ull << e) - 1));
        if (rot == 0) el = (r == 64 ? ~0ull : ((1ull << r) - 1));
        uint64_t m = 0; for (int i = 0; i < 64; i += e) m |= el << i;
        int dup = 0; for (int j = 0; j < nimm; j++) if (imms[j] == m) { dup = 1; break; }
        if (!dup) imms[nimm++] = m;
    }
}
int main(void) {
    gen(); fprintf(stderr, "%d logical immediates\n", nimm);
    static uint32_t inv[1 << 24]; size_t ni = 0;
    for (uint32_t a = 0; a < 256; a++) for (uint32_t b = 0; b < 256; b++) for (uint32_t c = 0; c < 256; c++) {
        uint32_t d = a << 8 | b << 16 | c << 24;
        if (!(a <= 9 && b <= 9 && c <= 9 && 100 * a + 10 * b + c <= 255)) inv[ni++] = d;
    }
    unsigned long long K, Z; int f; int found = 0;
    while (scanf(" FORM %d K=0x%llx Z=0x%llx", &f, &K, &Z) == 3) {
        for (int j = 0; j < nimm; j++) {
            uint64_t M = imms[j]; if (M & ~Z) continue;
            int ok = 1;
            for (size_t i = 0; i < ni && ok; i++) { uint64_t d = inv[i], P = d * 0x640a01ull; if (!(((d + K) | d | P) & M)) ok = 0; }
            if (ok) { printf("K=0x%08llx  M=0x%016llx\n", K, (unsigned long long)M); found++; }
        }
    }
    fprintf(stderr, "%d (K, M) pairs\n", found);
}
