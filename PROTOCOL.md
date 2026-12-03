# Protocolo BLE app ↔ ESP32 (hebilla)

Placa: LilyGo T-Display / T-Display-S3 · Transporte: BLE (GATT)

- Nombre del dispositivo: `Hebilla`
- Service UUID: `6e400001-b5a3-f393-e0a9-e50e24dcca9e`
- Characteristic `CMD` (write, sin respuesta): `6e400002-b5a3-f393-e0a9-e50e24dcca9e`
- Characteristic `STATE` (read + notify): `6e400003-b5a3-f393-e0a9-e50e24dcca9e`

## Comandos (JSON UTF-8 en CMD, ≤ 180 bytes)

| cmd | ejemplo | efecto |
|---|---|---|
| `text` | `{"c":"text","t":"Hola","fg":"#FFFFFF","bg":"#000000","size":3,"e":"wave"}` | texto. `e` opcional: `rainbow`, `blink`, `scroll`, `wave` (sin `e` queda fijo). Lo anima la placa y se guarda con el texto. Solo ASCII: con emojis la app manda una imagen fija |
| `color` | `{"c":"color","bg":"#FF0000"}` | fondo liso |
| `anim` | `{"c":"anim","n":"rainbow","speed":5}` | animación incorporada |
| `bright` | `{"c":"bright","v":0-255}` | brillo |

## Etapa 2: imágenes
La app deja la imagen en 320×170, RGB565 big-endian, byte alto primero (108 800 bytes) y la manda por la characteristic `IMG` (write sin respuesta): `6e400004-b5a3-f393-e0a9-e50e24dcca9e`.

Cada chunk: `[offset u32 LE][datos…]` (≤ MTU-3 bytes en total). El firmware copia los datos en su buffer en `offset`, sin estado de sesión. Al terminar, la app manda por `CMD`:

| cmd | ejemplo | efecto |
|---|---|---|
| `img_show` | `{"c":"img_show"}` | dibuja el buffer en pantalla |

La imagen no se guarda en flash todavía (se pierde al reiniciar).

## Etapa 3: GIFs
Cuadros de 160×85 RGB565 big-endian (27 200 B), hasta 60. Se guardan en LittleFS (`/anim.bin`) y el firmware los dibuja al doble. Characteristic `GIF` (write sin respuesta): `6e400005-b5a3-f393-e0a9-e50e24dcca9e`.

| paquete | formato |
|---|---|
| `01` BEGIN | `[01][count u16][delay_ms u16 × count]` |
| `02` DATA | `[02][offset u16][bytes]` (offset dentro del cuadro) |
| `03` FRAME_END | `[03][idx u16]` → el firmware escribe el cuadro a flash |
| `04` PLAY | `[04]` → cierra el archivo y empieza a reproducir |

Control de flujo: el firmware responde por `STATE` (notify) con texto: `begin`, `f<idx>` tras cada cuadro, `ok` tras PLAY, o `err`. La app espera cada ack antes de seguir.

## Pasos
1. ✅ Scaffold Flutter (`app/`) + este protocolo
2. Firmware ESP32 (PlatformIO, TFT_eSPI/LovyanGFX, NimBLE): recibe comandos y dibuja
3. App: escaneo/conexión BLE + pantalla de control (texto, color, animación, brillo)
4. Imágenes/GIFs

## Etapa 4: juegos
El juego corre en la placa; el celu solo manda teclas.

- `CMD`: `{"c":"game","n":"snake"}` inicia; `{"c":"game","n":"off"}` sale y vuelve a lo que se mostraba antes (los juegos no se guardan para el autoarranque).
- Characteristic `INPUT` (write sin respuesta): `6e400006-b5a3-f393-e0a9-e50e24dcca9e`. Cada byte es una tecla: `1` arriba, `2` abajo, `3` izquierda, `4` derecha, `5` A, `6` B. DOOM además usa `7` Enter y `8` Menú. No hay byte de soltar: la app repite la tecla mientras se mantiene.
- Juegos disponibles (`n`): `snake`, `pong` (↑/↓), `dino` (A o ↑ salta, ↓ cae rápido), `flappy` (A o ↑ aletea), `doom` (el motor corre en la placa, mudo; hace falta `/doom1.wad` en LittleFS).
- `STATE` (notify): `s<puntos>` al sumar (Pong: `s<vos>:<máquina>`), `o<puntos>` al terminar.

## Autoarranque
Al encender, la placa restaura lo último mostrado: texto/color/brillo (NVS), imagen (`/img.bin`) o GIF (`/anim.bin`).

## Brillo
`{"c":"bright","v":10-255}` cambia el brillo sin redibujar y lo guarda. Con `"p":1` es vista previa: se aplica pero no se guarda (para arrastrar el slider). `STATE` (read) incluye `{"ok":1,"b":<brillo>,"bat":<0-100>}` al arrancar. Después, con la conexión autenticada, notifica `{"bat":<0-100>}` cada 30 s si el porcentaje cambió. Es una curva fija de LiPo (3,30 V–4,20 V) leída en GPIO4; no indica si está cargando.

## Dibujo en vivo
`{"c":"game","n":"draw"}` entra al modo (pantalla negra, no se persiste); `{"c":"game","n":"off"}` sale. Characteristic `DRAW` (write sin respuesta): `6e400007-b5a3-f393-e0a9-e50e24dcca9e`.

| paquete | formato |
|---|---|
| `01` | borrar pantalla |
| `02` | `[02][color RGB565 u16 BE][ancho u8][n u8][(x u16 BE, y u16 BE) × n]` — polilínea con pincel redondo, coordenadas del display (320×170), hasta 40 puntos |

El trazo en vivo no se guarda: para dejarlo fijo, la app lo envía como imagen.

## Seguridad (emparejamiento) y reconexión
- Todas las characteristics exigen conexión autenticada (BLE bonding con passkey de 6 dígitos, LE Secure Connections). Un celu sin emparejar puede conectarse pero no leer ni escribir nada, y la placa lo desconecta a los 8 s.
- **Ventana de emparejamiento:** la pantalla de la hebilla muestra "EMPAREJAR" y el código de 6 dígitos durante 60 s. Se abre (a) automáticamente al arrancar si no hay ningún celu emparejado (180 s), (b) manteniendo **BOOT** 2 s, o (c) desde un celu ya emparejado con `{"c":"pair"}`. Fuera de la ventana el código es aleatorio y no se muestra.
- **Olvidar celus:** manteniendo **KEY** 5 s, o `{"c":"forget"}` desde un celu emparejado. Borra todos los emparejamientos y abre una ventana de 180 s.
- **App:** guarda el id de la última hebilla y se reconecta sola (al abrir y cada vez que se corta), con reintentos de 2 s a 10 s. Tocar la pastilla mientras dice "Reconectando…" cancela.

## Efectos
`{"c":"fx","n":"<efecto>","s":1-10,"col":"#RRGGBB","p":1}` inicia una animación generada en la placa (sin tráfico Bluetooth): `rainbow`, `breathing`, `plasma`, `tunnel`, `ripples`, `spectrum`, `fire`, `stars`, `matrix`, `lava`, `aurora`, `pulse`, `radar`, `kaleido`, `worms`, `storm`, `tide`, `kawaii`. `kawaii` cicla caritas (feliz, guiño, corazones, sorpresa, dormida, uwu) y parpadea; ignora `col`. `s` = velocidad. `col` solo lo usan `breathing` (sin `col` cicla colores), `stars`, `matrix` y `tide` (sin `col` usa azul). Con `"p":1` es vista previa (no se guarda). Reenviar `fx` con el mismo efecto cambia velocidad/color sin reiniciarlo. El último efecto se guarda y se retoma al encender; `{"c":"game","n":"off"}` lo detiene y cualquier otro modo lo reemplaza.
