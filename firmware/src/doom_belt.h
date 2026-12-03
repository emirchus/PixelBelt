#pragma once

class NimBLECharacteristic;

// DOOM corre en la placa (ESP-DOOM). El celu manda las teclas (1–6, más
// 7 = Enter y 8 = Menú). La barra de estado y el audio salen por [ch].
void doomSetLink(NimBLECharacteristic* ch);
void doomBegin();
void doomTick();
void doomEnd();
bool doomActive();
