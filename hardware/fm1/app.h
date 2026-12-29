/* SPDX-License-Identifier: AGPL-3.0-or-later */
#pragma once
#include "plat.h"

#define APP_NAME "SYMBIOSIS"
#define APP_SPLASH_RGB RGB(59, 218, 194)
#define APP_BLOCK 128u
#define APP_CANVAS_PX (240u * 42u)
#define APP_TOUCH
#define APP_PARAMS
#define APP_PARAM_MAX 8
#define APP_HOST_EXPECT

/* Only the platform's panel calibration. The app never stores patches in flash. */
enum { OBJ_PANEL, OBJ_NOBJ };
#define APP_STORE_MAP {0xdc000u}

void app_init(void);
void app_render(int32_t *lr, uint32_t frames, uint32_t master_q12);
void app_panic(void);
void app_ui_init(void);
void app_frame(void);
void app_input_only(void);
void app_say(const char *first, const char *second);
int app_param(uint32_t index, plat_param_t *parameter);
const char *app_param_group(uint32_t group);
int32_t app_param_get(uint32_t index);
int32_t app_param_set(uint32_t index, int32_t value);
int app_expect(const char *name, int *value);
