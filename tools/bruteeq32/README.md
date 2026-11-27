# bruteeq32

Checks that two unary functions on 32-bit values agree on all 2^32 inputs, using every core. Prints
`IDENTICAL` (exit 0) or the smallest counterexample (exit 1). AI-assisted (Claude), human review required.

    cc -O3 -std=c11 -pthread -DFUNCS='"funcs_div3.h"' -o bruteeq32 bruteeq32.c
    ./bruteeq32                 # all cores, chunks of 2^20
    ./bruteeq32 -t 8 -c 18      # 8 threads, chunks of 2^18
    ./bruteeq32 -l 0x1000 -h 0xFFFF   # a sub-range, inclusive
    ./bruteeq32 -r 5            # benchmark: best of 5 runs

Write your pair as `static inline uint32_t F(uint32_t)` and `G` in a header (see `funcs_*.h`) and pass it with
`-DFUNCS='"file.h"'`. Compiling them in lets the compiler inline and vectorize the check; a block of 4096 inputs is
OR-reduced branch-free and only rescanned when it contains a mismatch.

Trust: if the compiler can prove F == G symbolically it removes the loop (clang does this for SWAR popcount against
`__builtin_popcount`: "6000 G inputs/s"). That is a compiler proof, not an evaluation. Build with `-DBRUTEEQ_OPAQUE`
to force every input through both functions, and put hand-written machine code in `__asm__ volatile` so it is executed
as written.

## GPU version (Apple Metal)

    cc -O2 -fobjc-arc -DFUNCS='"funcs_div7.h"' -o bruteeq32_metal bruteeq32_metal.m -framework Metal -framework Foundation
    ./bruteeq32_metal            # run from this directory: the header is also compiled as a Metal kernel at run time

The same header runs on the GPU (constants as `#define`, not `static const` globals; `__builtin_popcount` /
`__builtin_clz` are mapped to Metal's). The CPU re-checks any counterexample the GPU reports. Each GPU thread checks 256
consecutive inputs (`-p`; 16–1024 is flat, 4 or 16384 lose ~15%).

## Performance on the M2 Ultra (2^32 inputs, best of 5, G inputs/s)

| pair | v1 CPU opaque, 24 thr | CPU opaque, 1 thr | CPU opaque, 24 thr | GPU (76 cores) |
|---|---|---|---|---|
| x/3 vs multiply-high | 23.5 | 4.1 | 65–76 | 418 |
| x/7 vs multiply-high + fixup | 16.4 | 3.3 | 54–61 | 315 |
| floor average | 21.6 | 5.4 | 88–99 | 673 |
| clz binary search vs builtin | 9.6 | 2.0 | 35 | 328 |
| SWAR popcount vs builtin | 32.8 | 6.3 | 112 | 376 |
| bit reverse swaps vs loop | 40.1 | 8.3 | 146–148 | 1178 |

What changed from v1 (kept in `bench/`): the block loop now has a constant trip count and a 32-bit induction
variable, so clang vectorizes it (4 lanes × interleave 4); the opaque barrier is one empty asm per 4096-input block
instead of per input; threads ask for performance-core QoS. Opaque mode went from 2.3–3.7× slower than normal mode to
within ~10–40% of it. CPU scaling is near-linear over the 16 performance cores (3.3 → 51 G inputs/s for x/7) and the 8
efficiency cores add ~20%. On the GPU a full 2^32 sweep takes 4–16 ms plus ~60 ms to compile the kernel once.

Chunk size: threads pull chunks from an atomic counter. Each pull costs ~10–100 ns, so any chunk ≥ 2^16 inputs makes
scheduling overhead negligible; chunks ≥ 2^26 hurt load balance and early stopping. The default 2^20 (4096 chunks)
sits in the flat middle; `bench.sh` sweeps it on your machine.

Use SAT/SMT instead once the input space is beyond ~2^40 (two 32-bit arguments = 2^64 inputs).
