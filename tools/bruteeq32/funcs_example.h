/* Example: SWAR popcount against the compiler builtin (identical). */
#define FUNCS_NAME "popcount: SWAR vs __builtin_popcount"
static inline uint32_t F(uint32_t x) {
    x = x - ((x >> 1) & 0x55555555u);
    x = (x & 0x33333333u) + ((x >> 2) & 0x33333333u);
    x = (x + (x >> 4)) & 0x0F0F0F0Fu;
    return (x * 0x01010101u) >> 24;
}
static inline uint32_t G(uint32_t x) { return (uint32_t)__builtin_popcount(x); }
