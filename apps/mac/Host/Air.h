#pragma once
#include <stdbool.h>
#include <stdint.h>
bool air_index(const char *items);
char *air_search(const char *query);
void air_free(char *value);

// Use the surface on the main thread. The engine posts actions from its worker.
typedef void (*AirEvent)(uint64_t generation, uint32_t index, bool reveal);
typedef void (*AirImage)(void *view, uint64_t generation, uint32_t index);
double air_row_height(void);
void *air_create(AirEvent event, AirImage image, void **view);
bool air_display(void *surface, const char *state, bool dark);
void air_destroy(void *surface);

// A build made with the macOS 26 SDK can run on a Mac with per-app control.
#include <ApplicationServices/ApplicationServices.h>
#include <dlfcn.h>
static inline CFStringRef _Nullable air_ax_target_key(void) CF_RETURNS_NOT_RETAINED {
    if (__builtin_available(macOS 27.3, *)) {
#if defined(__MAC_27_3)
        return kAXTrustedCheckOptionTargetBundleIdentifier;
#else
        CFStringRef const *key = dlsym(RTLD_DEFAULT, "kAXTrustedCheckOptionTargetBundleIdentifier");
        return key ? *key : NULL;
#endif
    }
    return NULL;
}
