#include <stdbool.h>
#include <CoreFoundation/CoreFoundation.h>
CFArrayRef VitalsCopyTemperatures(void) CF_RETURNS_RETAINED;
CFArrayRef VitalsCopySMCTemperatures(bool full) CF_RETURNS_RETAINED;
#include <stdint.h>
bool VitalsNetworkCounters(uint64_t *received, uint64_t *sent);
