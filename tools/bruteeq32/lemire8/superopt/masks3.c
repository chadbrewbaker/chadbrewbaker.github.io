/* AI-assisted (Claude), human review required.  Part of the lemire8 superoptimization search; see README.md. */
/* form 8 (u = (d+K) | d | (P >> sh), 64-bit orr), tested with a 32-bit tst: masks are 32-bit logical immediates
   inside the low half of Z; also report the cheapest register mask (16-bit chunks) and K cost. */
#include <stdint.h>
#include <stdio.h>
static uint32_t imm[2000]; static int ni_;
static void gen(void) {
    for (int e = 2; e <= 32; e <<= 1) for (int r = 1; r < e; r++) for (int rot = 0; rot < e; rot++) {
        uint32_t em = e == 32 ? ~0u : (1u << e) - 1, el = (1u << r) - 1;
        el = rot ? ((el >> rot) | (el << (e - rot))) & em : el;
        uint32_t m = 0; for (int i = 0; i < 32; i += e) m |= el << i;
        int dup = 0; for (int j = 0; j < ni_; j++) if (imm[j] == m) dup = 1;
        if (!dup) imm[ni_++] = m;
    }
}
static uint32_t inv[1 << 24]; static size_t ni;
static int covers(int sh, uint64_t K, uint32_t M) {
    for (size_t i = 0; i < ni; i++) { uint64_t d = inv[i], P = d * 0x640a01ull; if (!((uint32_t)((d + K) | d | (P >> sh)) & M)) return 0; }
    return 1;
}
int main(void) {
    gen(); fprintf(stderr, "%d 32-bit logical immediates\n", ni_);
    for (uint32_t a = 0; a < 256; a++) for (uint32_t b = 0; b < 256; b++) for (uint32_t c = 0; c < 256; c++) {
        uint32_t d = a << 8 | b << 16 | c << 24;
        if (!(a <= 9 && b <= 9 && c <= 9 && 100 * a + 10 * b + c <= 255)) inv[ni++] = d;
    }
    unsigned long long K, Z; int f, sh, nimm = 0, n1 = 0;
    while (scanf(" FORM %d SH %d K=0x%llx Z=0x%llx", &f, &sh, &K, &Z) == 4) {
        if (f != 8) continue;
        uint32_t Zl = (uint32_t)Z; int kc = ((K & 0xFFFF) != 0) + ((K >> 16) != 0);
        if (!covers(sh, K, Zl)) continue;
        for (int j = 0; j < ni_; j++) if (!(imm[j] & ~Zl) && covers(sh, K, imm[j])) {
            printf("IMM sh %d K=0x%08llx (%d chunk)  tst #0x%08x\n", sh, K, kc, imm[j]); nimm++; }
        if (kc == 1 || ((Zl & 0xFFFF) == 0) || ((Zl >> 16) == 0)) { printf("CHEAP sh %d K=0x%08llx (%d)  Zlow=0x%08x\n", sh, K, kc, Zl); n1++; }
    }
    fprintf(stderr, "%d immediate solutions, %d cheap-K\n", nimm, n1);
}
