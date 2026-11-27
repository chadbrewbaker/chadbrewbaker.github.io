/* Count leading zeros: branch-free binary search against the builtin (x = 0 mapped to 32 on both sides). */
#define FUNCS_NAME "clz: binary search vs __builtin_clz"
static inline uint32_t F(uint32_t x) {
    uint32_t n = 0, y;
    y = (x <= 0x0000FFFFu) << 4; n += y; x <<= y;
    y = (x <= 0x00FFFFFFu) << 3; n += y; x <<= y;
    y = (x <= 0x0FFFFFFFu) << 2; n += y; x <<= y;
    y = (x <= 0x3FFFFFFFu) << 1; n += y; x <<= y;
    y = (x <= 0x7FFFFFFFu);      n += y; x <<= y;
    return n + (x == 0);
}
static inline uint32_t G(uint32_t x) { return x ? (uint32_t)__builtin_clz(x) : 32u; }
