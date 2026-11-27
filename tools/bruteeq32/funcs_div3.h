/* Division by 3 as multiply-high (identical on all 32-bit inputs; cf. the divbyconst member). */
#define FUNCS_NAME "x/3 vs (x*0xAAAAAAAB)>>33"
static inline uint32_t F(uint32_t x) { return x / 3u; }
static inline uint32_t G(uint32_t x) { return (uint32_t)(((uint64_t)x * 0xAAAAAAABull) >> 33); }
