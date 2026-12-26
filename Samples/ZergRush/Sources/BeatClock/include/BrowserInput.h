#pragma once

#if defined(__wasi__)
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define ZG_INPUT(name) __attribute__((import_module("zergInput"), import_name(#name)))
ZG_INPUT(zg_input_layout)
void zg_input_layout(int32_t playing, int32_t playRows, int32_t selected,
                     float left, float right, float top, float rowHeight);
ZG_INPUT(zg_input_interrupted)
int32_t zg_input_interrupted(void);
ZG_INPUT(zg_settings_load)
int32_t zg_settings_load(uint8_t *bytes, int32_t capacity);
ZG_INPUT(zg_settings_save)
int32_t zg_settings_save(const uint8_t *bytes, int32_t count);
#undef ZG_INPUT

#ifdef __cplusplus
}
#endif
#endif
