#ifndef NACHTLICHT_CSMC_H
#define NACHTLICHT_CSMC_H

#include <stdint.h>

/// Writes one byte to the 1-byte SMC key `ACLC` (MagSafe LED) through AppleSMC.
/// Only `0x00` (system) and `0x01` (off) are accepted; any other value returns -2 without a write.
/// Returns 0 on success, -1 on an IOKit or SMC error (the kern_return_t and SMC result go to `*kr` and
/// `*result` when non-NULL). Needs root. Ported from docs/spikes/2026-12-07-magsafe-led/smcled.c.
int nl_smc_write_aclc(uint8_t value, int32_t *kr, uint8_t *result);

/// Reads `ACLC` into `*value`. Returns 0 on success, -1 on error. Works without root.
int nl_smc_read_aclc(uint8_t *value, int32_t *kr, uint8_t *result);

#endif
