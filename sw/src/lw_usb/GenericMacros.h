/* Portable byte-addressing and bit-mask helpers used by the lightweight USB stack. */

/* Address the low byte of a word or a small structure without a cast-sized copy. */
#define LOBYTE(x) ((char*)(&(x)))[0]
/* Address the high byte of a word or a small structure. */
#define HIBYTE(x) ((char*)(&(x)))[1]

/* Set one bit while preserving all unrelated bits in the status variable. */
#define bitset(var, bitno) ((var) |= 1 << (bitno))
/* Clear one bit while preserving all unrelated bits in the status variable. */
#define bitclr(var, bitno) ((var) &= ~(1 << (bitno)))
