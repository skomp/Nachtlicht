// Minimal AppleSMC key reader/writer for the MagSafe LED key ACLC.
// usage: smcled read KEY | smcled write KEY HEXBYTE
#include <IOKit/IOKitLib.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>

typedef struct { uint8_t major, minor, build, reserved; uint16_t release; } SMCVers;
typedef struct { uint16_t version, length; uint32_t cpuPLimit, gpuPLimit, memPLimit; } SMCPLimit;
typedef struct { uint32_t dataSize; uint32_t dataType; uint8_t dataAttributes; } SMCKeyInfo;
typedef struct {
    uint32_t key; SMCVers vers; SMCPLimit pLimitData; SMCKeyInfo keyInfo;
    uint8_t result, status, data8; uint32_t data32; uint8_t bytes[32];
} SMCParam;

static uint32_t k4(const char *s) { return (uint32_t)s[0]<<24 | (uint32_t)s[1]<<16 | (uint32_t)s[2]<<8 | (uint32_t)s[3]; }
static io_connect_t conn;
static kern_return_t call(SMCParam *in, SMCParam *out) {
    size_t outSize = sizeof(SMCParam);
    return IOConnectCallStructMethod(conn, 2, in, sizeof(SMCParam), out, &outSize);
}
static int info(const char *key, SMCKeyInfo *ki) {
    SMCParam in = {0}, out = {0};
    in.key = k4(key); in.data8 = 9;
    kern_return_t kr = call(&in, &out);
    if (kr != KERN_SUCCESS || out.result != 0) { fprintf(stderr, "keyinfo %s: kr=0x%x result=%d\n", key, kr, out.result); return -1; }
    *ki = out.keyInfo; return 0;
}
int main(int argc, char **argv) {
    if (argc < 3) { fprintf(stderr, "usage: %s read KEY | write KEY HEXBYTE\n", argv[0]); return 2; }
    io_service_t svc = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"));
    if (!svc) { fprintf(stderr, "no AppleSMC\n"); return 1; }
    kern_return_t kr = IOServiceOpen(svc, mach_task_self(), 0, &conn);
    IOObjectRelease(svc);
    if (kr != KERN_SUCCESS) { fprintf(stderr, "IOServiceOpen: 0x%x\n", kr); return 1; }
    const char *key = argv[2];
    SMCKeyInfo ki;
    if (info(key, &ki)) return 1;
    char type[5] = { ki.dataType>>24, ki.dataType>>16, ki.dataType>>8, ki.dataType, 0 };
    if (!strcmp(argv[1], "read")) {
        SMCParam in = {0}, out = {0};
        in.key = k4(key); in.keyInfo.dataSize = ki.dataSize; in.data8 = 5;
        kr = call(&in, &out);
        if (kr != KERN_SUCCESS || out.result != 0) { fprintf(stderr, "read: kr=0x%x result=%d\n", kr, out.result); return 1; }
        printf("%s type=%s size=%u attr=0x%02x value=", key, type, ki.dataSize, ki.dataAttributes);
        for (uint32_t i = 0; i < ki.dataSize; i++) printf("%02x", out.bytes[i]);
        printf("\n"); return 0;
    }
    if (!strcmp(argv[1], "write") && argc == 4) {
        SMCParam in = {0}, out = {0};
        in.key = k4(key); in.keyInfo.dataSize = ki.dataSize; in.data8 = 6;
        in.bytes[0] = (uint8_t)strtoul(argv[3], NULL, 16);
        kr = call(&in, &out);
        printf("write %s=%02x: kr=0x%x result=%d\n", key, in.bytes[0], kr, out.result);
        return (kr == KERN_SUCCESS && out.result == 0) ? 0 : 1;
    }
    fprintf(stderr, "bad args\n"); return 2;
}
