/* bruteeq32 functions file for lemire8: F = specification, G = candidate CAND, both at string length LEN; the 32-bit
   input is the 4-byte word read from the string.  Build with -DLEN=1 -DCAND=p_fastswar, etc.  With -DVALID_ONLY the
   comparison is restricted to valid strings (for unvalidated parsers such as p_koekkoek). */
#include "lemire8.h"
#ifndef LEN
#define LEN 3
#endif
#ifndef CAND
#define CAND p_fastswar
#endif
#define STR_(a) #a
#define STR(a) STR_(a)
#define FUNCS_NAME "lemire8 " STR(CAND) " len=" STR(LEN)
static inline uint32_t F(uint32_t x) { return p_ref(x, LEN); }
#ifdef VALID_ONLY
static inline uint32_t G(uint32_t x) { uint32_t r = p_ref(x, LEN); return r ? (0x100u | CAND(x, LEN)) : 0; }
#else
static inline uint32_t G(uint32_t x) { return CAND(x, LEN); }
#endif
