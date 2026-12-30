#pragma once
#include <stdbool.h>
#include <stdint.h>
char *air_default_keywords(void);
bool air_index(const char *catalog);
char *air_search(const char *query);
void air_free(char *value);

// Use the surface on the main thread. The engine posts actions from its worker.
typedef void (*AirEvent)(uint64_t generation, uint32_t index, bool reveal);
typedef void (*AirSelect)(uint64_t generation, uint32_t index, uint64_t revision, bool afterScroll);
typedef void (*AirImage)(void *view, uint64_t generation, uint32_t index);
double air_row_height(void);
void *air_create(AirEvent event, AirSelect select, AirImage image, void **view);
bool air_display(void *surface, const char *state, bool dark);
void air_cancel_hover(void *surface, uint64_t revision);
void air_destroy(void *surface);

// A build made with the macOS 26 SDK can run on a Mac with per-app control.
#include <ApplicationServices/ApplicationServices.h>
#include <dlfcn.h>
// The SDK declares this key as a mutable global. Expose only its value to Swift.
static inline CFStringRef _Nonnull air_ax_prompt_key(void) CF_RETURNS_NOT_RETAINED {
    return kAXTrustedCheckOptionPrompt;
}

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
