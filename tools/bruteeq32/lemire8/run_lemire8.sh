#!/bin/sh
# AI-assisted (Claude), human review required.
# Exhaustive check of every lemire8.h parser against the naive spec with bruteeq32 (CPU), lengths 0..7, then the
# unvalidated Koekkoek parser on valid strings, then the parse-speed benchmark.  Run from bruteeq32/lemire8.
CC=${CC:-cc}
for c in p_fastswar p_fastswar_bl p_bob p_bob_safe p_mulfirst p_nibble_only p_no_or; do
  for L in 0 1 2 3 4 5 6 7; do
    $CC -O3 -std=c11 -pthread -I. -DLEN=$L -DCAND=$c -DFUNCS='"funcs_lemire.h"' -o /tmp/l8_$$ ../bruteeq32.c || exit 1
    printf 'len=%d %-14s ' $L $c; /tmp/l8_$$ -q
  done
done
for L in 1 2 3; do
  $CC -O3 -std=c11 -pthread -I. -DLEN=$L -DCAND=p_koekkoek -DVALID_ONLY -DFUNCS='"funcs_lemire.h"' -o /tmp/l8_$$ ../bruteeq32.c || exit 1
  printf 'len=%d %-14s (valid strings only) ' $L p_koekkoek; /tmp/l8_$$ -q
done
rm -f /tmp/l8_$$
$CC -O3 -o /tmp/l8b_$$ lemire8bench.c && /tmp/l8b_$$ ${1:-10000000}; rm -f /tmp/l8b_$$
