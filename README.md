# Hebilla

Hebilla con pantalla a color y la app PixelBelt, que la controla por Bluetooth. La placa es una LilyGo T-Display-S3 (ESP32-S3, ST7789 320×170). Al encender restaura lo último que se mostró.

```
app/        App PixelBelt (Flutter, Android / iOS)
firmware/   Firmware PlatformIO (Arduino)
PROTOCOL.md Contrato BLE entre la app y la placa
```

## Qué hace la app

PixelBelt se reconecta sola a la última placa y pide emparejamiento BLE (passkey de 6 dígitos). La placa se anuncia como `Hebilla`.

| Pestaña | Qué manda a la placa |
|---|---|
| Texto | Texto con color, fondo y tamaño |
| Imagen | Foto recortada a 320×170, en 256 colores |
| GIF | Animación de hasta 60 cuadros en 256 colores, guardada en la placa |
| Dibujo | Trazo en vivo; se puede dejar fijo como imagen |
| Juegos | Snake, Pong, Dino, Flappy, Doom y Tama, una mascota Shedinja (el juego corre en la placa) |
| Música | Lo que suena en el celular, como un reproductor |
| Efectos | Animaciones generadas en la placa (arcoíris, fuego, matrix, etc.) |

El brillo se ajusta desde la app y queda guardado.

## Requisitos

- [Flutter](https://docs.flutter.dev/get-started/install) (SDK Dart `^3.12`)
- [PlatformIO](https://platformio.org/) (CLI o extensión)
- Un celular con Bluetooth LE
- LilyGo T-Display-S3

## App

```bash
cd app
flutter pub get
flutter run
```

En Android hace falta Bluetooth y, a partir de Android 12, los permisos de dispositivos cercanos. En iOS, Bluetooth en `Info.plist`.

## Firmware

El entorno `t-display-s3` ya trae el pinout del display (bus paralelo de 8 bits), LittleFS y la partición de 16 MB.

```bash
cd firmware
pio run -t upload
pio device monitor
```

Botones de la placa:

- **BOOT** 2 s: abre la ventana de emparejamiento (la pantalla muestra `EMPAREJAR` y el código).
- **KEY** 5 s: olvida todos los celulares emparejados.

Si no hay ningún celular emparejado, la ventana se abre sola al arrancar.

## Protocolo

Los comandos, UUIDs GATT y el formato de imagen, GIF, dibujo y juegos están en [PROTOCOL.md](PROTOCOL.md).
