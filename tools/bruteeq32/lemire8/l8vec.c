/* emits Lean #guard lines comparing the Lean models with the C parsers on pseudo-random (x, len) */
#include <stdint.h>
#include <stdio.h>
#include "lemire8.h"
static uint64_t s = 88172645463325252ull;
static uint32_t r(void) { s ^= s << 13; s ^= s >> 7; s ^= s << 17; return (uint32_t)s; }
int main(void) {
  const char *nm[] = {"ref","fastswar","fastswarBl","bob","bobSafe","mulfirst","koekkoek","nibbleOnly","noOr","so","so32"};
  for (int i = 0; i < 40; i++) {
    uint32_t x = r(), len = r() % 6;
    if (i % 2) { x = (x & 0xFF000000u) | (0x30 + r() % 10) | ((0x30 + r() % 10) << 8) | ((0x30 + r() % 10) << 16); len = 1 + r() % 3; }
    if (i % 5 == 4) { x = (x & 0xFFFFFF00u) | (0x3A + r() % 6); }      /* ':'..'?' */
    if (i % 7 == 6) { x = (x & 0xFFFFFF00u) | (0xCA + r() % 6); }      /* 0xCA..0xCF */
    uint32_t v[11] = {p_ref(x,len), p_fastswar(x,len), p_fastswar_bl(x,len), p_bob(x,len), p_bob_safe(x,len),
                     p_mulfirst(x,len), p_koekkoek(x,len), p_nibble_only(x,len), p_no_or(x,len), p_so(x,len), p_so32(x,len)};
    for (int k = 0; k < 11; k++) printf("#guard %s 0x%08x#32 %u#32 == 0x%x#32\n", nm[k], x, len, v[k]);
  }
}
