/* x/7: the hardware divide against the correct multiply-high with the add-and-shift fixup (identical). */
#define FUNCS_NAME "x/7 vs multiply-high with fixup"
static inline uint32_t F(uint32_t x) { return x / 7u; }
static inline uint32_t G(uint32_t x) { uint32_t t = (uint32_t)(((uint64_t)x * 0x24924925ull) >> 32); return (((x - t) >> 1) + t) >> 2; }
