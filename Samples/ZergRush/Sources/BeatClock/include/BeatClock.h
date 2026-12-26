#pragma once
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif
int zg_open(void);
void zg_load(int id, const uint8_t *samples, int size);
void zg_play(int id, float volume, float speed);
void zg_play_stereo(int id, float volume, float speed, float left, float right);
void zg_pause(int paused);
void zg_volume(float volume);
double zg_time(void);
int zg_clicks(int id, float gain);
double zg_click_time(void);
void zg_stop_clicks(void);
int zg_frame_request(void);
int zg_reduced_motion(void);
int zg_configure_vulkan(int serial);
void zg_close(void);
#ifdef __cplusplus
}
#endif
