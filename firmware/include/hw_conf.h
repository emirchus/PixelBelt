#pragma once

// Lo lee ESP-DOOM al compilar. La pantalla ya está iniciada en el firmware
// (ST7789, rotación 1, 320×170). Doom dibuja siempre a 320×200; se aplasta
// a 320×170 para que entre el HUD completo.
#define DOOM_PANEL_W 320
#define DOOM_PANEL_H 170
#define DOOM_VIEWPORT_W 320
#define DOOM_VIEWPORT_H 170
#define DOOM_VIEWPORT_X 0
#define DOOM_VIEWPORT_Y 0
