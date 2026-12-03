# Recorta los delay() fijos de TFT_eSPI.init() para el ST7789 de la T-Display-S3: 545 ms -> ~130 ms.
# Se queda el mínimo del datasheet: 120 ms tras soltar RESX antes de SLPOUT, 5 ms tras SLPOUT.
Import("env")
import os

lib = os.path.join(env.subst("$PROJECT_LIBDEPS_DIR"), env.subst("$PIOENV"), "TFT_eSPI")
SEQ = "// TTGO ESP32 S3 T-Display"  # solo el bloque INIT_SEQUENCE_3

EDITS = [
    ("TFT_eSPI.cpp", None, "delay(5);\n    digitalWrite(TFT_RST, LOW);\n    delay(20);",
     "delay(1);\n    digitalWrite(TFT_RST, LOW);\n    delay(2);"),
    ("TFT_eSPI.cpp", None, "delay(150); // Wait for reset to complete", "delay(120); // datasheet ST7789: SLPOUT >=120 ms tras RESX"),
    ("TFT_Drivers/ST7789_Init.h", SEQ, "writecommand(ST7789_SLPOUT);   // Sleep out\n  delay(120);", "writecommand(ST7789_SLPOUT);   // Sleep out\n  delay(5);"),
    ("TFT_Drivers/ST7789_Init.h", SEQ, "writedata(0x55);\n  delay(10);", "writedata(0x55);"),
    ("TFT_Drivers/ST7789_Init.h", SEQ, "end_tft_write();\n  delay(120);\n  begin_tft_write();", "end_tft_write();\n  begin_tft_write();"),
    ("TFT_Drivers/ST7789_Init.h", SEQ, "writecommand(ST7789_DISPON);    //Display on\n  delay(120);", "writecommand(ST7789_DISPON);    //Display on"),
]

for rel, after, old, new in EDITS:
    path = os.path.join(lib, rel)
    if not os.path.exists(path):
        print("fast_tft_init: no existe", path)
        continue
    text = open(path).read()
    if after is not None:
        head, tail = text.split(after, 1)
        head += after
    else:
        head, tail = "", text
    if new in tail and old not in tail:
        continue  # ya parcheado
    if old not in tail:
        print("fast_tft_init: AVISO, no encontré el bloque en", rel, "(¿otra versión de TFT_eSPI?)")
        continue
    open(path, "w").write(head + tail.replace(old, new, 1))
