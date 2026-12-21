#include "../../Vendor/ISS/include/ISS.h"

#include <ApplicationServices/ApplicationServices.h>

// The Homebrew build also supports Xcode 26, which lacks the target constants.
static inline CFStringRef _Nullable MacWimAccessTargetKey(void) CF_RETURNS_NOT_RETAINED {
#if __MAC_OS_X_VERSION_MAX_ALLOWED >= 270300
    if (__builtin_available(macOS 27.3, *)) {
        return kAXTrustedCheckOptionTargetBundleIdentifier;
    }
#endif
    return NULL;
}

static inline CFStringRef _Nullable MacWimAllApplicationsTarget(void) CF_RETURNS_NOT_RETAINED {
#if __MAC_OS_X_VERSION_MAX_ALLOWED >= 270300
    if (__builtin_available(macOS 27.3, *)) {
        return kAXTrustedCheckTargetAllApplications;
    }
#endif
    return NULL;
}
