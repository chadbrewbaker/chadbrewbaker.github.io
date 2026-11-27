/-
AI-assisted (Claude), human review required.

**Parsing 8-bit integers quickly (Lemire, 2023): the SWAR parsers are equal to the naive parser for every 4-byte
word and every 32-bit length.** A parser reads the string as a little-endian 32-bit word `x` (`str[i]` is byte `i`)
and its length `len`; it returns `0x100 ||| value` on valid input and `0` otherwise, so both the accept/reject
decision and the value are compared. Bytes at positions `≥ len` are arbitrary. The models below copy the C in
`bruteeq32/lemire8/lemire8.h` operation for operation (`uint32_t` arithmetic is `BitVec 32`); the `#guard` lines
at the end check them against the C outputs on 40 pseudo-random inputs (11 functions) (`bruteeq32/lemire8/l8vec.c`).

All universal statements are bit-blasted by `bv_decide` over all `2³²` words *and* all `2³²` lengths (bruteeq32
covered lengths 0 … 7).

* `fastswar_eq`, `fastswarBl_eq`, `bob_eq`, `bobSafe_eq`, `mulfirst_eq`: the five validated parsers equal `ref`.
* `udot_eq`: the lane computation of the new NEON parser (`b_neon_udot`: bytewise digit test, value by one dot
  product with weights `(100,10,1)/(10,1)/(1)` chosen by length) equals `ref` for every word and every `uint8_t`
  length. The compiled NEON code itself is checked exhaustively by `lemire8batch -x`.
* `so_eq`, `so32_eq`: the superoptimized test (one mask test on `(d + 0x76060000) | d | (P >> 1)`, no byte swap,
  no range compare), in 64-bit-product and 32-bit-lane forms, equals `ref`.
* `koekkoek_valid`: Koekkoek's unvalidated parser returns the right value on every valid string.
* `range_lex`: for a 3-digit string, `value < 256` iff the big-endian digit word is `≤ 0x020505` ("255"), the
  comparison Bourguet's check uses.
* `nibbleOnly_bug`, `noOr_bug`: the two historical bugs accept `":"` and byte `0xCA`; `nibbleOnly_min`,
  `noOr_min`: these are the smallest 1-character counterexamples (as bruteeq32 reported).
* `digits_lower`: any correct parser's output depends on each of the first three bytes (for `len = 3`), so a
  correct parser must read all of them.
-/
import Mathlib

namespace PerfLean.AC.Lemire8

abbrev W := BitVec 32

/-- `bswap32_`, as in the C (shifts and masks). -/
def bswap (v : W) : W :=
  (v >>> 24) ||| ((v >>> 8) &&& 0xFF00#32) ||| ((v <<< 8) &&& 0xFF0000#32) ||| (v <<< 24)

/-- Digit `i` of the string: `(str[i] - '0') & 0xFF`. -/
def dig (x : W) (i : Nat) : W := (((x >>> (8 * i)) &&& 0xFF#32) - 0x30#32) &&& 0xFF#32

def tag (n : W) : W := 0x100#32 ||| n

/-- The specification: Lemire's `parse_uint8_naive` with its loop unrolled. -/
def ref (x len : W) : W :=
  if len = 1#32 then (if dig x 0 ≤ 9#32 then tag (dig x 0) else 0#32)
  else if len = 2#32 then
    (if dig x 0 ≤ 9#32 ∧ dig x 1 ≤ 9#32 then tag (dig x 0 * 10#32 + dig x 1) else 0#32)
  else if len = 3#32 then
    (if dig x 0 ≤ 9#32 ∧ dig x 1 ≤ 9#32 ∧ dig x 2 ≤ 9#32 ∧
        dig x 0 * 100#32 + dig x 1 * 10#32 + dig x 2 < 256#32
      then tag (dig x 0 * 100#32 + dig x 1 * 10#32 + dig x 2) else 0#32)
  else 0#32

/-- Lemire's `parse_uint8_fastswar` with Bourguet's validation. -/
def fastswar (x len : W) : W :=
  if len = 0#32 ∨ 3#32 < len then 0#32 else
  let d := (x ^^^ 0x30303030#32) <<< ((4#32 - len) * 8#32)
  let num := ((0x640a01#32 * d) >>> 24) &&& 0xFF#32
  if ((d ||| (0x06060606#32 + d)) &&& 0xF0F0F0F0#32) = 0#32 ∧ bswap d ≤ 0x020505#32
  then tag num else 0#32

/-- Branch-free fastswar: masked shift count, length test folded into the mask. -/
def fastswarBl (x len : W) : W :=
  let okl : W := if len - 1#32 < 3#32 then 1#32 else 0#32
  let d := (x ^^^ 0x30303030#32) <<< (((4#32 - len) * 8#32) &&& 31#32)
  let alld : W := if ((d ||| (0x06060606#32 + d)) &&& 0xF0F0F0F0#32) = 0#32 then 1#32 else 0#32
  let num := ((0x640a01#32 * d) >>> 24) &&& 0xFF#32
  let rng : W := if bswap d ≤ 0x020505#32 then 1#32 else 0#32
  (tag num) &&& (0#32 - (okl &&& alld &&& rng))

/-- Perforated Bob's version; the shift count is masked to 5 bits as the hardware does. -/
def bob (x len : W) : W :=
  let d := (x ^^^ 0x303030#32) <<< (((len ^^^ 3#32) * 8#32) &&& 31#32)
  let num := ((0x640a01#32 * d) >>> 16) &&& 0xFF#32
  if (((d + 0x767676#32) ||| d) &&& 0x808080#32) = 0#32 ∧ (len ^^^ 3#32) < 3#32 ∧
      bswap d ≤ 0x020505ff#32
  then tag num else 0#32

/-- Bob's version with the length test first. -/
def bobSafe (x len : W) : W :=
  if 2#32 < len - 1#32 then 0#32 else
  let d := (x ^^^ 0x303030#32) <<< ((3#32 - len) * 8#32)
  let num := ((0x640a01#32 * d) >>> 16) &&& 0xFF#32
  if (((d + 0x767676#32) ||| d) &&& 0x808080#32) = 0#32 ∧ bswap d ≤ 0x020505ff#32
  then tag num else 0#32

/-- Multiply first, pick the value byte by length. -/
def mulfirst (x len : W) : W :=
  if 2#32 < len - 1#32 then 0#32 else
  let d := x ^^^ 0x303030#32
  let dm := d &&& (0xFFFFFF#32 >>> ((3#32 - len) * 8#32))
  let num := ((0x640a01#32 * d) >>> (8#32 * (len - 1#32))) &&& 0xFF#32
  if (((dm + 0x767676#32) ||| dm) &&& 0x808080#32) = 0#32 ∧
      (len ≠ 3#32 ∨ bswap (dm <<< 8) ≤ 0x020505#32)
  then tag num else 0#32

/-- Koekkoek's unvalidated version. -/
def koekkoek (x len : W) : W :=
  ((0x640a01#32 * (x &&& 0x000F0F0F#32)) >>> (((len <<< 3) - 8#32) &&& 0x18#32)) &&& 0xFF#32

/-- Historical bug 1: only the high nibbles are tested. -/
def nibbleOnly (x len : W) : W :=
  if len = 0#32 ∨ 3#32 < len then 0#32 else
  let d := (x ^^^ 0x30303030#32) <<< ((4#32 - len) * 8#32)
  let num := ((0x640a01#32 * d) >>> 24) &&& 0xFF#32
  if (d &&& 0xF0F0F0F0#32) = 0#32 ∧ bswap d ≤ 0x020505#32 then tag num else 0#32

/-- Historical bug 2: the `d |` term is missing. -/
def noOr (x len : W) : W :=
  if len = 0#32 ∨ 3#32 < len then 0#32 else
  let d := (x ^^^ 0x30303030#32) <<< ((4#32 - len) * 8#32)
  let num := ((0x640a01#32 * d) >>> 24) &&& 0xFF#32
  if ((0x06060606#32 + d) &&& 0xF0F0F0F0#32) = 0#32 ∧ bswap d ≤ 0x020505#32 then tag num else 0#32

/-- Weight table of the NEON parser, indexed by `4·len + position` (TBL returns 0 for an index ≥ 16). -/
def wt (i : BitVec 8) : BitVec 8 :=
  if i = 4#8 then 1#8 else if i = 8#8 then 10#8 else if i = 9#8 then 1#8
  else if i = 12#8 then 100#8 else if i = 13#8 then 10#8 else if i = 14#8 then 1#8 else 0#8

/-- One lane of `b_neon_udot` (lemire8batch.c): bytewise digit test inside the string, value by a dot product with
length-selected weights, `len` is the `uint8_t` from the length array. All byte arithmetic wraps mod 256. -/
def udot (x : W) (lb : BitVec 8) : W :=
  let b (i : Nat) : BitVec 8 := x.extractLsb' (8 * i) 8
  let d (i : Nat) : BitVec 8 := b i - 0x30#8
  let bad (i : Nat) : Bool := decide (9#8 < d i) && decide (BitVec.ofNat 8 i < lb)
  let w (i : Nat) : BitVec 8 := wt ((lb <<< 2) + BitVec.ofNat 8 i)
  let term (i : Nat) : W := (d i).zeroExtend 32 * (w i).zeroExtend 32
  let num := term 0 + term 1 + term 2 + term 3
  if lb - 1#8 < 3#8 ∧ bad 0 = false ∧ bad 1 = false ∧ bad 2 = false ∧ bad 3 = false ∧ num < 256#32
  then tag (num &&& 0xFF#32) else 0#32

theorem udot_eq (x : W) (lb : BitVec 8) : udot x lb = ref x (lb.zeroExtend 32) := by
  simp only [udot, wt, ref, dig, tag]; bv_decide

/-- Superoptimized test (found by exhaustive constant search): one mask test on
`(d + 0x76060000) | d | (P >> 1)` with `P = d · 0x640a01` as a 64-bit product replaces the digit test and the
byte-swap range test. The shift count `(0 − 8·len) & 31` is one `neg` on AArch64. -/
def so (x len : W) : W :=
  let d := (x ^^^ 0x30303030#32) <<< ((0#32 - (len <<< 3)) &&& 31#32)
  let D : BitVec 64 := d.zeroExtend 64
  let P := D * 0x640a01#64
  let u : W := ((d + 0x76060000#32) ||| d) ||| (P >>> 1).truncate 32
  let ok : W := if (u &&& 0x80707c7f#32) = 0#32 ∧ len - 1#32 < 3#32 then 1#32 else 0#32
  tag ((P >>> 24).truncate 32 &&& 0xFF#32) &&& (0#32 - ok)

/-- The same test in 32-bit lanes: `p = (d >> 1) · 0x640a01`. -/
def so32 (x len : W) : W :=
  let d := (x ^^^ 0x30303030#32) <<< ((0#32 - (len <<< 3)) &&& 31#32)
  let p := (d >>> 1) * 0x640a01#32
  let u := (d + 0x76060000#32) ||| d ||| p
  let ok : W := if (u &&& 0x80707c7f#32) = 0#32 ∧ len - 1#32 < 3#32 then 1#32 else 0#32
  tag ((p >>> 23) &&& 0xFF#32) &&& (0#32 - ok)

theorem so_eq (x len : W) : so x len = ref x len := by
  simp only [so, ref, dig, tag]; bv_decide

theorem so32_eq (x len : W) : so32 x len = ref x len := by
  simp only [so32, ref, dig, tag]; bv_decide

theorem fastswar_eq (x len : W) : fastswar x len = ref x len := by
  simp only [fastswar, ref, dig, tag, bswap]; bv_decide

theorem fastswarBl_eq (x len : W) : fastswarBl x len = ref x len := by
  simp only [fastswarBl, ref, dig, tag, bswap]; bv_decide

theorem bob_eq (x len : W) : bob x len = ref x len := by
  simp only [bob, ref, dig, tag, bswap]; bv_decide

theorem bobSafe_eq (x len : W) : bobSafe x len = ref x len := by
  simp only [bobSafe, ref, dig, tag, bswap]; bv_decide

theorem mulfirst_eq (x len : W) : mulfirst x len = ref x len := by
  simp only [mulfirst, ref, dig, tag, bswap]; bv_decide

theorem koekkoek_valid (x len : W) (h : ref x len ≠ 0#32) : ref x len = tag (koekkoek x len) := by
  revert h; simp only [koekkoek, ref, dig, tag]; bv_decide

/-- Bourguet's range test: for three digits, `100a + 10b + c < 256 ↔ (a, b, c) ≤ (2, 5, 5)` lexicographically. -/
theorem range_lex (x : W) (h0 : dig x 0 ≤ 9#32) (h1 : dig x 1 ≤ 9#32) (h2 : dig x 2 ≤ 9#32) :
    dig x 0 * 100#32 + dig x 1 * 10#32 + dig x 2 < 256#32 ↔
      (dig x 0 <<< 16 ||| dig x 1 <<< 8 ||| dig x 2) ≤ 0x020505#32 := by
  revert h0 h1 h2; simp only [dig]; bv_decide

theorem nibbleOnly_bug : nibbleOnly 0x3a#32 1#32 = 0x10a#32 ∧ ref 0x3a#32 1#32 = 0#32 := by decide
theorem noOr_bug : noOr 0xca#32 1#32 = 0x1fa#32 ∧ ref 0xca#32 1#32 = 0#32 := by decide

theorem nibbleOnly_min (x : W) (h : x < 0x3a#32) : nibbleOnly x 1#32 = ref x 1#32 := by
  revert h; simp only [nibbleOnly, ref, dig, tag, bswap]; bv_decide

theorem noOr_min (x : W) (h : x < 0xca#32) : noOr x 1#32 = ref x 1#32 := by
  revert h; simp only [noOr, ref, dig, tag, bswap]; bv_decide

/-- Every one of the first three bytes matters: changing byte `i` of `"100"` (to `'2'`) changes the answer, so a
correct parser for `len = 3` reads all three bytes. -/
theorem digits_lower :
    ref 0x303031#32 3#32 ≠ ref 0x303032#32 3#32 ∧ ref 0x303031#32 3#32 ≠ ref 0x303231#32 3#32 ∧
    ref 0x303031#32 3#32 ≠ ref 0x323031#32 3#32 := by decide

end PerfLean.AC.Lemire8

namespace PerfLean.AC.Lemire8
#guard ref 0xfbde15b0#32 3#32 == 0x0#32
#guard fastswar 0xfbde15b0#32 3#32 == 0x0#32
#guard fastswarBl 0xfbde15b0#32 3#32 == 0x0#32
#guard bob 0xfbde15b0#32 3#32 == 0x0#32
#guard bobSafe 0xfbde15b0#32 3#32 == 0x0#32
#guard mulfirst 0xfbde15b0#32 3#32 == 0x0#32
#guard koekkoek 0xfbde15b0#32 3#32 == 0x40#32
#guard nibbleOnly 0xfbde15b0#32 3#32 == 0x0#32
#guard noOr 0xfbde15b0#32 3#32 == 0x0#32
#guard so 0xfbde15b0#32 3#32 == 0x0#32
#guard so32 0xfbde15b0#32 3#32 == 0x0#32
#guard ref 0x27313334#32 3#32 == 0x0#32
#guard fastswar 0x27313334#32 3#32 == 0x0#32
#guard fastswarBl 0x27313334#32 3#32 == 0x0#32
#guard bob 0x27313334#32 3#32 == 0x0#32
#guard bobSafe 0x27313334#32 3#32 == 0x0#32
#guard mulfirst 0x27313334#32 3#32 == 0x0#32
#guard koekkoek 0x27313334#32 3#32 == 0xaf#32
#guard nibbleOnly 0x27313334#32 3#32 == 0x0#32
#guard noOr 0x27313334#32 3#32 == 0x0#32
#guard so 0x27313334#32 3#32 == 0x0#32
#guard so32 0x27313334#32 3#32 == 0x0#32
#guard ref 0xc4233f8e#32 1#32 == 0x0#32
#guard fastswar 0xc4233f8e#32 1#32 == 0x0#32
#guard fastswarBl 0xc4233f8e#32 1#32 == 0x0#32
#guard bob 0xc4233f8e#32 1#32 == 0x0#32
#guard bobSafe 0xc4233f8e#32 1#32 == 0x0#32
#guard mulfirst 0xc4233f8e#32 1#32 == 0x0#32
#guard koekkoek 0xc4233f8e#32 1#32 == 0xe#32
#guard nibbleOnly 0xc4233f8e#32 1#32 == 0x0#32
#guard noOr 0xc4233f8e#32 1#32 == 0x0#32
#guard so 0xc4233f8e#32 1#32 == 0x0#32
#guard so32 0xc4233f8e#32 1#32 == 0x0#32
#guard ref 0xc5303131#32 1#32 == 0x101#32
#guard fastswar 0xc5303131#32 1#32 == 0x101#32
#guard fastswarBl 0xc5303131#32 1#32 == 0x101#32
#guard bob 0xc5303131#32 1#32 == 0x101#32
#guard bobSafe 0xc5303131#32 1#32 == 0x101#32
#guard mulfirst 0xc5303131#32 1#32 == 0x101#32
#guard koekkoek 0xc5303131#32 1#32 == 0x1#32
#guard nibbleOnly 0xc5303131#32 1#32 == 0x101#32
#guard noOr 0xc5303131#32 1#32 == 0x101#32
#guard so 0xc5303131#32 1#32 == 0x101#32
#guard so32 0xc5303131#32 1#32 == 0x101#32
#guard ref 0xc4a06a3d#32 1#32 == 0x0#32
#guard fastswar 0xc4a06a3d#32 1#32 == 0x0#32
#guard fastswarBl 0xc4a06a3d#32 1#32 == 0x0#32
#guard bob 0xc4a06a3d#32 1#32 == 0x0#32
#guard bobSafe 0xc4a06a3d#32 1#32 == 0x0#32
#guard mulfirst 0xc4a06a3d#32 1#32 == 0x0#32
#guard koekkoek 0xc4a06a3d#32 1#32 == 0xd#32
#guard nibbleOnly 0xc4a06a3d#32 1#32 == 0x10d#32
#guard noOr 0xc4a06a3d#32 1#32 == 0x0#32
#guard so 0xc4a06a3d#32 1#32 == 0x0#32
#guard so32 0xc4a06a3d#32 1#32 == 0x0#32
#guard ref 0x81383134#32 2#32 == 0x129#32
#guard fastswar 0x81383134#32 2#32 == 0x129#32
#guard fastswarBl 0x81383134#32 2#32 == 0x129#32
#guard bob 0x81383134#32 2#32 == 0x129#32
#guard bobSafe 0x81383134#32 2#32 == 0x129#32
#guard mulfirst 0x81383134#32 2#32 == 0x129#32
#guard koekkoek 0x81383134#32 2#32 == 0x29#32
#guard nibbleOnly 0x81383134#32 2#32 == 0x129#32
#guard noOr 0x81383134#32 2#32 == 0x129#32
#guard so 0x81383134#32 2#32 == 0x129#32
#guard so32 0x81383134#32 2#32 == 0x129#32
#guard ref 0xa30071cb#32 4#32 == 0x0#32
#guard fastswar 0xa30071cb#32 4#32 == 0x0#32
#guard fastswarBl 0xa30071cb#32 4#32 == 0x0#32
#guard bob 0xa30071cb#32 4#32 == 0x0#32
#guard bobSafe 0xa30071cb#32 4#32 == 0x0#32
#guard mulfirst 0xa30071cb#32 4#32 == 0x0#32
#guard koekkoek 0xa30071cb#32 4#32 == 0x68#32
#guard nibbleOnly 0xa30071cb#32 4#32 == 0x0#32
#guard noOr 0xa30071cb#32 4#32 == 0x0#32
#guard so 0xa30071cb#32 4#32 == 0x0#32
#guard so32 0xa30071cb#32 4#32 == 0x0#32
#guard ref 0xa0373333#32 1#32 == 0x103#32
#guard fastswar 0xa0373333#32 1#32 == 0x103#32
#guard fastswarBl 0xa0373333#32 1#32 == 0x103#32
#guard bob 0xa0373333#32 1#32 == 0x103#32
#guard bobSafe 0xa0373333#32 1#32 == 0x103#32
#guard mulfirst 0xa0373333#32 1#32 == 0x103#32
#guard koekkoek 0xa0373333#32 1#32 == 0x3#32
#guard nibbleOnly 0xa0373333#32 1#32 == 0x103#32
#guard noOr 0xa0373333#32 1#32 == 0x103#32
#guard so 0xa0373333#32 1#32 == 0x103#32
#guard so32 0xa0373333#32 1#32 == 0x103#32
#guard ref 0xe4dbf967#32 1#32 == 0x0#32
#guard fastswar 0xe4dbf967#32 1#32 == 0x0#32
#guard fastswarBl 0xe4dbf967#32 1#32 == 0x0#32
#guard bob 0xe4dbf967#32 1#32 == 0x0#32
#guard bobSafe 0xe4dbf967#32 1#32 == 0x0#32
#guard mulfirst 0xe4dbf967#32 1#32 == 0x0#32
#guard koekkoek 0xe4dbf967#32 1#32 == 0x7#32
#guard nibbleOnly 0xe4dbf967#32 1#32 == 0x0#32
#guard noOr 0xe4dbf967#32 1#32 == 0x0#32
#guard so 0xe4dbf967#32 1#32 == 0x0#32
#guard so32 0xe4dbf967#32 1#32 == 0x0#32
#guard ref 0xd537353d#32 3#32 == 0x0#32
#guard fastswar 0xd537353d#32 3#32 == 0x0#32
#guard fastswarBl 0xd537353d#32 3#32 == 0x0#32
#guard bob 0xd537353d#32 3#32 == 0x0#32
#guard bobSafe 0xd537353d#32 3#32 == 0x0#32
#guard mulfirst 0xd537353d#32 3#32 == 0x0#32
#guard koekkoek 0xd537353d#32 3#32 == 0x4d#32
#guard nibbleOnly 0xd537353d#32 3#32 == 0x0#32
#guard noOr 0xd537353d#32 3#32 == 0x0#32
#guard so 0xd537353d#32 3#32 == 0x0#32
#guard so32 0xd537353d#32 3#32 == 0x0#32
#guard ref 0x3975b451#32 5#32 == 0x0#32
#guard fastswar 0x3975b451#32 5#32 == 0x0#32
#guard fastswarBl 0x3975b451#32 5#32 == 0x0#32
#guard bob 0x3975b451#32 5#32 == 0x0#32
#guard bobSafe 0x3975b451#32 5#32 == 0x0#32
#guard mulfirst 0x3975b451#32 5#32 == 0x0#32
#guard koekkoek 0x3975b451#32 5#32 == 0x1#32
#guard nibbleOnly 0x3975b451#32 5#32 == 0x0#32
#guard noOr 0x3975b451#32 5#32 == 0x0#32
#guard so 0x3975b451#32 5#32 == 0x0#32
#guard so32 0x3975b451#32 5#32 == 0x0#32
#guard ref 0x7d313332#32 3#32 == 0x1e7#32
#guard fastswar 0x7d313332#32 3#32 == 0x1e7#32
#guard fastswarBl 0x7d313332#32 3#32 == 0x1e7#32
#guard bob 0x7d313332#32 3#32 == 0x1e7#32
#guard bobSafe 0x7d313332#32 3#32 == 0x1e7#32
#guard mulfirst 0x7d313332#32 3#32 == 0x1e7#32
#guard koekkoek 0x7d313332#32 3#32 == 0xe7#32
#guard nibbleOnly 0x7d313332#32 3#32 == 0x1e7#32
#guard noOr 0x7d313332#32 3#32 == 0x1e7#32
#guard so 0x7d313332#32 3#32 == 0x1e7#32
#guard so32 0x7d313332#32 3#32 == 0x1e7#32
#guard ref 0x470349dd#32 4#32 == 0x0#32
#guard fastswar 0x470349dd#32 4#32 == 0x0#32
#guard fastswarBl 0x470349dd#32 4#32 == 0x0#32
#guard bob 0x470349dd#32 4#32 == 0x0#32
#guard bobSafe 0x470349dd#32 4#32 == 0x0#32
#guard mulfirst 0x470349dd#32 4#32 == 0x0#32
#guard koekkoek 0x470349dd#32 4#32 == 0xa7#32
#guard nibbleOnly 0x470349dd#32 4#32 == 0x0#32
#guard noOr 0x470349dd#32 4#32 == 0x0#32
#guard so 0x470349dd#32 4#32 == 0x0#32
#guard so32 0x470349dd#32 4#32 == 0x0#32
#guard ref 0xec3130ca#32 1#32 == 0x0#32
#guard fastswar 0xec3130ca#32 1#32 == 0x0#32
#guard fastswarBl 0xec3130ca#32 1#32 == 0x0#32
#guard bob 0xec3130ca#32 1#32 == 0x0#32
#guard bobSafe 0xec3130ca#32 1#32 == 0x0#32
#guard mulfirst 0xec3130ca#32 1#32 == 0x0#32
#guard koekkoek 0xec3130ca#32 1#32 == 0xa#32
#guard nibbleOnly 0xec3130ca#32 1#32 == 0x0#32
#guard noOr 0xec3130ca#32 1#32 == 0x1fa#32
#guard so 0xec3130ca#32 1#32 == 0x0#32
#guard so32 0xec3130ca#32 1#32 == 0x0#32
#guard ref 0x1a9fae3d#32 0#32 == 0x0#32
#guard fastswar 0x1a9fae3d#32 0#32 == 0x0#32
#guard fastswarBl 0x1a9fae3d#32 0#32 == 0x0#32
#guard bob 0x1a9fae3d#32 0#32 == 0x0#32
#guard bobSafe 0x1a9fae3d#32 0#32 == 0x0#32
#guard mulfirst 0x1a9fae3d#32 0#32 == 0x0#32
#guard koekkoek 0x1a9fae3d#32 0#32 == 0x13#32
#guard nibbleOnly 0x1a9fae3d#32 0#32 == 0x0#32
#guard noOr 0x1a9fae3d#32 0#32 == 0x0#32
#guard so 0x1a9fae3d#32 0#32 == 0x0#32
#guard so32 0x1a9fae3d#32 0#32 == 0x0#32
#guard ref 0xa4303439#32 3#32 == 0x0#32
#guard fastswar 0xa4303439#32 3#32 == 0x0#32
#guard fastswarBl 0xa4303439#32 3#32 == 0x0#32
#guard bob 0xa4303439#32 3#32 == 0x0#32
#guard bobSafe 0xa4303439#32 3#32 == 0x0#32
#guard mulfirst 0xa4303439#32 3#32 == 0x0#32
#guard koekkoek 0xa4303439#32 3#32 == 0xac#32
#guard nibbleOnly 0xa4303439#32 3#32 == 0x0#32
#guard noOr 0xa4303439#32 3#32 == 0x0#32
#guard so 0xa4303439#32 3#32 == 0x0#32
#guard so32 0xa4303439#32 3#32 == 0x0#32
#guard ref 0x5b2b3b2a#32 2#32 == 0x0#32
#guard fastswar 0x5b2b3b2a#32 2#32 == 0x0#32
#guard fastswarBl 0x5b2b3b2a#32 2#32 == 0x0#32
#guard bob 0x5b2b3b2a#32 2#32 == 0x0#32
#guard bobSafe 0x5b2b3b2a#32 2#32 == 0x0#32
#guard mulfirst 0x5b2b3b2a#32 2#32 == 0x0#32
#guard koekkoek 0x5b2b3b2a#32 2#32 == 0x6f#32
#guard nibbleOnly 0x5b2b3b2a#32 2#32 == 0x0#32
#guard noOr 0x5b2b3b2a#32 2#32 == 0x0#32
#guard so 0x5b2b3b2a#32 2#32 == 0x0#32
#guard so32 0x5b2b3b2a#32 2#32 == 0x0#32
#guard ref 0x95393632#32 2#32 == 0x11a#32
#guard fastswar 0x95393632#32 2#32 == 0x11a#32
#guard fastswarBl 0x95393632#32 2#32 == 0x11a#32
#guard bob 0x95393632#32 2#32 == 0x11a#32
#guard bobSafe 0x95393632#32 2#32 == 0x11a#32
#guard mulfirst 0x95393632#32 2#32 == 0x11a#32
#guard koekkoek 0x95393632#32 2#32 == 0x1a#32
#guard nibbleOnly 0x95393632#32 2#32 == 0x11a#32
#guard noOr 0x95393632#32 2#32 == 0x11a#32
#guard so 0x95393632#32 2#32 == 0x11a#32
#guard so32 0x95393632#32 2#32 == 0x11a#32
#guard ref 0x0f60e072#32 0#32 == 0x0#32
#guard fastswar 0x0f60e072#32 0#32 == 0x0#32
#guard fastswarBl 0x0f60e072#32 0#32 == 0x0#32
#guard bob 0x0f60e072#32 0#32 == 0x0#32
#guard bobSafe 0x0f60e072#32 0#32 == 0x0#32
#guard mulfirst 0x0f60e072#32 0#32 == 0x0#32
#guard koekkoek 0x0f60e072#32 0#32 == 0x0#32
#guard nibbleOnly 0x0f60e072#32 0#32 == 0x0#32
#guard noOr 0x0f60e072#32 0#32 == 0x0#32
#guard so 0x0f60e072#32 0#32 == 0x0#32
#guard so32 0x0f60e072#32 0#32 == 0x0#32
#guard ref 0xdb30393d#32 2#32 == 0x0#32
#guard fastswar 0xdb30393d#32 2#32 == 0x0#32
#guard fastswarBl 0xdb30393d#32 2#32 == 0x0#32
#guard bob 0xdb30393d#32 2#32 == 0x0#32
#guard bobSafe 0xdb30393d#32 2#32 == 0x0#32
#guard mulfirst 0xdb30393d#32 2#32 == 0x0#32
#guard koekkoek 0xdb30393d#32 2#32 == 0x8b#32
#guard nibbleOnly 0xdb30393d#32 2#32 == 0x18b#32
#guard noOr 0xdb30393d#32 2#32 == 0x0#32
#guard so 0xdb30393d#32 2#32 == 0x0#32
#guard so32 0xdb30393d#32 2#32 == 0x0#32
#guard ref 0x923c18cf#32 3#32 == 0x0#32
#guard fastswar 0x923c18cf#32 3#32 == 0x0#32
#guard fastswarBl 0x923c18cf#32 3#32 == 0x0#32
#guard bob 0x923c18cf#32 3#32 == 0x0#32
#guard bobSafe 0x923c18cf#32 3#32 == 0x0#32
#guard mulfirst 0x923c18cf#32 3#32 == 0x0#32
#guard koekkoek 0x923c18cf#32 3#32 == 0x38#32
#guard nibbleOnly 0x923c18cf#32 3#32 == 0x0#32
#guard noOr 0x923c18cf#32 3#32 == 0x0#32
#guard so 0x923c18cf#32 3#32 == 0x0#32
#guard so32 0x923c18cf#32 3#32 == 0x0#32
#guard ref 0xa5383438#32 2#32 == 0x154#32
#guard fastswar 0xa5383438#32 2#32 == 0x154#32
#guard fastswarBl 0xa5383438#32 2#32 == 0x154#32
#guard bob 0xa5383438#32 2#32 == 0x154#32
#guard bobSafe 0xa5383438#32 2#32 == 0x154#32
#guard mulfirst 0xa5383438#32 2#32 == 0x154#32
#guard koekkoek 0xa5383438#32 2#32 == 0x54#32
#guard nibbleOnly 0xa5383438#32 2#32 == 0x154#32
#guard noOr 0xa5383438#32 2#32 == 0x154#32
#guard so 0xa5383438#32 2#32 == 0x154#32
#guard so32 0xa5383438#32 2#32 == 0x154#32
#guard ref 0x0a990b56#32 0#32 == 0x0#32
#guard fastswar 0x0a990b56#32 0#32 == 0x0#32
#guard fastswarBl 0x0a990b56#32 0#32 == 0x0#32
#guard bob 0x0a990b56#32 0#32 == 0x0#32
#guard bobSafe 0x0a990b56#32 0#32 == 0x0#32
#guard mulfirst 0x0a990b56#32 0#32 == 0x0#32
#guard koekkoek 0x0a990b56#32 0#32 == 0xa8#32
#guard nibbleOnly 0x0a990b56#32 0#32 == 0x0#32
#guard noOr 0x0a990b56#32 0#32 == 0x0#32
#guard so 0x0a990b56#32 0#32 == 0x0#32
#guard so32 0x0a990b56#32 0#32 == 0x0#32
#guard ref 0x55353734#32 2#32 == 0x12f#32
#guard fastswar 0x55353734#32 2#32 == 0x12f#32
#guard fastswarBl 0x55353734#32 2#32 == 0x12f#32
#guard bob 0x55353734#32 2#32 == 0x12f#32
#guard bobSafe 0x55353734#32 2#32 == 0x12f#32
#guard mulfirst 0x55353734#32 2#32 == 0x12f#32
#guard koekkoek 0x55353734#32 2#32 == 0x2f#32
#guard nibbleOnly 0x55353734#32 2#32 == 0x12f#32
#guard noOr 0x55353734#32 2#32 == 0x12f#32
#guard so 0x55353734#32 2#32 == 0x12f#32
#guard so32 0x55353734#32 2#32 == 0x12f#32
#guard ref 0x027abf3c#32 5#32 == 0x0#32
#guard fastswar 0x027abf3c#32 5#32 == 0x0#32
#guard fastswarBl 0x027abf3c#32 5#32 == 0x0#32
#guard bob 0x027abf3c#32 5#32 == 0x0#32
#guard bobSafe 0x027abf3c#32 5#32 == 0x0#32
#guard mulfirst 0x027abf3c#32 5#32 == 0x0#32
#guard koekkoek 0x027abf3c#32 5#32 == 0xc#32
#guard nibbleOnly 0x027abf3c#32 5#32 == 0x0#32
#guard noOr 0x027abf3c#32 5#32 == 0x0#32
#guard so 0x027abf3c#32 5#32 == 0x0#32
#guard so32 0x027abf3c#32 5#32 == 0x0#32
#guard ref 0x71353837#32 2#32 == 0x14e#32
#guard fastswar 0x71353837#32 2#32 == 0x14e#32
#guard fastswarBl 0x71353837#32 2#32 == 0x14e#32
#guard bob 0x71353837#32 2#32 == 0x14e#32
#guard bobSafe 0x71353837#32 2#32 == 0x14e#32
#guard mulfirst 0x71353837#32 2#32 == 0x14e#32
#guard koekkoek 0x71353837#32 2#32 == 0x4e#32
#guard nibbleOnly 0x71353837#32 2#32 == 0x14e#32
#guard noOr 0x71353837#32 2#32 == 0x14e#32
#guard so 0x71353837#32 2#32 == 0x14e#32
#guard so32 0x71353837#32 2#32 == 0x14e#32
#guard ref 0x7169c8c5#32 2#32 == 0x0#32
#guard fastswar 0x7169c8c5#32 2#32 == 0x0#32
#guard fastswarBl 0x7169c8c5#32 2#32 == 0x0#32
#guard bob 0x7169c8c5#32 2#32 == 0x0#32
#guard bobSafe 0x7169c8c5#32 2#32 == 0x0#32
#guard mulfirst 0x7169c8c5#32 2#32 == 0x0#32
#guard koekkoek 0x7169c8c5#32 2#32 == 0x3a#32
#guard nibbleOnly 0x7169c8c5#32 2#32 == 0x0#32
#guard noOr 0x7169c8c5#32 2#32 == 0x0#32
#guard so 0x7169c8c5#32 2#32 == 0x0#32
#guard so32 0x7169c8c5#32 2#32 == 0x0#32
#guard ref 0x783236ce#32 2#32 == 0x0#32
#guard fastswar 0x783236ce#32 2#32 == 0x0#32
#guard fastswarBl 0x783236ce#32 2#32 == 0x0#32
#guard bob 0x783236ce#32 2#32 == 0x0#32
#guard bobSafe 0x783236ce#32 2#32 == 0x0#32
#guard mulfirst 0x783236ce#32 2#32 == 0x0#32
#guard koekkoek 0x783236ce#32 2#32 == 0x92#32
#guard nibbleOnly 0x783236ce#32 2#32 == 0x0#32
#guard noOr 0x783236ce#32 2#32 == 0x1f2#32
#guard so 0x783236ce#32 2#32 == 0x0#32
#guard so32 0x783236ce#32 2#32 == 0x0#32
#guard ref 0xc605b6b0#32 3#32 == 0x0#32
#guard fastswar 0xc605b6b0#32 3#32 == 0x0#32
#guard fastswarBl 0xc605b6b0#32 3#32 == 0x0#32
#guard bob 0xc605b6b0#32 3#32 == 0x0#32
#guard bobSafe 0xc605b6b0#32 3#32 == 0x0#32
#guard mulfirst 0xc605b6b0#32 3#32 == 0x0#32
#guard koekkoek 0xc605b6b0#32 3#32 == 0x41#32
#guard nibbleOnly 0xc605b6b0#32 3#32 == 0x0#32
#guard noOr 0xc605b6b0#32 3#32 == 0x0#32
#guard so 0xc605b6b0#32 3#32 == 0x0#32
#guard so32 0xc605b6b0#32 3#32 == 0x0#32
#guard ref 0x3433373f#32 2#32 == 0x0#32
#guard fastswar 0x3433373f#32 2#32 == 0x0#32
#guard fastswarBl 0x3433373f#32 2#32 == 0x0#32
#guard bob 0x3433373f#32 2#32 == 0x0#32
#guard bobSafe 0x3433373f#32 2#32 == 0x0#32
#guard mulfirst 0x3433373f#32 2#32 == 0x0#32
#guard koekkoek 0x3433373f#32 2#32 == 0x9d#32
#guard nibbleOnly 0x3433373f#32 2#32 == 0x19d#32
#guard noOr 0x3433373f#32 2#32 == 0x0#32
#guard so 0x3433373f#32 2#32 == 0x0#32
#guard so32 0x3433373f#32 2#32 == 0x0#32
#guard ref 0x94be57c2#32 3#32 == 0x0#32
#guard fastswar 0x94be57c2#32 3#32 == 0x0#32
#guard fastswarBl 0x94be57c2#32 3#32 == 0x0#32
#guard bob 0x94be57c2#32 3#32 == 0x0#32
#guard bobSafe 0x94be57c2#32 3#32 == 0x0#32
#guard mulfirst 0x94be57c2#32 3#32 == 0x0#32
#guard koekkoek 0x94be57c2#32 3#32 == 0x1c#32
#guard nibbleOnly 0x94be57c2#32 3#32 == 0x0#32
#guard noOr 0x94be57c2#32 3#32 == 0x0#32
#guard so 0x94be57c2#32 3#32 == 0x0#32
#guard so32 0x94be57c2#32 3#32 == 0x0#32
#guard ref 0xb6333631#32 2#32 == 0x110#32
#guard fastswar 0xb6333631#32 2#32 == 0x110#32
#guard fastswarBl 0xb6333631#32 2#32 == 0x110#32
#guard bob 0xb6333631#32 2#32 == 0x110#32
#guard bobSafe 0xb6333631#32 2#32 == 0x110#32
#guard mulfirst 0xb6333631#32 2#32 == 0x110#32
#guard koekkoek 0xb6333631#32 2#32 == 0x10#32
#guard nibbleOnly 0xb6333631#32 2#32 == 0x110#32
#guard noOr 0xb6333631#32 2#32 == 0x110#32
#guard so 0xb6333631#32 2#32 == 0x110#32
#guard so32 0xb6333631#32 2#32 == 0x110#32
#guard ref 0xb8de767c#32 0#32 == 0x0#32
#guard fastswar 0xb8de767c#32 0#32 == 0x0#32
#guard fastswarBl 0xb8de767c#32 0#32 == 0x0#32
#guard bob 0xb8de767c#32 0#32 == 0x0#32
#guard bobSafe 0xb8de767c#32 0#32 == 0x0#32
#guard mulfirst 0xb8de767c#32 0#32 == 0x0#32
#guard koekkoek 0xb8de767c#32 0#32 == 0xe8#32
#guard nibbleOnly 0xb8de767c#32 0#32 == 0x0#32
#guard noOr 0xb8de767c#32 0#32 == 0x0#32
#guard so 0xb8de767c#32 0#32 == 0x0#32
#guard so32 0xb8de767c#32 0#32 == 0x0#32
#guard ref 0x52363834#32 2#32 == 0x130#32
#guard fastswar 0x52363834#32 2#32 == 0x130#32
#guard fastswarBl 0x52363834#32 2#32 == 0x130#32
#guard bob 0x52363834#32 2#32 == 0x130#32
#guard bobSafe 0x52363834#32 2#32 == 0x130#32
#guard mulfirst 0x52363834#32 2#32 == 0x130#32
#guard koekkoek 0x52363834#32 2#32 == 0x30#32
#guard nibbleOnly 0x52363834#32 2#32 == 0x130#32
#guard noOr 0x52363834#32 2#32 == 0x130#32
#guard so 0x52363834#32 2#32 == 0x130#32
#guard so32 0x52363834#32 2#32 == 0x130#32
#guard ref 0xb9140fcd#32 5#32 == 0x0#32
#guard fastswar 0xb9140fcd#32 5#32 == 0x0#32
#guard fastswarBl 0xb9140fcd#32 5#32 == 0x0#32
#guard bob 0xb9140fcd#32 5#32 == 0x0#32
#guard bobSafe 0xb9140fcd#32 5#32 == 0x0#32
#guard mulfirst 0xb9140fcd#32 5#32 == 0x0#32
#guard koekkoek 0xb9140fcd#32 5#32 == 0xd#32
#guard nibbleOnly 0xb9140fcd#32 5#32 == 0x0#32
#guard noOr 0xb9140fcd#32 5#32 == 0x0#32
#guard so 0xb9140fcd#32 5#32 == 0x0#32
#guard so32 0xb9140fcd#32 5#32 == 0x0#32
#guard ref 0x6e333832#32 3#32 == 0x0#32
#guard fastswar 0x6e333832#32 3#32 == 0x0#32
#guard fastswarBl 0x6e333832#32 3#32 == 0x0#32
#guard bob 0x6e333832#32 3#32 == 0x0#32
#guard bobSafe 0x6e333832#32 3#32 == 0x0#32
#guard mulfirst 0x6e333832#32 3#32 == 0x0#32
#guard koekkoek 0x6e333832#32 3#32 == 0x1b#32
#guard nibbleOnly 0x6e333832#32 3#32 == 0x0#32
#guard noOr 0x6e333832#32 3#32 == 0x0#32
#guard so 0x6e333832#32 3#32 == 0x0#32
#guard so32 0x6e333832#32 3#32 == 0x0#32
#guard ref 0xfe517d0a#32 2#32 == 0x0#32
#guard fastswar 0xfe517d0a#32 2#32 == 0x0#32
#guard fastswarBl 0xfe517d0a#32 2#32 == 0x0#32
#guard bob 0xfe517d0a#32 2#32 == 0x0#32
#guard bobSafe 0xfe517d0a#32 2#32 == 0x0#32
#guard mulfirst 0xfe517d0a#32 2#32 == 0x0#32
#guard koekkoek 0xfe517d0a#32 2#32 == 0x71#32
#guard nibbleOnly 0xfe517d0a#32 2#32 == 0x0#32
#guard noOr 0xfe517d0a#32 2#32 == 0x0#32
#guard so 0xfe517d0a#32 2#32 == 0x0#32
#guard so32 0xfe517d0a#32 2#32 == 0x0#32
#guard ref 0xb4383236#32 3#32 == 0x0#32
#guard fastswar 0xb4383236#32 3#32 == 0x0#32
#guard fastswarBl 0xb4383236#32 3#32 == 0x0#32
#guard bob 0xb4383236#32 3#32 == 0x0#32
#guard bobSafe 0xb4383236#32 3#32 == 0x0#32
#guard mulfirst 0xb4383236#32 3#32 == 0x0#32
#guard koekkoek 0xb4383236#32 3#32 == 0x74#32
#guard nibbleOnly 0xb4383236#32 3#32 == 0x0#32
#guard noOr 0xb4383236#32 3#32 == 0x0#32
#guard so 0xb4383236#32 3#32 == 0x0#32
#guard so32 0xb4383236#32 3#32 == 0x0#32
#guard ref 0xd090f6c6#32 5#32 == 0x0#32
#guard fastswar 0xd090f6c6#32 5#32 == 0x0#32
#guard fastswarBl 0xd090f6c6#32 5#32 == 0x0#32
#guard bob 0xd090f6c6#32 5#32 == 0x0#32
#guard bobSafe 0xd090f6c6#32 5#32 == 0x0#32
#guard mulfirst 0xd090f6c6#32 5#32 == 0x0#32
#guard koekkoek 0xd090f6c6#32 5#32 == 0x6#32
#guard nibbleOnly 0xd090f6c6#32 5#32 == 0x0#32
#guard noOr 0xd090f6c6#32 5#32 == 0x0#32
#guard so 0xd090f6c6#32 5#32 == 0x0#32
#guard so32 0xd090f6c6#32 5#32 == 0x0#32
#guard ref 0xf136343b#32 3#32 == 0x0#32
#guard fastswar 0xf136343b#32 3#32 == 0x0#32
#guard fastswarBl 0xf136343b#32 3#32 == 0x0#32
#guard bob 0xf136343b#32 3#32 == 0x0#32
#guard bobSafe 0xf136343b#32 3#32 == 0x0#32
#guard mulfirst 0xf136343b#32 3#32 == 0x0#32
#guard koekkoek 0xf136343b#32 3#32 == 0x7a#32
#guard nibbleOnly 0xf136343b#32 3#32 == 0x0#32
#guard noOr 0xf136343b#32 3#32 == 0x0#32
#guard so 0xf136343b#32 3#32 == 0x0#32
#guard so32 0xf136343b#32 3#32 == 0x0#32
end PerfLean.AC.Lemire8
