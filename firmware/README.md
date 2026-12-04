# Firmware

Firmware de la hebilla para una **LilyGo T-Display-S3** (ESP32-S3, ST7789 170×320 por bus paralelo de 8 bits). Se anuncia por BLE como `Hebilla`, recibe comandos de la app y dibuja en la pantalla. El contrato está en [PROTOCOL.md](../PROTOCOL.md).

Al encender restaura lo último mostrado: texto, color y brillo en NVS; imagen en `/img.bin` y GIF en `/anim.bin` (LittleFS). Los juegos y el dibujo en vivo no se guardan.

## Requisitos

- [PlatformIO](https://platformio.org/) (CLI `pio` o la extensión)
- Cable USB-C a la placa

El entorno `t-display-s3` en `platformio.ini` ya fija la plataforma (`espressif32@6.5.0`), el pinout de TFT_eSPI, LittleFS y la partición de 16 MB. Librerías: TFT_eSPI, NimBLE-Arduino y ArduinoJson. El puerto serie es USB CDC (`115200`).

## Compilar y flashear

```bash
pio run -t upload
pio device monitor
```

`pio run` solo compila. La primera vez PlatformIO descarga la plataforma y las librerías.

## Botones

| Botón | GPIO | Acción |
|---|---|---|
| BOOT | 0 | 2 s abre la ventana de emparejamiento (60 s). La pantalla muestra `EMPAREJAR` y el código de 6 dígitos. |
| KEY | 14 | 5 s olvida todos los celulares emparejados y abre una ventana de 180 s. |

Si no hay ningún celular emparejado, la ventana se abre sola al arrancar (180 s). Fuera de esa ventana el código es aleatorio y no se muestra. Un celular sin emparejar puede conectarse, pero a los 8 s la placa lo desconecta: todas las characteristics exigen bonding (LE Secure Connections).

También se puede abrir el emparejamiento con `{"c":"pair"}` y olvidar celulares con `{"c":"forget"}`, desde un celular ya emparejado.

## Qué corre en la placa

- Texto (fijo, o con efecto `rainbow`, `blink`, `scroll`, `wave`), color liso, brillo y efectos (`rainbow`, `breathing`, `plasma`, `tunnel`, `ripples`, `spectrum`, `fire`, `stars`, `matrix`, `lava`, `aurora`, `pulse`, `radar`, `kaleido`, `worms`, `storm`, `tide`, `kawaii`).
- Imagen de 320×170 y GIFs de hasta 60 cuadros de 160×85, en paleta de 256 colores (la app los reduce), dibujados al doble.
- Juegos: snake, pong, dino, flappy y Doom. El celular manda las teclas. Doom lee `/doom1.wad` (shareware, 4 MB) de LittleFS; la vista queda en la hebilla y la barra de estado y los efectos salen por BLE al celular. La partición de 16 MB le deja sitio al wad; al flashear esta tabla se borra lo que había en la flash (imagen y GIF). Copiá el wad a `firmware/data/doom1.wad` y subilo con `pio run -t uploadfs`.
- Dibujo en vivo y el marco del reproductor que arma la app.

## Tama (Shedinja)

`src/shedinja.h` se genera con `tools/gen_shedinja.py` a partir de las hojas de sprites de [PMDCollab/SpriteCollab](https://github.com/PMDCollab/SpriteCollab) (#292, CC BY-NC). La lógica de cuidado (stats, ticks, sueño) está adaptada de [TamaPoke](https://github.com/socquique/TamaPoke) (CC BY-NC-SA 4.0): uso no comercial.
