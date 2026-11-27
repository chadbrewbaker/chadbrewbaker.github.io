/* Floor average of x and a constant without overflow: (x & k) + ((x ^ k) >> 1) == (x + k) >> 1 in 64-bit. */
#define FUNCS_NAME "floor((x+k)/2): (x&k)+((x^k)>>1) vs 64-bit sum"
#define K 0xDEADBEEFu   /* a #define, not a static const global, so the header also compiles as Metal */
static inline uint32_t F(uint32_t x) { return (x & K) + ((x ^ K) >> 1); }
static inline uint32_t G(uint32_t x) { return (uint32_t)(((uint64_t)x + K) >> 1); }
