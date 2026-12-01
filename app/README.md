# PixelBelt

**PixelBelt** es la app Flutter que controla la hebilla por Bluetooth LE. Guarda el id de la última placa y se reconecta sola (al abrir y cada vez que se corta), con reintentos de 2 s a 10 s. El contrato BLE está en [PROTOCOL.md](../PROTOCOL.md).

## Requisitos

- [Flutter](https://docs.flutter.dev/get-started/install) con Dart `^3.12`
- Un celular con Bluetooth LE, o un emulador no sirve: el BLE va contra la placa

## Correr

```bash
flutter pub get
flutter run
```

Para un APK de release:

```bash
flutter build apk --release
```

## Pestañas

| Pestaña | Qué hace |
|---|---|
| Texto | Manda texto, colores y tamaño. Si hay tildes o emojis, la app lo dibuja y lo envía como imagen. |
| Imagen | Elige una foto, la deja en 320×170 RGB565 y la sube por BLE. |
| GIF | Arma hasta 60 cuadros y espera el ack de la placa entre cada uno. |
| Dibujo | Trazo en vivo. Para dejarlo fijo lo reenvía como imagen. |
| Juegos | Snake, Pong, Dino y Flappy. El juego corre en la placa; acá solo están los controles. |
| Música | Muestra en la hebilla lo que suena en el celular. Solo Android. |
| Efectos | Elige animación, velocidad y color. La animación se genera en la placa. |

El brillo se cambia desde la pastilla del encabezado. Arrastrar el slider es vista previa; al soltar se guarda.

## Emparejamiento

La primera vez la placa muestra `EMPAREJAR` y un código de 6 dígitos. Hay que aceptarlo en el diálogo del sistema. Sin ese bonding la placa no deja leer ni escribir, y corta la conexión a los 8 s. Tocar la pastilla mientras dice «Reconectando…» cancela el reintento.

## Música (Android)

Lee la sesión de medios del sistema. Android pide **acceso a las notificaciones** (servicio `MediaListener`). Desde la pestaña Música se abre ese ajuste. En iOS no hay una API equivalente, así que la pestaña no tiene datos.

Para fotos, Android e iOS piden acceso a la galería.

## Código

```
lib/
  main.dart          Arranque
  theme.dart         Tema
  ble/hebilla_ble.dart   Escaneo, bonding, reconexión y envío
  screens/           Una pantalla por pestaña
  widgets/           Brillo, dispositivo, color, preview
  util/              Raster de texto, marcos del reproductor, puente de medios
```

El canal nativo de medios es `pixelbelt/media` (`android/`). Los permisos de Bluetooth ya están en `AndroidManifest.xml` y en `ios/Runner/Info.plist`. El paquete es `com.emirchus.pixelbelt`.
