/* AI-assisted (Claude), human review required.  Part of the lemire8 superoptimization search; see README.md. */
/* For each form-7 solution: smallest number of 16-bit chunks of Z that still covers all invalid inputs
   (mask cost in movz/movk instructions), and the K cost (16-bit chunks of K). */
#include <stdint.h>
#include <stdio.h>
static uint32_t inv[1 << 24]; static size_t ni;
static int covers(uint64_t K, uint64_t M) {
    for (size_t i = 0; i < ni; i++) { uint64_t d = inv[i], P = d * 0x640a01ull; if (!(((d + K) | d | P) & M)) return 0; }
    return 1;
}
int main(void) {
    for (uint32_t a = 0; a < 256; a++) for (uint32_t b = 0; b < 256; b++) for (uint32_t c = 0; c < 256; c++) {
        uint32_t d = a << 8 | b << 16 | c << 24;
        if (!(a <= 9 && b <= 9 && c <= 9 && 100 * a + 10 * b + c <= 255)) inv[ni++] = d;
    }
    unsigned long long K, Z; int f, best = 9;
    while (scanf(" FORM %d K=0x%llx Z=0x%llx", &f, &K, &Z) == 3) {
        int kc = ((K & 0xFFFF) != 0) + ((K >> 16) != 0);
        for (int s = 1; s < 16; s++) {
            uint64_t M = 0; int mc = 0;
            for (int c = 0; c < 4; c++) if (s >> c & 1) { M |= Z & (0xFFFFull << (16 * c)); mc++; }
            if (mc + kc > best) continue;
            if (covers(K, M)) { if (mc + kc < best) best = mc + kc; printf("K=0x%08llx (%d)  M=0x%016llx (%d chunks)\n", K, kc, (unsigned long long)M, mc); }
        }
    }
    fprintf(stderr, "best constant cost %d\n", best);
}
