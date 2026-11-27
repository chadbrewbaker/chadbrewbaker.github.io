#!/bin/sh
# Sweep threads and chunk sizes for one functions file: ./bench.sh funcs_div3.h
F=${1:-funcs_example.h}
cc -O3 -std=c11 -pthread -DFUNCS="\"$F\"" -o bruteeq32_bench bruteeq32.c || exit 2
N=$( (sysctl -n hw.ncpu 2>/dev/null || nproc) )
for t in 1 2 4 $N; do for c in 14 16 18 20 22 24 26; do
  printf "threads %2s chunk 2^%-2s " "$t" "$c"; ./bruteeq32_bench -t "$t" -c "$c" 2>&1 >/dev/null | sed 's/.*in //'
done; done
