#pragma once
#include <stdbool.h>
#include <stdint.h>
bool air_index(const char *items);
char *air_search(const char *query);
void air_free(char *value);

// Use the surface on the main thread. The engine posts actions from its worker.
typedef void (*AirEvent)(uint64_t generation, uint32_t index);
typedef void (*AirImage)(void *view, uint64_t generation, uint32_t index);
void *air_create(AirEvent event, AirImage image, void **view);
bool air_display(void *surface, const char *state, bool dark);
void air_destroy(void *surface);
