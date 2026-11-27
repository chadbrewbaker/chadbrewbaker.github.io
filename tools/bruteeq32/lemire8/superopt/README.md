# Superoptimizing the lemire8 validity test

AI-assisted (Claude), human review required.

**Target.** In fastswar, `d = (x ^ 0x30303030) << 8(4-len)` puts the digits in bytes 1..3 (byte 0 = 0), and the
product `P = d * 0x640a01` is computed anyway for the value. The test "all digits and value ≤ 255" then costs, on
AArch64 in a loop, `add, orr, tst` (digits) + `rev, ccmp` (range) = 5 instructions, plus 3 instructions of
constants in a single call.

**Search.** The search enumerates every 24-bit K (bytes 1..3) for each form below. It is exhaustive over all
2^24 (a, b, c) byte triples: 256 valid, the rest invalid. Each K gets the widest mask Z that is zero on every
valid input, and must then flag every invalid input. Rejected inputs are cached and tried first, CEGIS style.

| form | ops | solutions |
|---|---|---|
| `(d+K) \| P`, `(d+K) ^ P`, `(P+K) \| P`, `(P+K) \| d`, `(d+K) \| P>>32`, `(d-K) \| P`, `(P-K) \| P` | 3 | none |
| `(d+K) \| d \| P` | 4 | 376, but the mask needs bit 32 (3 movz/movk) |
| `(d+K) \| d \| (P >> 1)` (shift free in `orr`) | 4 | 736; K = 0x76060000 (1 movz), 32-bit mask 0x80707c7f (2) |
| `(d+K) \| d \| (P << k)`, k = 6..10 | 4 | many, all need 4-chunk masks |

No solution has a mask that AArch64 can encode as a logical immediate (immmasks*.c checks all 5334 / 1302).

**Result** (`p_so` / `p_so32` in lemire8.h):

- Why it works: `P >> 1` moves "value ≥ 256" (bit 32 of P) onto bit 31, which the same mask tests, so the byte
  swap and the range compare disappear. With K's byte for the hundreds digit = 0, a = 3 is caught by the overflow
  bit, and a ≥ 4 by d's own bits 10..14.
- Separately, the shift count `(0 - 8·len) & 31` is one `neg w, w, lsl #3`, because `lsl` by register masks the
  count. It replaces `add` + `ubfiz`.
- Measured (Apple clang, M2 Ultra):
  - **Vectorized loop:** 77 instructions per 16 strings instead of 108 for fastswar_bl, and 0.37 ns per parse
    instead of 0.50 (27% faster). The hand-written NEON udot parser is at 0.31.
  - **Single call:** a tie, 27 instructions each and about 1.6 ns. Clang keeps `3·len` + `ubfiz` rather than
    `neg`, and does not fold the `>> 1` into the `orr`. The call overhead dominates anyway.

Programs:

- `search1.c FORM [threads]`: forms 0–7.
- `search2.c FORM threads SH`: forms 8 (P >> SH) and 9 (P << SH).
- `masks.c`, `chunks.c`: masks for form-7 output.
- `masks3.c`: 32-bit masks for form-8 output.
