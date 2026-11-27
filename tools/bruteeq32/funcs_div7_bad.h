/* A wrong magic number for x/7: the tool finds the smallest input where it fails. */
#define FUNCS_NAME "x/7 vs (x*0x24924925)>>32 (wrong: needs the add-and-shift fixup)"
static inline uint32_t F(uint32_t x) { return x / 7u; }
static inline uint32_t G(uint32_t x) { return (uint32_t)(((uint64_t)x * 0x24924925ull) >> 32); }
