#pragma once

// DOOM corre en la placa (ESP-DOOM). El celu manda las mismas teclas que
// los otros juegos, más 7 = Enter y 8 = Menú. Sin audio: la T-Display-S3
// no tiene salida de sonido.
void doomBegin();
void doomTick();
void doomEnd();
bool doomActive();
