#pragma once
#include <stdint.h>

#if defined(__wasi__)
#define ZG_AUDIO(name) __attribute__((import_module("zergAudio"), import_name(#name)))
#else
#define ZG_AUDIO(name)
#endif

#ifdef __cplusplus
extern "C" {
#endif
ZG_AUDIO(zg_open)
int zg_open(void);
ZG_AUDIO(zg_load)
void zg_load(int id, const uint8_t *samples, int size);
ZG_AUDIO(zg_play)
void zg_play(int id, float volume, float speed);
ZG_AUDIO(zg_play_stereo)
void zg_play_stereo(int id, float volume, float speed, float left, float right);
ZG_AUDIO(zg_pause)
void zg_pause(int paused);
ZG_AUDIO(zg_volume)
void zg_volume(float volume);
ZG_AUDIO(zg_time)
double zg_time(void);
ZG_AUDIO(zg_clicks)
int zg_clicks(int id, float gain);
ZG_AUDIO(zg_click_time)
double zg_click_time(void);
ZG_AUDIO(zg_stop_clicks)
void zg_stop_clicks(void);
ZG_AUDIO(zg_frame_request)
int zg_frame_request(void);
ZG_AUDIO(zg_reduced_motion)
int zg_reduced_motion(void);
ZG_AUDIO(zg_configure_vulkan)
int zg_configure_vulkan(int serial);
ZG_AUDIO(zg_close)
void zg_close(void);
#ifdef __cplusplus
}
#endif
#undef ZG_AUDIO

#if defined(__wasi__)
#include "BrowserInput.h"
#endif
