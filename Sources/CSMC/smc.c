// AppleSMC access for the MagSafe LED key ACLC. Ported from docs/spikes/2026-12-07-magsafe-led/smcled.c,
// which the spike ran on a MacBook Air M5: IOConnectCallStructMethod selector 2, command 9 key info,
// 5 read, 6 write.
#include "smc.h"

#include <IOKit/IOKitLib.h>
#include <string.h>

typedef struct { uint8_t major, minor, build, reserved; uint16_t release; } SMCVers;
typedef struct { uint16_t version, length; uint32_t cpuPLimit, gpuPLimit, memPLimit; } SMCPLimit;
typedef struct { uint32_t dataSize; uint32_t dataType; uint8_t dataAttributes; } SMCKeyInfo;
typedef struct {
    uint32_t key; SMCVers vers; SMCPLimit pLimitData; SMCKeyInfo keyInfo;
    uint8_t result, status, data8; uint32_t data32; uint8_t bytes[32];
} SMCParam;

enum { kSMCSelector = 2, kSMCReadKey = 5, kSMCWriteKey = 6, kSMCKeyInfo = 9 };
static const uint32_t kACLC = (uint32_t)'A' << 24 | (uint32_t)'C' << 16 | (uint32_t)'L' << 8 | (uint32_t)'C';

static void report(int32_t *kr, uint8_t *result, kern_return_t k, uint8_t r) {
    if (kr) *kr = k;
    if (result) *result = r;
}

static kern_return_t call(io_connect_t conn, SMCParam *in, SMCParam *out) {
    size_t outSize = sizeof(SMCParam);
    return IOConnectCallStructMethod(conn, kSMCSelector, in, sizeof(SMCParam), out, &outSize);
}

/// Opens AppleSMC and reads ACLC's key info; on success the caller closes `*conn`.
static int open_aclc(io_connect_t *conn, SMCKeyInfo *ki, int32_t *kr, uint8_t *result) {
    io_service_t svc = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"));
    if (!svc) { report(kr, result, KERN_FAILURE, 0); return -1; }
    kern_return_t k = IOServiceOpen(svc, mach_task_self(), 0, conn);
    IOObjectRelease(svc);
    if (k != KERN_SUCCESS) { report(kr, result, k, 0); return -1; }
    SMCParam in, out;
    memset(&in, 0, sizeof in);
    memset(&out, 0, sizeof out);
    in.key = kACLC;
    in.data8 = kSMCKeyInfo;
    k = call(*conn, &in, &out);
    if (k != KERN_SUCCESS || out.result != 0 || out.keyInfo.dataSize != 1) {
        report(kr, result, k, out.result);
        IOServiceClose(*conn);
        return -1;
    }
    *ki = out.keyInfo;
    return 0;
}

int nl_smc_write_aclc(uint8_t value, int32_t *kr, uint8_t *result) {
    if (value != 0x00 && value != 0x01) { report(kr, result, KERN_INVALID_ARGUMENT, 0); return -2; }
    io_connect_t conn;
    SMCKeyInfo ki;
    if (open_aclc(&conn, &ki, kr, result)) return -1;
    SMCParam in, out;
    memset(&in, 0, sizeof in);
    memset(&out, 0, sizeof out);
    in.key = kACLC;
    in.keyInfo.dataSize = ki.dataSize;
    in.data8 = kSMCWriteKey;
    in.bytes[0] = value;
    kern_return_t k = call(conn, &in, &out);
    IOServiceClose(conn);
    report(kr, result, k, out.result);
    return (k == KERN_SUCCESS && out.result == 0) ? 0 : -1;
}

int nl_smc_read_aclc(uint8_t *value, int32_t *kr, uint8_t *result) {
    io_connect_t conn;
    SMCKeyInfo ki;
    if (open_aclc(&conn, &ki, kr, result)) return -1;
    SMCParam in, out;
    memset(&in, 0, sizeof in);
    memset(&out, 0, sizeof out);
    in.key = kACLC;
    in.keyInfo.dataSize = ki.dataSize;
    in.data8 = kSMCReadKey;
    kern_return_t k = call(conn, &in, &out);
    IOServiceClose(conn);
    report(kr, result, k, out.result);
    if (k != KERN_SUCCESS || out.result != 0) return -1;
    *value = out.bytes[0];
    return 0;
}
