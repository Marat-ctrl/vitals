#include <stdbool.h>
#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/IOKitLib.h>
#include <dlfcn.h>
#include <math.h>

typedef CFTypeRef (*Create)(CFAllocatorRef);
typedef void (*Match)(CFTypeRef, CFDictionaryRef);
typedef CFArrayRef (*Services)(CFTypeRef);
typedef CFTypeRef (*Property)(CFTypeRef, CFStringRef);
typedef CFTypeRef (*Event)(CFTypeRef, int64_t, int32_t, int64_t);
typedef double (*Number)(CFTypeRef, int32_t);

CFArrayRef VitalsCopyTemperatures(void) {
    CFMutableArrayRef out = CFArrayCreateMutable(NULL, 0, &kCFTypeArrayCallBacks);
    Create create = (Create)dlsym(RTLD_DEFAULT, "IOHIDEventSystemClientCreate");
    Match match = (Match)dlsym(RTLD_DEFAULT, "IOHIDEventSystemClientSetMatching");
    Services services = (Services)dlsym(RTLD_DEFAULT, "IOHIDEventSystemClientCopyServices");
    Property property = (Property)dlsym(RTLD_DEFAULT, "IOHIDServiceClientCopyProperty");
    Event event = (Event)dlsym(RTLD_DEFAULT, "IOHIDServiceClientCopyEvent");
    Number number = (Number)dlsym(RTLD_DEFAULT, "IOHIDEventGetFloatValue");
    if (!create || !match || !services || !property || !event || !number) return out;
    CFTypeRef client = create(kCFAllocatorDefault);
    if (!client) return out;
    int pageRaw = 0xff00, usageRaw = 5;
    CFNumberRef page = CFNumberCreate(NULL, kCFNumberIntType, &pageRaw);
    CFNumberRef usage = CFNumberCreate(NULL, kCFNumberIntType, &usageRaw);
    const void *keys[] = {CFSTR("PrimaryUsagePage"), CFSTR("PrimaryUsage")};
    const void *values[] = {page, usage};
    CFDictionaryRef matching = CFDictionaryCreate(NULL, keys, values, 2,
        &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    match(client, matching);
    CFArrayRef list = services(client);
    enum { temperature = 15 };
    if (list) {
        for (CFIndex i = 0; i < CFArrayGetCount(list); i++) {
            CFTypeRef service = CFArrayGetValueAtIndex(list, i);
            CFTypeRef name = property(service, CFSTR("Product"));
            CFTypeRef sample = event(service, temperature, 0, 0);
            if (name && sample && CFGetTypeID(name) == CFStringGetTypeID()) {
                double celsius = number(sample, temperature << 16);
                if (isfinite(celsius) && celsius > 0 && celsius < 150) {
                    CFNumberRef value = CFNumberCreate(NULL, kCFNumberDoubleType, &celsius);
                    const void *pairKeys[] = {CFSTR("name"), CFSTR("value")};
                    const void *pairValues[] = {name, value};
                    CFDictionaryRef pair = CFDictionaryCreate(NULL, pairKeys, pairValues, 2,
                        &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
                    CFArrayAppendValue(out, pair);
                    CFRelease(pair);
                    CFRelease(value);
                }
            }
            if (name) CFRelease(name);
            if (sample) CFRelease(sample);
        }
        CFRelease(list);
    }
    CFRelease(matching);
    CFRelease(page);
    CFRelease(usage);
    CFRelease(client);
    return out;
}

#include <string.h>
#include <stdio.h>

/* AppleSMC's read-only key-info and value calls. */
struct SMCVersion { uint8_t major, minor, build, reserved; uint16_t release; };
struct SMCLimits { uint16_t version, length; uint32_t cpu, gpu, memory; };
struct SMCInfo { uint32_t size, type; uint8_t attributes; };
struct SMCMessage {
    uint32_t key;
    struct SMCVersion version;
    struct SMCLimits limits;
    struct SMCInfo info;
    uint8_t result, status, command;
    uint32_t index;
    uint8_t bytes[32];
};
_Static_assert(sizeof(struct SMCMessage) == 80, "SMC message layout");

static uint32_t fourCC(const char *s) {
    return ((uint32_t)(uint8_t)s[0] << 24) | ((uint32_t)(uint8_t)s[1] << 16)
         | ((uint32_t)(uint8_t)s[2] << 8) | (uint8_t)s[3];
}

static bool smcCall(io_connect_t connection, struct SMCMessage *input, struct SMCMessage *out) {
    size_t size = sizeof(*out);
    memset(out, 0, size);
    return IOConnectCallStructMethod(connection, 2, input, sizeof(*input), out, &size) == KERN_SUCCESS
        && size == sizeof(*out) && out->result == 0;
}

static double smcTemperature(io_connect_t connection, const char *key) {
    struct SMCMessage request = {.key = fourCC(key), .command = 9};
    struct SMCMessage response;
    if (!smcCall(connection, &request, &response)) return NAN;
    uint32_t type = response.info.type;
    request.info.size = response.info.size;
    if (request.info.size > sizeof(response.bytes)) return NAN;
    request.command = 5;
    if (!smcCall(connection, &request, &response)) return NAN;
    if (type == fourCC("flt ") && request.info.size == 4) {
        float value;
        memcpy(&value, response.bytes, sizeof(value));
        return value;
    }
    if (type == fourCC("sp78") && request.info.size == 2) {
        return (int16_t)(((uint16_t)response.bytes[0] << 8) | response.bytes[1]) / 256.0;
    }
    return NAN;
}

CFArrayRef VitalsCopySMCTemperatures(bool full) {
    CFMutableArrayRef out = CFArrayCreateMutable(NULL, 0, &kCFTypeArrayCallBacks);
    io_service_t service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"));
    if (!service) return out;
    io_connect_t connection = MACH_PORT_NULL;
    kern_return_t status = IOServiceOpen(service, mach_task_self(), 0, &connection);
    IOObjectRelease(service);
    if (status != KERN_SUCCESS) return out;
#if defined(__arm64__)
    static const char *keys[] = {
        "Tp04","Tp05","Tp06","Tp0C","Tp0D","Tp0E","Tp0K","Tp0L","Tp0M","Tp0a","Tp0b","Tp0c",
        "Tp0g","Tp0h","Tp0i","Tp0m","Tp0n","Tp0o","Tp1E","Tp1F","Tp1G","Tp1Q","Tp1R","Tp1S",
        "Tp0y","Tp0z","Tp10","Te04","Te05","Te06","Te0G","Te0H","Te0I","Te0P","Te0Q","Te0R","Te0S","Te0T","Te0U",
        "Tg04","Tg05","Tg0C","Tg0D","Tg0K","Tg0L","TCMz","TCMb","TB0T","TB1T","TB2T","Ts0P","Ts1P"
    };
#else
    static const char *keys[] = {"TC0P","TC0D","TC1C","TC2C","TC3C","TC4C","TG0D","TG0P","TH0P","TB0T","TB1T","TB2T","Tm0P","Ts0P","Ts1P"};
#endif
    for (size_t i = 0; i < sizeof(keys) / sizeof(*keys); ++i) {
#if defined(__arm64__)
        if (!full && strcmp(keys[i], "TCMz") != 0) continue;
#else
        if (!full && strcmp(keys[i], "TC0D") != 0 && strcmp(keys[i], "TC0P") != 0) continue;
#endif
        double value = smcTemperature(connection, keys[i]);
        if (!isfinite(value) || value <= 0 || value > 145) continue;
        CFStringRef name = CFStringCreateWithCString(NULL, keys[i], kCFStringEncodingUTF8);
        CFNumberRef reading = CFNumberCreate(NULL, kCFNumberDoubleType, &value);
        const void *dictKeys[] = {CFSTR("name"), CFSTR("value")};
        const void *dictValues[] = {name, reading};
        CFDictionaryRef pair = CFDictionaryCreate(NULL, dictKeys, dictValues, 2,
            &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
        CFArrayAppendValue(out, pair);
        CFRelease(pair);
        CFRelease(reading);
        CFRelease(name);
    }
    IOServiceClose(connection);
    return out;
}

#include <sys/sysctl.h>
#include <sys/socket.h>
#include <net/if.h>
#include <net/route.h>
#include <stdlib.h>

bool VitalsNetworkCounters(uint64_t *received, uint64_t *sent) {
    int mib[] = {CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0};
    size_t size = 0;
    *received = 0;
    *sent = 0;
    if (sysctl(mib, 6, NULL, &size, NULL, 0) != 0 || size < 4) return false;
    unsigned char *buffer = malloc(size);
    if (!buffer) return false;
    if (sysctl(mib, 6, buffer, &size, NULL, 0) != 0) {
        free(buffer);
        return false;
    }
    for (size_t offset = 0; offset + 4 <= size;) {
        const unsigned char *message = buffer + offset;
        uint16_t length;
        memcpy(&length, message, sizeof(length));
        if (length < 4 || length > size - offset) break;
        if (message[3] == RTM_IFINFO2 && length >= sizeof(struct if_msghdr2)) {
            struct if_msghdr2 info;
            memcpy(&info, message, sizeof(info));
            char name[IF_NAMESIZE];
            if ((info.ifm_flags & IFF_UP) && !(info.ifm_flags & IFF_LOOPBACK)
                && if_indextoname(info.ifm_index, name) && strncmp(name, "en", 2) == 0) {
                *received += info.ifm_data.ifi_ibytes;
                *sent += info.ifm_data.ifi_obytes;
            }
        }
        offset += length;
    }
    free(buffer);
    return true;
}
