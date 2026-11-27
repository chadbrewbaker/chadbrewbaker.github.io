# lemire8: bruteeq32 on "Parsing 8-bit integers quickly"

AI-assisted (Claude), human review required.

Challenge: https://lemire.me/blog/2023/11/28/parsing-8-bit-integers-quickly/ (parse a 0-3 character decimal string
into a uint8_t, rejecting bad input). Every parser here reads the 4-byte word, so a parser is a function of
(word, len). For a fixed len it is a unary function on 32 bits, which bruteeq32 checks exhaustively against the
naive spec. Outputs are encoded as `0x100 | value` for valid input and 0 otherwise, so both the accept/reject
decision and the value are compared.

Files: `lemire8.h` (parsers), `funcs_lemire.h` (bruteeq32 adapter, `-DLEN= -DCAND= [-DVALID_ONLY]`),
`lemire8bench.c` (speed), `run_lemire8.sh` (everything).

## Correctness (all 2^32 words, len 0..7, CPU; len 1..3 again on Metal)

| parser | result |
|---|---|
| fastswar (Lemire + Bourguet check) | identical to spec |
| fastswar_bl (new, branch-free) | identical to spec |
| bob (Perforated Bob; shift masked as hardware does) | identical to spec |
| bob_safe (length test first, no UB shift) | identical to spec |
| mulfirst (multiply first, after KWillets) | identical to spec |
| koekkoek (no validation) | identical on valid strings |
| nibble-only check (historical bug) | DIFFER: smallest `":"` (len1 0x3a), `"0:"`, `"0:0"` |
| check without `d \|` (historical bug) | DIFFER: smallest byte 0xCA (len1), `"0\xCA"`, `"0\xCA0"` |

For len >= 8 every parser and the spec return 0 by their length test. All 53 CPU checks, their compiles and the
benchmark took 32 s; each GPU check takes 0.02-0.05 s.

## Speed (M2 Ultra, Apple clang -O3, 20M strings, ns per parse)

| parser | valid 0..255 | 50% invalid |
|---|---|---|
| naive | 3.78 | 4.40 |
| fastswar | 1.51 | 2.94 |
| fastswar_bl | 1.62 | 1.59 |
| bob | 1.65 | 1.61 |
| bob_safe | 1.71 | 3.06 |
| mulfirst | 1.88 | 3.21 |
| koekkoek (unvalidated) | 1.19 | 1.20 |

The early `len == 0 || len > 3` return is the cost on mixed input: it mispredicts when lengths are random. Folding
the length test into the mask (fastswar_bl) keeps the valid-input speed within ~0.1 ns and halves the mixed-input
time. gcc 11 compiles `bob` with a branch (5.3 ns mixed on the aarch64 VM), while Apple clang does not, so
fastswar_bl is the portable choice.

## Lean proofs

`Lemire8.lean` (from the author's perf_lean project; needs Mathlib) models each parser in `BitVec 32`, copying the C operation by operation.
`bv_decide` then proves the models equal to the naive parser for all 2^32 words and all 2^32 lengths:
fastswar, fastswar_bl, bob, bob_safe, mulfirst, and the NEON udot lane algorithm (all `uint8_t` lengths). Also
proved: Koekkoek is correct on valid strings, Bourguet's range test (`value < 256` iff digits ≤ "255"), both bug
counterexamples and their minimality, and that all three bytes must be read. `#guard` lines tie the Lean models
to the C outputs on 40 inputs (from `l8vec.c`). Trust base: the `bv_decide` LRAT checker run natively (an
auxiliary axiom per theorem), and the hand translation from C to Lean, which the guards spot-check.

## Batch parsing (lemire8batch.c, M2 Ultra, 20M strings, ns per parse)

| parser, inlined in a loop | valid | 50% invalid |
|---|---|---|
| naive | 3.84 | 4.52 |
| fastswar (Apple clang does not vectorize it) | 0.90 | 2.22 |
| fastswar_bl (vectorized) | 0.49 | 0.49 |
| bob (vectorized) | 0.56 | 0.52 |
| neon_udot (new, hand-written) | **0.31** | **0.32** |

neon_udot handles 16 strings per iteration. It tests digits bytewise and forms the value with one UDOT against
weights (100,10,1)/(10,1)/(1) looked up by length with TBL, so it needs no shift, multiply-high or byte swap.
`lemire8batch -x` checks every compiled batch parser against p_ref on all 2^32 words at lengths 0..8 and 255:
all identical, 14 s on 24 cores.

## Superoptimized test

An exhaustive constant search (`superopt/`) found a single mask test: `((d + 0x76060000) | d | (P >> 1)) &
0x80707c7f == 0`, where `P = d * 0x640a01` is the product already computed for the value. It replaces both the
digit test and the byte-swap range test. It is proved for all words and lengths (`so_eq`, `so32_eq`) and checked
by bruteeq32 and `lemire8batch -x`.

In the vectorized loop, `so32` takes 0.37 ns per parse against 0.50 for fastswar_bl (27% faster; 77 vs 108
instructions per 16 strings). One string per call is a tie. Details in `superopt/README.md`.
