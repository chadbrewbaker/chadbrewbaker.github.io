/* AI-assisted (Claude), human review required.
   bruteeq32_metal — the same check as bruteeq32 on an Apple GPU.  The functions header is compiled twice: into this
   host program (to re-check and print a counterexample on the CPU) and, at run time, into a Metal kernel.

   Build:  cc -O2 -fobjc-arc -DFUNCS='"funcs_div7.h"' -o bruteeq32_metal bruteeq32_metal.m -framework Metal -framework Foundation
   Run:    ./bruteeq32_metal [-r repeats] [-p inputs_per_thread]
   Exit:   0 identical, 1 counterexample (smallest), 2 error.

   Header rules for the GPU side: plain C arithmetic on uint32_t/uint64_t, `static inline` functions, constants as
   #define (a `static const` global is not allowed at Metal program scope); __builtin_popcount / __builtin_clz map to
   Metal popcount / clz.  G is evaluated at x + z with z a run-time zero, so the Metal compiler cannot fold F == G. */
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

#ifndef FUNCS
#define FUNCS "funcs_div7.h"
#endif
#include FUNCS
#ifndef FUNCS_NAME
#define FUNCS_NAME FUNCS
#endif

static double now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec + 1e-9 * t.tv_nsec; }

static const char *prelude =
    "#include <metal_stdlib>\n"
    "using namespace metal;\n"
    "#define uint32_t uint\n"
    "#define uint64_t ulong\n"
    "#define __builtin_popcount(x) popcount((uint)(x))\n"
    "#define __builtin_clz(x) clz((uint)(x))\n";
static const char *kernel_src =
    "\nkernel void chk(device atomic_uint *found [[buffer(0)]], device atomic_uint *least [[buffer(1)]],\n"
    "                constant uint &z [[buffer(2)]], constant uint &per [[buffer(3)]],\n"
    "                uint gid [[thread_position_in_grid]]) {\n"
    "    uint base = gid * per, acc = 0;\n"
    "    for (uint i = 0; i < per; i++) { uint x = base + i; acc |= F(x) ^ G(x + z); }\n"
    "    if (acc) {\n"
    "        for (uint i = 0; i < per; i++) { uint x = base + i; if (F(x) != G(x + z)) {\n"
    "            atomic_fetch_min_explicit(least, x, memory_order_relaxed);\n"
    "            atomic_store_explicit(found, 1u, memory_order_relaxed); break; } }\n"
    "    }\n"
    "}\n";

int main(int argc, char **argv) {
    @autoreleasepool {
        int reps = 1; uint32_t per = 256;
        for (int i = 1; i < argc; i++) {
            if (!strcmp(argv[i], "-r") && i + 1 < argc) reps = atoi(argv[++i]);
            else if (!strcmp(argv[i], "-p") && i + 1 < argc) per = (uint32_t)atoi(argv[++i]);
            else { fprintf(stderr, "usage: %s [-r repeats] [-p inputs_per_thread (power of two)]\n", argv[0]); return 2; }
        }
        if (per == 0 || (per & (per - 1)) || per > (1u << 16)) { fprintf(stderr, "-p must be a power of two <= 65536\n"); return 2; }
        NSString *hdr = [NSString stringWithContentsOfFile:@FUNCS encoding:NSUTF8StringEncoding error:nil];
        if (!hdr) { fprintf(stderr, "cannot read %s (run from the directory that holds it)\n", FUNCS); return 2; }
        id<MTLDevice> dev = MTLCreateSystemDefaultDevice();
        if (!dev) { fprintf(stderr, "no Metal device\n"); return 2; }
        NSString *src = [NSString stringWithFormat:@"%s%@%s", prelude, hdr, kernel_src];
        NSError *err = nil;
        double tc = now();
        id<MTLLibrary> lib = [dev newLibraryWithSource:src options:nil error:&err];
        if (!lib) { fprintf(stderr, "Metal compile failed: %s\n", err.localizedDescription.UTF8String); return 2; }
        id<MTLComputePipelineState> pso = [dev newComputePipelineStateWithFunction:[lib newFunctionWithName:@"chk"] error:&err];
        if (!pso) { fprintf(stderr, "pipeline failed: %s\n", err.localizedDescription.UTF8String); return 2; }
        tc = now() - tc;
        id<MTLCommandQueue> q = [dev newCommandQueue];
        id<MTLBuffer> found = [dev newBufferWithLength:4 options:MTLResourceStorageModeShared];
        id<MTLBuffer> least = [dev newBufferWithLength:4 options:MTLResourceStorageModeShared];
        uint32_t zero = 0;
        uint64_t threads = (1ull << 32) / per;
        NSUInteger tg = pso.maxTotalThreadsPerThreadgroup;
        double best = 1e300;
        for (int r = 0; r < reps; r++) {
            *(uint32_t *)found.contents = 0; *(uint32_t *)least.contents = 0xFFFFFFFFu;
            double t0 = now();
            id<MTLCommandBuffer> cb = [q commandBuffer];
            id<MTLComputeCommandEncoder> enc = [cb computeCommandEncoder];
            [enc setComputePipelineState:pso];
            [enc setBuffer:found offset:0 atIndex:0];
            [enc setBuffer:least offset:0 atIndex:1];
            [enc setBytes:&zero length:4 atIndex:2];
            [enc setBytes:&per length:4 atIndex:3];
            [enc dispatchThreads:MTLSizeMake((NSUInteger)threads, 1, 1) threadsPerThreadgroup:MTLSizeMake(tg, 1, 1)];
            [enc endEncoding];
            [cb commit];
            [cb waitUntilCompleted];
            double d = now() - t0; if (d < best) best = d;
            if (cb.error) { fprintf(stderr, "GPU error: %s\n", cb.error.localizedDescription.UTF8String); return 2; }
        }
        fprintf(stderr, "%s on %s: 4294967296 inputs in %.4f s (%.1f G inputs/s, %u per thread, kernel compile %.3f s)\n",
                FUNCS_NAME, dev.name.UTF8String, best, 4.294967296 / best, per, tc);
        if (*(uint32_t *)found.contents == 0) { printf("IDENTICAL on [0x00000000, 0xffffffff]\n"); return 0; }
        uint32_t x = *(uint32_t *)least.contents;
        if (F(x) == G(x)) { fprintf(stderr, "GPU reported 0x%08x but the CPU finds F == G there\n", x); return 2; }
        printf("DIFFER: smallest counterexample x = 0x%08x (%u): F(x) = 0x%08x, G(x) = 0x%08x\n", x, x, F(x), G(x));
        return 1;
    }
}
