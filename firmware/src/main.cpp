// Hebilla — firmware para LilyGo T-Display-S3. Protocolo: ../PROTOCOL.md
#include <Arduino.h>
#include <ArduinoJson.h>
#include <NimBLEDevice.h>
#include <Preferences.h>
#include <driver/gpio.h>
#include <driver/rtc_io.h>
#include <esp_sleep.h>
#include <LittleFS.h>
#include <TFT_eSPI.h>
#include "doom_belt.h"
#include "shedinja.h"

#ifdef HEBILLA_DEBUG
#define DBG(...) Serial.printf(__VA_ARGS__)
#else
#define DBG(...) ((void)0)  // Serial sobre USB CDC puede bloquear hasta 100 ms sin host
#endif

#ifdef HEBILLA_BENCH
#include <esp_timer.h>
static uint32_t bmT[24];
static const char* bmN[24];
static int bmC = 0;
#define BM(n) do { if (bmC < 24) { bmN[bmC] = n; bmT[bmC++] = (uint32_t)esp_timer_get_time(); } } while (0)
#else
#define BM(n) ((void)0)
#endif

#define PIN_POWER_ON 15  // habilita el display/periféricos con batería
#define PIN_BL 38
#define PIN_BAT 4        // divisor 100k/100k de la T-Display-S3; el pin ve Vbat/2

static const char* SERVICE_UUID = "6e400001-b5a3-f393-e0a9-e50e24dcca9e";
static const char* CMD_UUID     = "6e400002-b5a3-f393-e0a9-e50e24dcca9e";
static const char* STATE_UUID   = "6e400003-b5a3-f393-e0a9-e50e24dcca9e";
static const char* IMG_UUID     = "6e400004-b5a3-f393-e0a9-e50e24dcca9e";

static const char* INPUT_UUID   = "6e400006-b5a3-f393-e0a9-e50e24dcca9e";
static const char* DRAW_UUID    = "6e400007-b5a3-f393-e0a9-e50e24dcca9e";
static const char* GIF_UUID     = "6e400005-b5a3-f393-e0a9-e50e24dcca9e";
static const char* DOOM_UUID    = "6e400008-b5a3-f393-e0a9-e50e24dcca9e";

// Animaciones: cuadros de 160x85 con índices de una paleta de 256 colores (RGB565 big-endian)
// compartida por todos los cuadros; se dibujan al doble.
#define GF_W 160
#define GF_H 85
#define GF_BYTES (GF_W * GF_H)   // un cuadro: 1 byte por pixel
#define PAL_BYTES 512            // 256 colores x u16
#define GIF_MAX 60
uint8_t* gifStage = nullptr;               // un cuadro en RAM (o la paleta mientras llega)
uint16_t gifPal[256];
volatile bool gBeginFlag = false, gPlayFlag = false;
volatile int gFrameEnd = -1;
uint16_t gCount = 0, gDelays[GIF_MAX];
File gWrite;
bool gWriting = false;
File pFile;
uint16_t pCount = 0, pDelays[GIF_MAX], pIdx = 0;
uint32_t pNext = 0;

#define IMG_W 320
#define IMG_H 170
#define IMG_BYTES (PAL_BYTES + IMG_W * IMG_H)  // [paleta 256 x u16 BE][índices]
uint8_t* imgBuf = nullptr;
volatile uint32_t rxChunks = 0, rxBytes = 0, rxBad = 0;

TFT_eSPI tft;
NimBLECharacteristic* stateChar = nullptr;

enum Mode { MODE_TEXT, MODE_COLOR, MODE_ANIM, MODE_IMAGE, MODE_GIF, MODE_GAME };

struct State {
  Mode mode = MODE_TEXT;
  String text = "Hebilla";
  uint16_t fg = TFT_WHITE;
  uint16_t bg = TFT_BLACK;
  uint8_t size = 3;
  uint8_t speed = 5;
  uint8_t bright = 200;
  uint8_t tfx = 0;  // 0 fijo, 1 arcoíris, 2 parpadeo, 3 marquesina, 4 ola
};

State st;
volatile bool dirty = true;
bool noSave = false;  // comandos de vista previa (p.ej. arrastrar el brillo) no escriben a flash
portMUX_TYPE mux = portMUX_INITIALIZER_UNLOCKED;
// Cola de comandos BLE -> loop(): buffers fijos, sin heap ni carreras.
#define CQ_N 4
#define CQ_LEN 512
char cmdQ[CQ_N][CQ_LEN];
uint8_t cqH = 0, cqT = 0;

// ---------- utilidades ----------

uint16_t parseColor(const char* hex, uint16_t fallback) {
  if (!hex || hex[0] != '#' || strlen(hex) != 7) return fallback;
  uint32_t v = strtoul(hex + 1, nullptr, 16);
  return tft.color565((v >> 16) & 0xFF, (v >> 8) & 0xFF, v & 0xFF);
}

// La fuente GLCD es solo ASCII: pasamos acentos/ñ a su letra base.
String toAscii(const String& in) {
  String out;
  for (size_t i = 0; i < in.length(); i++) {
    uint8_t c = in[i];
    if (c < 0x80) { out += (char)c; continue; }
    if (c == 0xC3 && i + 1 < in.length()) {
      uint8_t d = in[++i];
      const char* from = "\xA1\xA9\xAD\xB3\xBA\xB1\xBC\x81\x89\x8D\x93\x9A\x91\x9C";
      const char* to   = "aeiounuAEIOUNU";
      // from: á é í ó ú ñ ü Á É Í Ó Ú Ñ Ü
      const char* p = strchr(from, d);
      out += p ? to[p - from] : '?';
    } else {
      // saltar el resto de la secuencia UTF-8
      while (i + 1 < in.length() && (((uint8_t)in[i + 1]) & 0xC0) == 0x80) i++;
      out += '?';
    }
  }
  return out;
}

void setBrightness(uint8_t v) { ledcWrite(0, v); }

// ---------- dibujo ----------

static char gLine[12][56];
static uint8_t gLineN = 0, gLineLen[12];

int wrapText(const char* s, int cols) {
  if (cols < 1) cols = 1;
  if (cols > 55) cols = 55;
  gLineN = 0;
  char cur[56], word[56];
  int cn = 0, wn = 0;
  auto pushLine = [&](const char* src, int n) {
    if (gLineN >= 12) return;
    if (n > 55) n = 55;
    memcpy(gLine[gLineN], src, n);
    gLine[gLineN][n] = 0;
    gLineLen[gLineN] = n;
    gLineN++;
  };
  auto flushWord = [&]() {
    if (!wn) return;
    while (wn > cols) {
      if (cn) { pushLine(cur, cn); cn = 0; }
      pushLine(word, cols);
      memmove(word, word + cols, wn - cols);
      wn -= cols;
    }
    if (!cn) { memcpy(cur, word, wn); cn = wn; }
    else if (cn + 1 + wn <= cols) {
      cur[cn++] = ' ';
      memcpy(cur + cn, word, wn);
      cn += wn;
    } else {
      pushLine(cur, cn);
      memcpy(cur, word, wn);
      cn = wn;
    }
    wn = 0;
  };
  for (int i = 0; s[i] && i < 80; i++) {
    char c = s[i];
    if (c == ' ') flushWord();
    else if (c == '\n') { flushWord(); pushLine(cur, cn); cn = 0; }
    else if (wn < 55) word[wn++] = c;
  }
  flushWord();
  if (cn) pushLine(cur, cn);
  return gLineN;
}

void drawWrapped(const String& s, uint16_t fg, uint16_t bg, uint8_t size) {
  const int W = tft.width(), H = tft.height();
  const int cw = 6 * size, ch = 8 * size;
  int n = wrapText(s.c_str(), max(1, W / cw));

  tft.setTextSize(size);
  tft.setTextColor(fg);
  tft.setTextDatum(TL_DATUM);
  int y = (H - n * ch) / 2;
  for (int i = 0; i < n; i++) {
    tft.drawString(gLine[i], (W - (int)gLineLen[i] * cw) / 2, y);
    y += ch;
  }
  (void)bg;
}

// Triángulo -127..127. Los efectos de texto lo usan en vez de una tabla.
int isin(int deg) {
  int d = deg % 360;
  if (d < 0) d += 360;
  int q = d % 180;
  int up = q < 90 ? q : 180 - q;
  int s = up * 127 / 90;
  return d >= 180 ? -s : s;
}

uint16_t hue565(int hue) {
  hue %= 360;
  if (hue < 0) hue += 360;
  int i = hue / 60;
  int f = hue % 60;
  uint8_t q = 255 - f * 255 / 60, t = f * 255 / 60;
  uint8_t r, g, b;
  switch (i) {
    case 0: r = 255; g = t; b = 0; break;
    case 1: r = q; g = 255; b = 0; break;
    case 2: r = 0; g = 255; b = t; break;
    case 3: r = 0; g = q; b = 255; break;
    case 4: r = t; g = 0; b = 255; break;
    default: r = 255; g = 0; b = q; break;
  }
  return tft.color565(r, g, b);
}

uint16_t mix565(uint16_t a, uint16_t b, uint8_t k) {
  int ar = (a >> 11) & 31, ag = (a >> 5) & 63, ab = a & 31;
  int br = (b >> 11) & 31, bg = (b >> 5) & 63, bb = b & 31;
  int r = br + ((ar - br) * k) / 255;
  int g = bg + ((ag - bg) * k) / 255;
  int bl = bb + ((ab - bb) * k) / 255;
  return (r << 11) | (g << 5) | bl;
}

void paintTextFx(const char* text, uint16_t fg, uint16_t bg, uint8_t size, uint8_t fx, bool clearAll) {
  const int W = tft.width(), H = tft.height();
  if (size < 1) size = 1;
  if (size > 8) size = 8;
  if (clearAll) tft.fillScreen(bg);
  const int cw = 6 * size, ch = 8 * size;
  if (fx == 3) {
    int len = 0;
    while (text[len] && len < 80) len++;
    int width = len * cw;
    int span = width + W;
    if (span < 1) span = 1;
    int x0 = W - (int)((millis() / 25) % (uint32_t)span);
    int y = (H - ch) / 2;
    tft.fillRect(0, y, W, ch, bg);
    for (int i = 0; i < len; i++) {
      int x = x0 + i * cw;
      if (x + cw <= 0 || x >= W) continue;
      char c = text[i] == '\n' ? ' ' : text[i];
      tft.drawChar(x, y, c, fg, bg, size);
    }
    return;
  }
  int n = wrapText(text, max(1, W / cw));
  int y0 = (H - n * ch) / 2;
  int amp = 2 * size;
  if (fx == 4 && !clearAll) {
    int top = y0 - amp;
    int bot = y0 + n * ch + amp;
    if (top < 0) top = 0;
    if (bot > H) bot = H;
    tft.fillRect(0, top, W, bot - top, bg);
  }
  int glyph = 0;
  for (int li = 0; li < n; li++) {
    int x0 = (W - (int)gLineLen[li] * cw) / 2;
    for (int i = 0; i < gLineLen[li]; i++, glyph++) {
      uint16_t col = fg;
      int y = y0 + li * ch;
      if (fx == 1) col = hue565((int)(millis() / 16) + glyph * 28);
      else if (fx == 2) col = mix565(fg, bg, (uint8_t)(isin((int)(millis() / 4)) + 127));
      else if (fx == 4) y += isin((int)(millis() / 6) + glyph * 40) * amp / 127;
      tft.drawChar(x0 + i * cw, y, gLine[li][i], col, bg, size);
    }
  }
}

void textFxTick() {
  if (st.mode != MODE_TEXT || st.tfx == 0) return;
  static uint32_t last = 0;
  if (millis() - last < 33) return;
  last = millis();
  char buf[81];
  uint16_t fg, bg;
  uint8_t size, fx;
  portENTER_CRITICAL(&mux);
  strncpy(buf, st.text.c_str(), 80);
  buf[80] = 0;
  fg = st.fg;
  bg = st.bg;
  size = st.size;
  fx = st.tfx;
  portEXIT_CRITICAL(&mux);
  paintTextFx(buf, fg, bg, size, fx, false);
}

// Expande la imagen con paleta por franjas. Sin setSwapBytes: la paleta viene en RGB565 big-endian.
void pushImg() {
  const uint16_t* pal = (const uint16_t*)imgBuf;
  const uint8_t* idx = imgBuf + PAL_BYTES;
  static uint16_t band[IMG_W * 8];
  for (int y = 0; y < IMG_H; y += 8) {
    int n = min(8, IMG_H - y);
    for (int i = 0; i < IMG_W * n; i++) band[i] = pal[idx[y * IMG_W + i]];
    tft.pushImage(0, y, IMG_W, n, band);
  }
}

void render() {
  State s;
  portENTER_CRITICAL(&mux);
  s = st;
  dirty = false;
  portEXIT_CRITICAL(&mux);

  setBrightness(s.bright);
  if (s.mode == MODE_GIF || s.mode == MODE_GAME) return;  // lo dibujan gifTick()/gameTick()
  if (s.mode == MODE_IMAGE && imgBuf) {
    pushImg();
    return;
  }
  tft.fillScreen(s.bg);
  if (s.mode == MODE_TEXT) {
    if (s.tfx) paintTextFx(s.text.c_str(), s.fg, s.bg, s.size, s.tfx, false);
    else drawWrapped(s.text, s.fg, s.bg, s.size);
  }
}

void animTick() {
  static uint32_t last = 0;
  static uint16_t hue = 0;
  if (st.mode != MODE_ANIM) return;
  uint32_t period = map(constrain(st.speed, 1, 10), 1, 10, 120, 15);
  if (millis() - last < period) return;
  last = millis();
  State s;
  portENTER_CRITICAL(&mux);
  s = st;
  portEXIT_CRITICAL(&mux);
  hue = (hue + 4) % 360;
  // HSV (s=1,v=1) -> RGB
  float h = hue / 60.0f;
  int i = (int)h;
  float f = h - i;
  uint8_t q = 255 * (1 - f), t = 255 * f;
  uint8_t r, g, b;
  switch (i % 6) {
    case 0: r = 255; g = t; b = 0; break;
    case 1: r = q; g = 255; b = 0; break;
    case 2: r = 0; g = 255; b = t; break;
    case 3: r = 0; g = q; b = 255; break;
    case 4: r = t; g = 0; b = 255; break;
    default: r = 255; g = 0; b = q; break;
  }
  uint16_t bg = tft.color565(r, g, b);
  tft.fillScreen(bg);
  drawWrapped(s.text, s.fg, bg, s.size);
}

// ---------- persistencia (autoarranque) ----------

Preferences prefs;
volatile bool saveImgFlag = false;

void saveState() {
  State s;
  portENTER_CRITICAL(&mux);
  s = st;
  portEXIT_CRITICAL(&mux);
  if (s.mode == MODE_GAME) return;  // los juegos no se persisten
  prefs.begin("hebilla", false);
  prefs.putBool("fx", false);  // cualquier otro modo reemplaza al efecto
  prefs.putUChar("mode", (uint8_t)s.mode);
  prefs.putString("text", s.text);
  prefs.putUShort("fg", s.fg);
  prefs.putUShort("bg", s.bg);
  prefs.putUChar("size", s.size);
  prefs.putUChar("speed", s.speed);
  prefs.putUChar("bright", s.bright);
  prefs.putUChar("tfx", s.tfx);
  prefs.end();
}

void saveImage() {
  File f = LittleFS.open("/img.bin", "w");
  if (!f) return;
  f.write(imgBuf, IMG_BYTES);
  f.close();
}

bool gifStart();  // definida más abajo

// Restaura lo último que se estaba mostrando antes de apagar.
void loadState() {
  prefs.begin("hebilla", true);
  if (!prefs.isKey("mode")) { prefs.end(); return; }
  State s;
  s.mode = (Mode)prefs.getUChar("mode", MODE_TEXT);
  s.text = toAscii(prefs.getString("text", "Hebilla"));
  s.fg = prefs.getUShort("fg", TFT_WHITE);
  s.bg = prefs.getUShort("bg", TFT_BLACK);
  s.size = prefs.getUChar("size", 3);
  s.speed = prefs.getUChar("speed", 5);
  s.bright = prefs.getUChar("bright", 200);
  s.tfx = prefs.getUChar("tfx", 0);
  prefs.end();

  if (s.mode == MODE_IMAGE) {
    File f = LittleFS.open("/img.bin", "r");
    if (imgBuf && f && f.size() == IMG_BYTES &&
        f.read(imgBuf, IMG_BYTES) == IMG_BYTES) {
      // ok
    } else {
      s.mode = MODE_TEXT;
    }
    if (f) f.close();
  }
  st = s;
  if (s.mode == MODE_GIF && !gifStart()) st.mode = MODE_TEXT;
}

// ---------- animaciones ----------

// shortcut: curva fija de LiPo 1S, calibrar con una medición real si el porcentaje miente.
int batteryPercent(int mv) {
  const int v[] = {3300, 3500, 3650, 3750, 3850, 3950, 4050, 4200};
  const int p[] = {0, 10, 25, 40, 55, 70, 85, 100};
  if (mv <= v[0]) return 0;
  if (mv >= v[7]) return 100;
  for (int i = 0; i < 7; i++) {
    if (mv <= v[i + 1]) {
      return p[i] + (mv - v[i]) * (p[i + 1] - p[i]) / (v[i + 1] - v[i]);
    }
  }
  return 100;
}

int batteryMilliVolts() {
  uint32_t sum = 0;
  for (int i = 0; i < 16; i++) sum += analogReadMilliVolts(PIN_BAT);
  return (int)(sum / 16) * 2;
}

int batPct = -1;

void ack(const String& msg) {
  if (!stateChar) return;
  stateChar->setValue((const uint8_t*)msg.c_str(), msg.length());
  stateChar->notify();
  DBG("ack '%s'\n", msg.c_str());
#ifdef HEBILLA_BENCH
  Serial.printf("B ack %s\n", msg.c_str());
#endif
}

void gifStop() {
  if (pFile) pFile.close();
}

bool gifStart() {
  gifStop();
  pFile = LittleFS.open("/anim.bin", "r");
  if (!pFile) return false;
  pFile.read((uint8_t*)&pCount, 2);
  if (pCount == 0 || pCount > GIF_MAX) { pFile.close(); return false; }
  pFile.read((uint8_t*)pDelays, pCount * 2);
  pFile.read((uint8_t*)gifPal, PAL_BYTES);
  // Un anim.bin con otro formato (cuadros RGB565 de antes) no se puede dibujar.
  if (pFile.size() != 2 + 2 * pCount + PAL_BYTES + (uint32_t)pCount * GF_BYTES) { pFile.close(); return false; }
  pIdx = 0;
  pNext = 0;
  portENTER_CRITICAL(&mux);
  st.mode = MODE_GIF;
  portEXIT_CRITICAL(&mux);
  return true;
}

void gifTick() {
  if (st.mode != MODE_GIF) { gifStop(); return; }
  if (!pFile || millis() < pNext) return;
  uint32_t hdr = 2 + 2 * pCount + PAL_BYTES;
  pFile.seek(hdr + (uint32_t)pIdx * GF_BYTES);
  if (pFile.read(gifStage, GF_BYTES) != GF_BYTES) return;
  static uint16_t line[GF_W * 4];
  const uint8_t* src = gifStage;
  for (int y = 0; y < GF_H; y++) {
    for (int x = 0; x < GF_W; x++) line[2 * x] = line[2 * x + 1] = gifPal[src[y * GF_W + x]];
    memcpy(line + GF_W * 2, line, GF_W * 4);
    tft.pushImage(0, 2 * y, GF_W * 2, 2, line);
  }
  pNext = millis() + constrain((int)pDelays[pIdx], 20, 5000);
  pIdx = (pIdx + 1) % pCount;
}

// Se ejecuta en loop(): escribir a flash no debe bloquear la tarea BLE.
void gifProcess() {
  if (gBeginFlag) {
    gBeginFlag = false;
    gifStop();
    if (gWriting) gWrite.close();
    LittleFS.remove("/anim.tmp");
    LittleFS.remove("/anim.bin");
    gWrite = LittleFS.open("/anim.tmp", "w");
    gWriting = (bool)gWrite;
    if (gWriting) {
      gWrite.write((uint8_t*)&gCount, 2);
      gWrite.write((uint8_t*)gDelays, gCount * 2);
      ack("begin");
    } else {
      ack("err");
    }
  }
  if (gFrameEnd >= 0) {
    int i = gFrameEnd;
    gFrameEnd = -1;
    if (i == 0xFFFF) {  // la paleta va antes que los cuadros
      if (gWriting && gWrite.write(gifStage, PAL_BYTES) == PAL_BYTES) ack("pal");
      else ack("err");
    } else if (gWriting && gWrite.write(gifStage, GF_BYTES) == GF_BYTES) ack("f" + String(i));
    else ack("err");
  }
  if (gPlayFlag) {
    gPlayFlag = false;
    if (gWriting) {
      gWrite.close();
      gWriting = false;
      LittleFS.remove("/anim.bin");
      LittleFS.rename("/anim.tmp", "/anim.bin");
    }
    bool started = gifStart();
    if (started) saveState();
    ack(started ? "ok" : "err");
  }
}

// ---------- juegos ----------
// El juego corre en la placa; el celu solo manda teclas (1 byte) por INPUT.

enum Key { K_UP = 1, K_DOWN, K_LEFT, K_RIGHT, K_A, K_B };
volatile uint8_t keyBuf[16];
volatile uint8_t kHead = 0, kTail = 0;
void pushKey(uint8_t k) {
  uint8_t n = (kHead + 1) & 15;
  if (n != kTail) { keyBuf[kHead] = k; kHead = n; }
}
int popKey() {
  if (kTail == kHead) return 0;
  uint8_t k = keyBuf[kTail];
  kTail = (kTail + 1) & 15;
  return k;
}

volatile bool imgBlit = false;  // dibuja imgBuf sin cambiar de modo
volatile int gameReq = 0;  // 1 snake, 2 pong, 3 dino, 4 flappy, 5 dibujo, 6 emparejar, 7 reproductor, 8 efectos, 9 doom, 10 tamagotchi, -1 salir
int gameId = 0;
State prevSt;              // lo que se mostraba antes de jugar

#define SN_W 32
#define SN_H 17
#define SN_C 10
struct Pt { uint8_t x, y; };
Pt snBody[SN_W * SN_H];
int snHead = 0, snTail = 0;
uint8_t snOcc[SN_H][SN_W];
int snDx = 1, snDy = 0, snScore = 0;
int snNdx = 1, snNdy = 0;  // dirección pedida, se aplica en el próximo paso
Pt snFood;
bool snAlive = false;
uint32_t snNext = 0;

uint16_t cBody() { return tft.color565(40, 170, 90); }
uint16_t cHead() { return tft.color565(120, 255, 170); }
uint16_t cFood() { return tft.color565(255, 77, 77); }

void snCell(int x, int y, uint16_t c) {
  tft.fillRect(x * SN_C + 1, y * SN_C + 1, SN_C - 2, SN_C - 2, c);
}

void snPlaceFood() {
  do {
    snFood.x = random(SN_W);
    snFood.y = random(SN_H);
  } while (snOcc[snFood.y][snFood.x]);
  snCell(snFood.x, snFood.y, cFood());
}

void snReset() {
  tft.fillScreen(TFT_BLACK);
  memset(snOcc, 0, sizeof(snOcc));
  snDx = 1; snDy = 0; snNdx = 1; snNdy = 0; snScore = 0; snAlive = true;
  snTail = 0; snHead = 2;
  for (int i = 0; i < 3; i++) {
    snBody[i] = {(uint8_t)(10 + i), 8};
    snOcc[8][10 + i] = 1;
    snCell(10 + i, 8, i == 2 ? cHead() : cBody());
  }
  snPlaceFood();
  snNext = millis() + 400;
  ack("s0");
}

void gameOverlay(const char* title, const String& sub) {
  tft.fillRect(40, 48, 240, 74, TFT_BLACK);
  tft.drawRect(40, 48, 240, 74, TFT_WHITE);
  tft.setTextDatum(MC_DATUM);
  tft.setTextColor(TFT_WHITE);
  tft.setTextSize(3);
  tft.drawString(title, 160, 74);
  tft.setTextSize(2);
  tft.drawString(sub, 160, 104);
}

void snDie() {
  snAlive = false;
  gameOverlay("GAME OVER", "Puntos " + String(snScore));
  ack("o" + String(snScore));
}

void snTick() {
  int k;
  while ((k = popKey())) {
    if (!snAlive) { if (k == K_A) snReset(); continue; }
    if (k == K_UP && snDy == 0) { snNdx = 0; snNdy = -1; }
    else if (k == K_DOWN && snDy == 0) { snNdx = 0; snNdy = 1; }
    else if (k == K_LEFT && snDx == 0) { snNdx = -1; snNdy = 0; }
    else if (k == K_RIGHT && snDx == 0) { snNdx = 1; snNdy = 0; }
  }
  if (!snAlive || millis() < snNext) return;
  snDx = snNdx; snDy = snNdy;

  const int N = SN_W * SN_H;
  Pt h = snBody[snHead];
  int nx = (h.x + snDx + SN_W) % SN_W;   // los bordes dan la vuelta
  int ny = (h.y + snDy + SN_H) % SN_H;
  bool eat = (nx == snFood.x && ny == snFood.y);

  if (!eat) {  // avanza la cola
    Pt t = snBody[snTail];
    snOcc[t.y][t.x] = 0;
    snCell(t.x, t.y, TFT_BLACK);
    snTail = (snTail + 1) % N;
  }
  if (snOcc[ny][nx]) { snDie(); return; }

  snCell(h.x, h.y, cBody());
  snHead = (snHead + 1) % N;
  snBody[snHead] = {(uint8_t)nx, (uint8_t)ny};
  snOcc[ny][nx] = 1;
  snCell(nx, ny, cHead());

  if (eat) {
    snScore++;
    ack("s" + String(snScore));
    snPlaceFood();
  }
  snNext = millis() + max(60, 130 - snScore * 3);
}

// ---- Pong: vos (izquierda, teclas ↑/↓) contra la máquina ----
#define PG_W 320
#define PG_H 170
#define PG_PW 6
#define PG_PH 36
#define PG_B 6
#define PG_WIN 7
const int PG_PX = 8, PG_AX = PG_W - 8 - PG_PW;
int pgPy, pgAy, pgPs, pgAs;
int pgOldPy, pgOldAy, pgOldBx, pgOldBy;
float pgBx, pgBy, pgVx, pgVy;
bool pgAlive = false;
uint32_t pgNext = 0, pgServeAt = 0;

void pgDrawScore() {
  tft.fillRect(110, 4, 100, 20, TFT_BLACK);
  tft.setTextDatum(TC_DATUM);
  tft.setTextColor(tft.color565(150, 150, 150));
  tft.setTextSize(2);
  tft.drawString(String(pgPs) + "   " + String(pgAs), 160, 6);
}

void pgCenterLine() {
  uint16_t c = tft.color565(60, 60, 60);
  for (int y = 0; y < PG_H; y += 12) tft.fillRect(159, y, 2, 6, c);
}

void pgServe(int dir) {
  pgBx = PG_W / 2 - PG_B / 2;
  pgBy = PG_H / 2 - PG_B / 2;
  pgVx = 3.0f * dir;
  pgVy = random(-20, 21) / 10.0f;
  pgServeAt = millis() + 700;
}

void pgReset() {
  tft.fillScreen(TFT_BLACK);
  pgPy = pgAy = pgOldPy = pgOldAy = (PG_H - PG_PH) / 2;
  pgPs = pgAs = 0;
  pgAlive = true;
  pgCenterLine();
  pgDrawScore();
  pgServe(1);
  pgOldBx = (int)pgBx;
  pgOldBy = (int)pgBy;
  tft.fillRect(PG_PX, pgPy, PG_PW, PG_PH, TFT_WHITE);
  tft.fillRect(PG_AX, pgAy, PG_PW, PG_PH, TFT_WHITE);
  pgNext = millis() + 16;
  ack("s0:0");
}

void pgPoint(bool player) {
  if (player) pgPs++; else pgAs++;
  pgDrawScore();
  String sc = String(pgPs) + ":" + String(pgAs);
  if (pgPs >= PG_WIN || pgAs >= PG_WIN) {
    pgAlive = false;
    gameOverlay(pgPs >= PG_WIN ? "GANASTE" : "PERDISTE", sc);
    ack("o" + sc);
    return;
  }
  ack("s" + sc);
  pgServe(player ? 1 : -1);
}

void pgTick() {
  int k;
  while ((k = popKey())) {
    if (!pgAlive) { if (k == K_A) pgReset(); continue; }
    if (k == K_UP) pgPy = max(0, pgPy - 7);
    else if (k == K_DOWN) pgPy = min(PG_H - PG_PH, pgPy + 7);
  }
  if (!pgAlive || millis() < pgNext) return;
  pgNext = millis() + 16;

  // borrar lo anterior
  tft.fillRect(pgOldBx, pgOldBy, PG_B, PG_B, TFT_BLACK);
  if (pgPy != pgOldPy) tft.fillRect(PG_PX, pgOldPy, PG_PW, PG_PH, TFT_BLACK);

  if (millis() >= pgServeAt) {
    // la máquina sigue la pelota (más lenta que la pelota para poder ganarle)
    int target = pgVx > 0 ? (int)(pgBy + PG_B / 2 - PG_PH / 2) : (PG_H - PG_PH) / 2;
    if (pgAy < target - 2) pgAy = min(pgAy + 2, PG_H - PG_PH);
    else if (pgAy > target + 2) pgAy = max(pgAy - 2, 0);

    pgBx += pgVx;
    pgBy += pgVy;
    if (pgBy < 0) { pgBy = 0; pgVy = -pgVy; }
    if (pgBy + PG_B > PG_H) { pgBy = PG_H - PG_B; pgVy = -pgVy; }

    // paleta del jugador
    if (pgVx < 0 && pgBx <= PG_PX + PG_PW && pgBx + PG_B >= PG_PX &&
        pgBy + PG_B >= pgPy && pgBy <= pgPy + PG_PH) {
      pgBx = PG_PX + PG_PW;
      pgVx = min(-pgVx * 1.06f, 7.0f);
      pgVy = ((pgBy + PG_B / 2) - (pgPy + PG_PH / 2)) / (PG_PH / 2.0f) * 4.0f;
    }
    // paleta de la máquina
    if (pgVx > 0 && pgBx + PG_B >= PG_AX && pgBx <= PG_AX + PG_PW &&
        pgBy + PG_B >= pgAy && pgBy <= pgAy + PG_PH) {
      pgBx = PG_AX - PG_B;
      pgVx = -min(pgVx * 1.06f, 7.0f);
      pgVy = ((pgBy + PG_B / 2) - (pgAy + PG_PH / 2)) / (PG_PH / 2.0f) * 4.0f;
    }
    if (pgBx + PG_B < 0) { pgPoint(false); if (!pgAlive) return; }
    else if (pgBx > PG_W) { pgPoint(true); if (!pgAlive) return; }
  }

  // la máquina se mueve dentro del tick: se borra su posición vieja recién ahora
  if (pgAy != pgOldAy) tft.fillRect(PG_AX, pgOldAy, PG_PW, PG_PH, TFT_BLACK);
  pgOldPy = pgPy; pgOldAy = pgAy;
  pgOldBx = (int)pgBx; pgOldBy = (int)pgBy;
  tft.fillRect(PG_PX, pgPy, PG_PW, PG_PH, TFT_WHITE);
  tft.fillRect(PG_AX, pgAy, PG_PW, PG_PH, TFT_WHITE);
  tft.fillRect(pgOldBx, pgOldBy, PG_B, PG_B, TFT_WHITE);
  if (abs(pgOldBx - 160) < 14) pgCenterLine();
}

// ---- Dino: saltá los cactus (A o ↑ salta, ↓ cae más rápido) ----
#define DN_GROUND 140     // y del suelo
#define DN_X 30
#define DN_W 22
#define DN_H 24
struct Cactus { float x; uint8_t type; bool on; };
struct CactusDef { uint8_t w, h; };
const CactusDef DN_TYPES[3] = {{12, 24}, {12, 34}, {28, 24}};
Cactus dnObs[3];
float dnY, dnVy, dnSpeed;
int dnOldY, dnOldLeg, dnScore, dnShown, dnLastAck;
uint32_t dnTicks, dnNext;
bool dnAlive = false;
float dnPebble[8];

void dnDrawDino(int y, int leg, uint16_t c, bool dead) {
  uint16_t bg = TFT_BLACK;
  tft.fillRect(DN_X + 4, y + 8, 12, 10, c);   // cuerpo
  tft.fillRect(DN_X + 10, y, 12, 10, c);      // cabeza
  tft.fillRect(DN_X + 15, y + 9, 7, 3, c);    // mandíbula
  tft.fillRect(DN_X, y + 10, 5, 4, c);        // cola
  tft.fillRect(DN_X + 2, y + 12, 3, 3, c);
  tft.fillRect(DN_X + 17, y + 2, 3, 3, dead ? c : bg);  // ojo
  tft.fillRect(DN_X + 18, y + 3, 1, 1, dead ? bg : c);
  tft.fillRect(DN_X + 16, y + 12, 4, 2, c);   // bracito
  // patas: alternan para simular que corre
  tft.fillRect(DN_X + 5, y + 18, 3, leg ? 6 : 3, c);
  tft.fillRect(DN_X + 12, y + 18, 3, leg ? 3 : 6, c);
}

void dnDrawCactus(float fx, uint8_t type, uint16_t c) {
  int x = (int)fx;
  const CactusDef d = DN_TYPES[type];
  int n = (type == 2) ? 2 : 1;
  for (int i = 0; i < n; i++) {
    int cx = x + i * 16;
    int top = DN_GROUND - d.h;
    tft.fillRect(cx + 3, top, 6, d.h, c);                   // tronco
    tft.fillRect(cx, top + 8, 3, 8, c);                      // brazo izq
    tft.fillRect(cx, top + 13, 4, 3, c);
    tft.fillRect(cx + 9, top + 11, 3, 7, c);                 // brazo der
    tft.fillRect(cx + 8, top + 15, 4, 3, c);
  }
}

void dnDrawScore() {
  tft.fillRect(230, 6, 84, 18, TFT_BLACK);
  tft.setTextDatum(TR_DATUM);
  tft.setTextColor(tft.color565(150, 150, 150));
  tft.setTextSize(2);
  char b[12];
  snprintf(b, sizeof(b), "%05d", dnScore);
  tft.drawString(b, 314, 6);
}

void dnReset() {
  tft.fillScreen(TFT_BLACK);
  tft.fillRect(0, DN_GROUND + 1, PG_W, 1, tft.color565(120, 120, 120));
  for (int i = 0; i < 3; i++) dnObs[i].on = false;
  for (int i = 0; i < 8; i++) dnPebble[i] = random(0, 320);
  dnY = DN_GROUND - DN_H;
  dnVy = 0;
  dnSpeed = 3.5f;
  dnScore = dnShown = dnLastAck = 0;
  dnTicks = 0;
  dnAlive = true;
  dnOldY = (int)dnY;
  dnOldLeg = 0;
  dnDrawScore();
  dnDrawDino((int)dnY, 0, TFT_WHITE, false);
  dnNext = millis() + 300;
  ack("s0");
}

void dnTick() {
  const int ground = DN_GROUND - DN_H;
  int k;
  while ((k = popKey())) {
    if (!dnAlive) { if (k == K_A || k == K_UP) dnReset(); continue; }
    if ((k == K_A || k == K_UP) && dnY >= ground) dnVy = -8.5f;     // salto
    else if (k == K_DOWN && dnY < ground) dnVy = max(dnVy, 6.0f);   // caída rápida
  }
  if (!dnAlive || millis() < dnNext) return;
  dnNext = millis() + 16;
  dnTicks++;

  dnScore = dnTicks / 6;
  dnSpeed = min(8.0f, 3.5f + dnScore * 0.009f);

  // dino
  dnVy += 0.5f;
  dnY += dnVy;
  if (dnY >= ground) { dnY = ground; dnVy = 0; }
  int leg = (dnY >= ground) ? ((dnTicks / 6) & 1) : 0;
  if ((int)dnY != dnOldY || leg != dnOldLeg) {
    tft.fillRect(DN_X - 1, dnOldY - 1, DN_W + 2, DN_H + 3, TFT_BLACK);
    dnOldY = (int)dnY;
    dnOldLeg = leg;
  }

  // piedritas del suelo (dan sensación de velocidad)
  for (int i = 0; i < 8; i++) {
    tft.fillRect((int)dnPebble[i], DN_GROUND + 6 + (i % 3) * 5, 3, 1, TFT_BLACK);
    dnPebble[i] -= dnSpeed;
    if (dnPebble[i] < 0) dnPebble[i] += 330;
    tft.fillRect((int)dnPebble[i], DN_GROUND + 6 + (i % 3) * 5, 3, 1, tft.color565(90, 90, 90));
  }

  // cactus: mover, colisionar, generar
  float lastX = -1000;
  for (int i = 0; i < 3; i++) {
    if (!dnObs[i].on) continue;
    const CactusDef d = DN_TYPES[dnObs[i].type];
    dnObs[i].x -= dnSpeed;
    // solo se borra la franja que el cactus deja libre a su derecha (sin parpadeo)
    tft.fillRect((int)dnObs[i].x + d.w, DN_GROUND - d.h, (int)dnSpeed + 3, d.h, TFT_BLACK);
    if (dnObs[i].x + d.w < 0) {
      tft.fillRect(0, DN_GROUND - d.h, d.w + (int)dnSpeed + 4, d.h, TFT_BLACK);
      dnObs[i].on = false;
      continue;
    }
    lastX = max(lastX, dnObs[i].x);
    int cx = (int)dnObs[i].x + 2, cy = DN_GROUND - d.h + 2, cw = d.w - 4, ch = d.h - 2;
    int px = DN_X + 4, py = (int)dnY + 3, pw = 14, ph = 20;
    if (px < cx + cw && px + pw > cx && py < cy + ch && py + ph > cy) {
      dnAlive = false;
    }
  }
  if (dnAlive && lastX < 320 - (110 + dnSpeed * 14 + random(0, 110))) {
    for (int i = 0; i < 3; i++) {
      if (!dnObs[i].on) {
        dnObs[i] = {320.0f, (uint8_t)random(0, 3), true};
        break;
      }
    }
  }
  for (int i = 0; i < 3; i++)
    if (dnObs[i].on) dnDrawCactus(dnObs[i].x, dnObs[i].type, tft.color565(200, 200, 200));

  dnDrawDino((int)dnY, leg, TFT_WHITE, !dnAlive);

  if (dnScore != dnShown) { dnShown = dnScore; dnDrawScore(); }
  if (dnScore - dnLastAck >= 5) { dnLastAck = dnScore; ack("s" + String(dnScore)); }
  if (!dnAlive) {
    gameOverlay("GAME OVER", "Puntos " + String(dnScore));
    ack("o" + String(dnScore));
  }
}

// ---- Flappy: A o ↑ aletea; pasá entre los caños ----
#define FB_GROUND 160
#define FB_BX 56
#define FB_BW 16
#define FB_BH 12
#define FB_PW 30
#define FB_GAP 52
struct Pipe { float x; int gapY; bool passed, on; };
Pipe fbPipes[4];
float fbY, fbVy, fbSpeed;
int fbOldY, fbScore, fbShown;
bool fbAlive = false, fbStarted = false;
uint32_t fbNext = 0, fbDeadAt = 0;

uint16_t fbSky() { return tft.color565(78, 192, 202); }

void fbDrawPipe(const Pipe& p) {
  uint16_t body = tft.color565(115, 191, 46), cap = tft.color565(80, 150, 30);
  int x = (int)p.x, g = p.gapY;
  tft.fillRect(x, 0, FB_PW, g - 8, body);
  tft.fillRect(x - 2, g - 8, FB_PW + 4, 8, cap);
  tft.fillRect(x - 2, g + FB_GAP, FB_PW + 4, 8, cap);
  tft.fillRect(x, g + FB_GAP + 8, FB_PW, FB_GROUND - (g + FB_GAP + 8), body);
}

void fbDrawBird(int y) {
  tft.fillRect(FB_BX, y, FB_BW, FB_BH, tft.color565(247, 213, 66));
  tft.fillRect(FB_BX + 2, y + 6, 7, 4, tft.color565(230, 170, 50));   // ala
  tft.fillRect(FB_BX + 10, y + 2, 4, 4, TFT_WHITE);                    // ojo
  tft.fillRect(FB_BX + 12, y + 3, 2, 2, TFT_BLACK);
  tft.fillRect(FB_BX + 15, y + 6, 5, 3, tft.color565(240, 100, 40));   // pico
}

void fbDrawScore() {
  tft.setTextDatum(TC_DATUM);
  tft.setTextColor(TFT_WHITE);
  tft.setTextSize(3);
  tft.drawString(String(fbScore), 160, 8);
}

void fbReset() {
  tft.fillScreen(fbSky());
  tft.fillRect(0, FB_GROUND, 320, 10, tft.color565(222, 216, 149));
  tft.fillRect(0, FB_GROUND, 320, 2, tft.color565(115, 191, 46));
  for (int i = 0; i < 4; i++) fbPipes[i].on = false;
  fbY = 70; fbVy = 0; fbSpeed = 2.4f;
  fbOldY = (int)fbY;
  fbScore = fbShown = 0;
  fbAlive = true; fbStarted = false;
  fbDrawBird((int)fbY);
  fbDrawScore();
  tft.setTextSize(2);
  tft.setTextDatum(MC_DATUM);
  tft.setTextColor(TFT_WHITE);
  tft.drawString("Toca para volar", 160, 118);
  fbNext = millis() + 300;
  ack("s0");
}

void fbTick() {
  int k;
  while ((k = popKey())) {
    bool flap = (k == K_A || k == K_UP);
    if (!fbAlive) {
      if (flap && millis() > fbDeadAt) fbReset();
      continue;
    }
    if (flap) {
      if (!fbStarted) {
        fbStarted = true;
        tft.fillRect(60, 104, 200, 28, fbSky());  // borra el cartel
      }
      fbVy = -4.4f;
    }
  }
  if (!fbAlive || !fbStarted || millis() < fbNext) return;
  fbNext = millis() + 16;

  fbSpeed = min(3.6f, 2.4f + fbScore * 0.03f);
  fbVy = min(fbVy + 0.28f, 6.5f);
  fbY += fbVy;
  if (fbY < 0) { fbY = 0; fbVy = 0; }

  if (fbScore != fbShown) {  // limpiar el número viejo antes de redibujar
    tft.fillRect(130, 6, 60, 28, fbSky());
    fbShown = fbScore;
  }
  tft.fillRect(FB_BX - 1, fbOldY - 1, FB_BW + 7, FB_BH + 2, fbSky());
  fbOldY = (int)fbY;

  // caños: mover, puntuar, colisionar, generar
  float lastX = -1000;
  for (int i = 0; i < 4; i++) {
    Pipe& p = fbPipes[i];
    if (!p.on) continue;
    p.x -= fbSpeed;
    tft.fillRect((int)p.x + FB_PW + 2, 0, (int)fbSpeed + 3, FB_GROUND, fbSky());
    if (p.x + FB_PW + 2 < 0) {
      tft.fillRect(0, 0, FB_PW + 6 + (int)fbSpeed, FB_GROUND, fbSky());
      p.on = false;
      continue;
    }
    lastX = max(lastX, p.x);
    if (!p.passed && p.x + FB_PW < FB_BX) { p.passed = true; fbScore++; ack("s" + String(fbScore)); }
    int bx = FB_BX + 2, by = (int)fbY + 2, bw = FB_BW - 2, bh = FB_BH - 3;
    if (bx + bw > p.x && bx < p.x + FB_PW && (by < p.gapY || by + bh > p.gapY + FB_GAP)) fbAlive = false;
  }
  if ((int)fbY + FB_BH >= FB_GROUND) { fbY = FB_GROUND - FB_BH; fbAlive = false; }
  if (fbAlive && lastX < 320 - (150 + (int)fbSpeed * 6)) {
    for (int i = 0; i < 4; i++) {
      if (!fbPipes[i].on) { fbPipes[i] = {320.0f, (int)random(30, 79), false, true}; break; }
    }
  }
  for (int i = 0; i < 4; i++) if (fbPipes[i].on) fbDrawPipe(fbPipes[i]);
  fbDrawBird((int)fbY);
  fbDrawScore();

  if (!fbAlive) {
    fbDeadAt = millis() + 500;
    gameOverlay("GAME OVER", "Puntos " + String(fbScore));
    ack("o" + String(fbScore));
  }
}

// ---- Dibujo en vivo: la app manda trazos y se pintan al instante ----
// Paquetes (DRAW): 01 = borrar | 02 [color u16 BE][ancho u8][n u8][(x u16, y u16) * n]
#define DQ_N 32
uint8_t dq[DQ_N][184];
uint8_t dqLen[DQ_N];
volatile uint8_t dqHead = 0, dqTail = 0;

void dqPush(const uint8_t* d, size_t len) {
  uint8_t n = (dqHead + 1) % DQ_N;
  if (n == dqTail || len == 0 || len > 184) return;  // cola llena: se descarta
  memcpy(dq[dqHead], d, len);
  dqLen[dqHead] = len;
  dqHead = n;
}

void drawReset() {
  dqHead = dqTail = 0;
  tft.fillScreen(TFT_BLACK);
}

// Reproductor: la app manda el cuadro (img_blit) y la barra con rectángulos; mismo reset que el dibujo.

void drawTick() {
  while (dqTail != dqHead) {
    const uint8_t* p = dq[dqTail];
    int len = dqLen[dqTail];
    if (p[0] == 1) {
      tft.fillScreen(TFT_BLACK);
    } else if (p[0] == 4 && len >= 2) {  // varios rectángulos: [04][n]([color u16][x][y][w][h] u16 BE) * n
      int n = p[1];
      for (int i = 0; i < n && 2 + i * 10 + 9 < len; i++) {
        const uint8_t* r = p + 2 + i * 10;
        uint16_t col = (r[0] << 8) | r[1];
        tft.fillRect((r[2] << 8) | r[3], (r[4] << 8) | r[5], (r[6] << 8) | r[7], (r[8] << 8) | r[9], col);
      }
    } else if (p[0] == 3 && len >= 11) {  // rectángulo: [03][color u16][x][y][w][h] (u16 BE)
      uint16_t col = (p[1] << 8) | p[2];
      int x = (p[3] << 8) | p[4], y = (p[5] << 8) | p[6];
      int w = (p[7] << 8) | p[8], h = (p[9] << 8) | p[10];
      tft.fillRect(x, y, w, h, col);
    } else if (p[0] == 2 && len >= 5) {
      uint16_t col = (p[1] << 8) | p[2];
      int r = max(1, (int)p[3] / 2);
      int n = p[4];
      int px = 0, py = 0;
      for (int i = 0; i < n && 5 + i * 4 + 3 < len; i++) {
        int x = (p[5 + i * 4] << 8) | p[6 + i * 4];
        int y = (p[7 + i * 4] << 8) | p[8 + i * 4];
        if (i == 0) {
          tft.fillCircle(x, y, r, col);
        } else {
          float dx = x - px, dy = y - py;
          float dist = sqrtf(dx * dx + dy * dy);
          int steps = max(1, (int)ceilf(dist / max(1.0f, r * 0.6f)));
          for (int s2 = 1; s2 <= steps; s2++)
            tft.fillCircle(px + dx * s2 / steps, py + dy * s2 / steps, r, col);
        }
        px = x; py = y;
      }
    }
    dqTail = (dqTail + 1) % DQ_N;
  }
}

// ---- Seguridad: solo celus emparejados ----
// Todas las characteristics exigen conexión autenticada (passkey de 6 dígitos).
// El código solo se muestra en la pantalla durante la "ventana de emparejamiento"
// (mantener BOOT 2 s, o automática si no hay ningún celu emparejado).
bool pairingOpen = false;
uint32_t pairingUntil = 0, pairingPass = 0;
volatile bool pairingDone = false;
volatile bool pairReq = false, forgetReq = false, sleepReq = false;
volatile bool linkUp = false, linkAuthed = false;
volatile uint16_t linkHandle = 0;
volatile uint32_t linkAt = 0;

uint32_t randPass() { return 100000 + esp_random() % 900000; }
void hidePasskey() { NimBLEDevice::setSecurityPasskey(randPass()); }  // nadie lo ve

void openPairing(uint32_t ms) {
  pairingPass = randPass();
  NimBLEDevice::setSecurityPasskey(pairingPass);
  pairingOpen = true;
  pairingDone = false;
  pairingUntil = millis() + ms;
  gameReq = 6;
}

void pairDraw(bool full) {
  uint32_t left = pairingUntil > millis() ? (pairingUntil - millis()) / 1000 : 0;
  if (full) {
    tft.fillScreen(TFT_BLACK);
    tft.setTextDatum(TC_DATUM);
    tft.setTextColor(TFT_WHITE);
    tft.setTextSize(3);
    tft.drawString("EMPAREJAR", 160, 14);
    tft.setTextSize(6);
    tft.setTextColor(tft.color565(120, 255, 170));
    tft.drawString(String(pairingPass), 160, 62);
    tft.setTextSize(2);
    tft.setTextColor(tft.color565(150, 150, 150));
    tft.drawString("Ingresa el codigo", 160, 124);
  }
  tft.fillRect(120, 148, 80, 18, TFT_BLACK);
  tft.setTextDatum(TC_DATUM);
  tft.setTextSize(2);
  tft.setTextColor(tft.color565(150, 150, 150));
  tft.drawString(String(left) + " s", 160, 148);
}

void pairTick() {
  static uint32_t lastSec = 0;
  if (millis() - lastSec >= 1000) { lastSec = millis(); pairDraw(false); }
  if (pairingDone || millis() > pairingUntil) {
    pairingOpen = false;
    hidePasskey();
    gameReq = -1;  // vuelve a lo que se mostraba
  }
}

// Sueño profundo: pantalla y radio apagados, consumo mínimo. Se despierta
// con el botón RST (o reenchufando el USB); si hay botón KEY, también con él.
void goToSleep() {
  gameOverlay("APAGADA", "RST para volver");
  delay(2000);
  ledcWrite(0, 0);
  tft.writecommand(0x28);  // display off
  tft.writecommand(0x10);  // sleep in
  pinMode(PIN_BL, OUTPUT);
  digitalWrite(PIN_BL, LOW);
  gpio_hold_en((gpio_num_t)PIN_BL);
  digitalWrite(PIN_POWER_ON, LOW);
  gpio_hold_en((gpio_num_t)PIN_POWER_ON);
  gpio_deep_sleep_hold_en();
  NimBLEDevice::deinit(true);
  rtc_gpio_pullup_en(GPIO_NUM_14);
  esp_sleep_enable_ext0_wakeup(GPIO_NUM_14, 0);
  esp_deep_sleep_start();
}

void forgetAll() {
  NimBLEDevice::deleteAllBonds();
  if (linkUp) NimBLEDevice::getServer()->disconnect(linkHandle);
  gameOverlay("OLVIDADOS", "ningun celu");
  delay(1500);
  dirty = true;
  openPairing(180000);  // para poder emparejar de nuevo
}

// ---- Efectos: animaciones generadas en la placa (sin tráfico Bluetooth) ----
// Se calculan a 160x85 y se dibujan al doble. Los colores internos son RGB565
// "nativos"; al empujar a la pantalla se intercambian los bytes (como las imágenes).
#define FX_W 160
#define FX_H 85
uint16_t* fxBuf = nullptr;
uint8_t *fxAng = nullptr, *fxRad = nullptr, *fxHeat = nullptr, *fxMx = nullptr;
uint16_t fxPal[256], fxFire[256];
uint8_t fxSin[256];
bool fxLut = false;
int fxId = 0, fxSpeed = 5, fxStarted = -1;
uint16_t fxCol = 0;
bool fxHasCol = false, fxNoSave = false;
uint32_t fxT = 0, fxNext = 0;
// estado propio de algunos efectos
uint8_t spBar[20], spTgt[20], spPeak[20];
int16_t stX[70], stY[70], stZ[70];
int16_t mxHead[40];
// radar: blips que nacen al pasar el haz
uint8_t rdAng[16], rdRad[16], rdLife[16];
// gusanos: cabezas (x/y en 8.8 fijo, dir 0-255)
uint16_t wmX[5], wmY[5];
uint8_t wmDir[5], wmHue[5];
// tormenta: gotas
int16_t stDropX[40], stDropY[40];
uint8_t stDropSp[40];
uint8_t stFlash = 0;
uint32_t stNextBolt = 0;

static inline uint32_t fxRnd() {
  static uint32_t x = 2463534242u;
  x ^= x << 13; x ^= x >> 17; x ^= x << 5;
  return x;
}

static inline uint16_t fxScale(uint16_t c, uint8_t b) {
  uint16_t r = ((c >> 11) & 31) * b >> 8, g = ((c >> 5) & 63) * b >> 8, bl = (c & 31) * b >> 8;
  return (r << 11) | (g << 5) | bl;
}

void fxBuildLut() {
  for (int i = 0; i < 256; i++) {
    fxSin[i] = (uint8_t)(127.5f + 127.5f * sinf(i * 2 * PI / 256));
    float h = i / 256.0f * 6;
    int k = (int)h;
    float f = h - k;
    uint8_t q = 255 * (1 - f), t = 255 * f, r, g, b;
    switch (k % 6) {
      case 0: r = 255; g = t; b = 0; break;
      case 1: r = q; g = 255; b = 0; break;
      case 2: r = 0; g = 255; b = t; break;
      case 3: r = 0; g = q; b = 255; break;
      case 4: r = t; g = 0; b = 255; break;
      default: r = 255; g = 0; b = q; break;
    }
    fxPal[i] = tft.color565(r, g, b);
    // Paleta del fuego de Doom: negro, rojo, naranja, amarillo, blanco.
    static const uint32_t doomRgb[37] = {
      0x070707, 0x1F0707, 0x2F0F07, 0x470F07, 0x571707, 0x671F07, 0x771F07, 0x8F2707,
      0x9F2F07, 0xAF3F07, 0xBF4707, 0xC74707, 0xDF4F07, 0xDF5707, 0xDF5707, 0xD75F07,
      0xD75F07, 0xD7670F, 0xCF6F0F, 0xCF770F, 0xCF7F0F, 0xCF8717, 0xC78717, 0xC78F17,
      0xC7971F, 0xBF9F1F, 0xBF9F1F, 0xBFA727, 0xBFA727, 0xBFAF2F, 0xB7AF2F, 0xB7B72F,
      0xB7B737, 0xCFCF6F, 0xDFDF9F, 0xEFEFC7, 0xFFFFFF,
    };
    uint32_t c = doomRgb[i < 37 ? i : 36];
    fxFire[i] = tft.color565((c >> 16) & 255, (c >> 8) & 255, c & 255);
  }
  for (int y = 0; y < FX_H; y++)
    for (int x = 0; x < FX_W; x++) {
      float dx = x - 79.5f, dy = y - 42.0f;
      fxRad[y * FX_W + x] = (uint8_t)min(255.0f, sqrtf(dx * dx + dy * dy) * 255.0f / 91.0f);
      fxAng[y * FX_W + x] = (uint8_t)((atan2f(dy, dx) + PI) * 255.0f / (2 * PI));
    }
  fxLut = true;
}

void fxStart() {
  if (!fxBuf) {
    fxBuf = (uint16_t*)malloc(FX_W * FX_H * 2);
    fxAng = (uint8_t*)malloc(FX_W * FX_H);
    fxRad = (uint8_t*)malloc(FX_W * FX_H);
    fxHeat = (uint8_t*)malloc(FX_W * FX_H);
    fxMx = (uint8_t*)malloc(FX_W * FX_H);
  }
  if (!fxBuf || !fxAng || !fxRad || !fxHeat || !fxMx) return;
  if (!fxLut) fxBuildLut();
  tft.fillScreen(TFT_BLACK);
  memset(fxBuf, 0, FX_W * FX_H * 2);
  memset(fxHeat, 0, FX_W * FX_H);
  memset(fxMx, 0, FX_W * FX_H);
  memset(spBar, 0, sizeof(spBar));
  memset(spPeak, 0, sizeof(spPeak));
  for (int i = 0; i < 70; i++) { stX[i] = random(-160, 160); stY[i] = random(-85, 85); stZ[i] = random(20, 160); }
  for (int i = 0; i < 40; i++) mxHead[i] = random(-FX_H, 0);
  memset(rdLife, 0, sizeof(rdLife));
  for (int i = 0; i < 5; i++) {
    wmX[i] = random(0, FX_W) << 8;
    wmY[i] = random(0, FX_H) << 8;
    wmDir[i] = random(0, 256);
    wmHue[i] = i * 51;
  }
  for (int i = 0; i < 40; i++) {
    stDropX[i] = random(0, FX_W);
    stDropY[i] = random(-FX_H, FX_H);
    stDropSp[i] = 1 + random(0, 3);
  }
  stFlash = 0;
  stNextBolt = 0;
  fxNext = 0;
}

static inline void kPix(int x, int y, uint16_t c) {
  if ((unsigned)x >= FX_W || (unsigned)y >= FX_H) return;
  fxBuf[y * FX_W + x] = c;
}

static void kEllipse(int cx, int cy, int rx, int ry, uint16_t c) {
  if (rx <= 0 || ry <= 0) return;
  const int32_t rx2 = rx * rx, ry2 = ry * ry, lim = rx2 * ry2;
  for (int y = -ry; y <= ry; y++)
    for (int x = -rx; x <= rx; x++)
      if ((int32_t)x * x * ry2 + (int32_t)y * y * rx2 <= lim) kPix(cx + x, cy + y, c);
}

// Sonrisa: las comisuras quedan arriba y el centro abajo.
static void kSmile(int cx, int cy, int hw, int depth, int thick, uint16_t c) {
  if (hw < 1) return;
  for (int x = -hw; x <= hw; x++) {
    int top = cy + depth - (x * x * depth) / (hw * hw);
    for (int t = 0; t < thick; t++) kPix(cx + x, top + t, c);
  }
}

static void kHeart(int cx, int cy, uint16_t c) {
  static const uint8_t rows[6] = {0x36, 0x7F, 0x7F, 0x3E, 0x1C, 0x08};
  for (int y = 0; y < 6; y++)
    for (int x = 0; x < 7; x++)
      if (rows[y] & (0x40 >> x)) {
        int px = cx - 6 + x * 2, py = cy - 6 + y * 2;
        kPix(px, py, c); kPix(px + 1, py, c);
        kPix(px, py + 1, c); kPix(px + 1, py + 1, c);
      }
}

static void kStar(int cx, int cy, int r, uint16_t c) {
  for (int i = -r; i <= r; i++) {
    kPix(cx + i, cy, c);
    kPix(cx, cy + i, c);
    if (abs(i) <= r / 2) {
      kPix(cx + i, cy + i, c);
      kPix(cx + i, cy - i, c);
    }
  }
}

static void kEyeOpen(int cx, int cy, int ry, uint16_t ink, uint16_t white) {
  kEllipse(cx, cy, 6, ry, ink);
  kEllipse(cx - 2, cy - ry / 3, 2, 2, white);
}

static void kEyeShut(int cx, int cy, uint16_t ink) {
  for (int x = -7; x <= 7; x++) {
    int y = cy - (7 - abs(x)) / 5;
    kPix(cx + x, y, ink);
    kPix(cx + x, y + 1, ink);
  }
}

// Ojo estilo >< (apunta hacia adentro si pointRight).
static void kEyeChev(int cx, int cy, bool pointRight, uint16_t ink) {
  for (int i = 0; i <= 6; i++) {
    int x = pointRight ? cx + 5 - i : cx - 5 + i;
    kPix(x, cy - i, ink);
    kPix(x, cy + i, ink);
    kPix(x, cy - i + 1, ink);
    kPix(x, cy + i + 1, ink);
  }
}

void fxPush() {
  static uint16_t line2[FX_W * 4];
  for (int y = 0; y < FX_H; y++) {
    const uint16_t* src = fxBuf + y * FX_W;
    for (int x = 0; x < FX_W; x++) {
      uint16_t v = __builtin_bswap16(src[x]);
      line2[2 * x] = line2[2 * x + 1] = v;
    }
    memcpy(line2 + FX_W * 2, line2, FX_W * 4);
    tft.pushImage(0, 2 * y, FX_W * 2, 2, line2);
  }
}

void fxTick() {
  if (!fxBuf || millis() < fxNext) return;
  uint32_t period = 16;
  fxT += fxSpeed;
  uint8_t t = fxT >> 1;  // "tiempo" de 8 bits que avanza según la velocidad

  switch (fxId) {
    case 1: {  // Arcoíris diagonal
      for (int y = 0; y < FX_H; y++)
        for (int x = 0; x < FX_W; x++) fxBuf[y * FX_W + x] = fxPal[(uint8_t)(x + y * 2 + t)];
      break;
    }
    case 2: {  // Respiración: un color que sube y baja suave
      uint16_t base = fxHasCol ? fxCol : fxPal[(uint8_t)(fxT >> 4)];
      uint8_t b = 12 + (fxSin[(uint8_t)(fxT >> 2)] * 243 >> 8);
      tft.fillScreen(fxScale(base, b));
      fxNext = millis() + 20;
      return;
    }
    case 3: {  // Plasma psicodélico
      for (int y = 0; y < FX_H; y++)
        for (int x = 0; x < FX_W; x++) {
          int v = fxSin[(uint8_t)(x * 3 + t)] + fxSin[(uint8_t)(y * 5 - t)] +
                  fxSin[(uint8_t)((x + y) * 2 + t * 2)] + fxSin[(uint8_t)(fxRad[y * FX_W + x] * 3 - t)];
          fxBuf[y * FX_W + x] = fxPal[(uint8_t)(v / 4 + t / 2)];
        }
      break;
    }
    case 4: {  // Túnel hipnótico
      for (int i = 0; i < FX_W * FX_H; i++) {
        int r = fxRad[i];
        int v = 2048 / (r + 14) * 4 + t * 2;
        uint8_t chk = ((fxAng[i] * 2 + t) >> 4 ^ (v >> 4)) & 1 ? 255 : 90;
        fxBuf[i] = fxScale(fxPal[(uint8_t)(v + fxAng[i] / 2)], chk);
      }
      break;
    }
    case 5: {  // Ondas concéntricas
      for (int i = 0; i < FX_W * FX_H; i++) {
        uint8_t r = fxRad[i];
        fxBuf[i] = fxScale(fxPal[(uint8_t)(r + t)], fxSin[(uint8_t)(r * 4 - t * 3)]);
      }
      break;
    }
    case 6: {  // Espectro (barras de ecualizador)
      const int N = 20;
      for (int i = 0; i < N; i++) {
        if (random(0, 100) < 14) spTgt[i] = random(25, 255);
        spBar[i] += ((int)spTgt[i] - (int)spBar[i]) / 3;
        if (spBar[i] > spPeak[i]) spPeak[i] = spBar[i];
        else if (spPeak[i] > 2) spPeak[i] -= 2;
      }
      memset(fxBuf, 0, FX_W * FX_H * 2);
      for (int x = 0; x < FX_W; x++) {
        int bi = x / 8;
        if (x % 8 == 7) continue;  // separación entre barras
        int h = spBar[bi] * FX_H / 255, pk = spPeak[bi] * FX_H / 255;
        for (int k = 0; k < h; k++) {
          int y = FX_H - 1 - k;
          fxBuf[y * FX_W + x] = fxPal[(uint8_t)(85 - k * 85 / FX_H + (t >> 3))];  // verde→rojo
        }
        if (pk < FX_H) fxBuf[(FX_H - 1 - pk) * FX_W + x] = 0xFFFF;
      }
      period = 33;
      break;
    }
    case 7: {  // Fuego estilo Doom: el calor nace abajo y trepa perdiendo intensidad
      for (int x = 0; x < FX_W; x++) fxHeat[(FX_H - 1) * FX_W + x] = 36;
      for (int y = 1; y < FX_H; y++)
        for (int x = 0; x < FX_W; x++) {
          int src = y * FX_W + x;
          uint8_t pixel = fxHeat[src];
          if (pixel == 0) {
            fxHeat[src - FX_W] = 0;
            continue;
          }
          int wind = fxRnd() & 3;
          int dstX = x - wind + 1;
          if (dstX < 0) dstX = 0;
          else if (dstX >= FX_W) dstX = FX_W - 1;
          int decay = (int)pixel - (wind & 1);
          fxHeat[(y - 1) * FX_W + dstX] = decay < 0 ? 0 : decay;
        }
      for (int i = 0; i < FX_W * FX_H; i++) {
        uint8_t h = fxHeat[i];
        fxBuf[i] = fxFire[h > 36 ? 36 : h];
      }
      period = 45 - fxSpeed * 3;
      break;
    }
    case 8: {  // Estrellas (viaje por el espacio)
      memset(fxBuf, 0, FX_W * FX_H * 2);
      uint16_t base = fxHasCol ? fxCol : 0xFFFF;
      for (int i = 0; i < 70; i++) {
        stZ[i] -= 1 + fxSpeed / 3;
        if (stZ[i] < 4) { stX[i] = random(-160, 160); stY[i] = random(-85, 85); stZ[i] = 160; }
        int sx = 80 + stX[i] * 40 / stZ[i], sy = 42 + stY[i] * 40 / stZ[i];
        if (sx < 0 || sx >= FX_W - 1 || sy < 0 || sy >= FX_H - 1) { stZ[i] = 3; continue; }
        uint16_t c = fxScale(base, 255 - stZ[i] * 255 / 170);
        fxBuf[sy * FX_W + sx] = c;
        if (stZ[i] < 70) { fxBuf[sy * FX_W + sx + 1] = c; fxBuf[(sy + 1) * FX_W + sx] = c; }
      }
      break;
    }
    case 9: {  // Lluvia digital
      uint16_t base = fxHasCol ? fxCol : tft.color565(0, 255, 70);
      for (int i = 0; i < FX_W * FX_H; i++) fxMx[i] = fxMx[i] > 6 ? fxMx[i] - (fxMx[i] >> 3) - 2 : 0;
      for (int c = 0; c < 40; c++) {
        mxHead[c] += 1 + fxSpeed / 4;
        if (mxHead[c] >= FX_H + random(0, 20)) mxHead[c] = random(-30, 0);
        if (mxHead[c] >= 0 && mxHead[c] < FX_H)
          for (int dx = 0; dx < 3; dx++) fxMx[mxHead[c] * FX_W + c * 4 + dx] = 255;
      }
      for (int i = 0; i < FX_W * FX_H; i++) fxBuf[i] = fxScale(base, fxMx[i]);
      break;
    }
    case 10: {  // Lava lamp (metaballs)
      int bx[6], by[6];
      for (int i = 0; i < 6; i++) {
        bx[i] = 20 + ((fxSin[(uint8_t)(t + i * 43)] * (FX_W - 40)) >> 8);
        by[i] = 10 + ((fxSin[(uint8_t)(t / 2 + i * 71 + 90)] * (FX_H - 20)) >> 8);
      }
      const int R2 = 28 * 28;
      for (int y = 0; y < FX_H; y++)
        for (int x = 0; x < FX_W; x++) {
          int field = 0;
          for (int i = 0; i < 6; i++) {
            int dx = x - bx[i], dy = y - by[i];
            int d2 = dx * dx + dy * dy + 1;
            field += R2 / d2;
          }
          if (field > 255) field = 255;
          fxBuf[y * FX_W + x] = field > 18 ? fxPal[(uint8_t)(field + (t >> 1))] : tft.color565(8, 2, 12);
        }
      period = 28;
      break;
    }
    case 11: {  // Aurora boreal
      uint16_t green = tft.color565(40, 255, 120), violet = tft.color565(160, 60, 255);
      uint16_t bg = tft.color565(2, 4, 18);
      for (int x = 0; x < FX_W; x++) {
        int edge = 18 + (fxSin[(uint8_t)(x * 2 + t / 2)] >> 2) + (fxSin[(uint8_t)(x * 5 + t)] >> 3) +
                   (fxSin[(uint8_t)(x + t / 3 + 40)] >> 4);
        for (int y = 0; y < FX_H; y++) {
          int d = y - edge;
          uint8_t b = 0;
          if (d >= -8 && d < 48) {
            int fall = 255 - d * 4;
            if (fall < 0) fall = 0;
            int soft = 255 - abs(d < 0 ? d * 20 : 0);
            if (soft < 0) soft = 0;
            b = (fall * soft) >> 8;
            b = (b * (180 + (fxSin[(uint8_t)(x * 3 + y + t)] >> 2))) >> 8;
          }
          uint16_t col = ((x + (t >> 3)) & 32) ? violet : green;
          fxBuf[y * FX_W + x] = b > 8 ? fxScale(col, b) : bg;
        }
      }
      period = 24;
      break;
    }
    case 12: {  // Latido (corazón lub-dub)
      // fase 0..63: golpe 0-6, golpe 10-16, reposo
      uint8_t ph = (fxT >> 2) & 63;
      uint8_t beat = 0;
      if (ph < 6) beat = 255 - ph * 40;
      else if (ph >= 10 && ph < 16) beat = 220 - (ph - 10) * 35;
      float s = 28.0f + beat * (14.0f / 255.0f);
      uint16_t red = tft.color565(255, 30, 60);
      memset(fxBuf, 0, FX_W * FX_H * 2);
      for (int y = 0; y < FX_H; y++)
        for (int x = 0; x < FX_W; x++) {
          float u = (x - 80) / s, v = (42 - y) / s;
          float a = u * u + v * v - 1.0f;
          float f = a * a * a - u * u * v * v * v;
          if (f <= 0.0f) {
            uint8_t glow = beat > 40 ? beat : 40;
            fxBuf[y * FX_W + x] = fxScale(red, glow);
          } else if (f < 0.35f) {
            fxBuf[y * FX_W + x] = fxScale(red, (uint8_t)((0.35f - f) / 0.35f * beat));
          }
        }
      period = 22;
      break;
    }
    case 13: {  // Radar
      uint8_t sweep = t;
      uint16_t green = tft.color565(0, 255, 70), dim = tft.color565(0, 40, 18);
      for (int i = 0; i < FX_W * FX_H; i++) {
        uint8_t a = fxAng[i], r = fxRad[i];
        uint8_t da = (uint8_t)(a - sweep);
        uint8_t wedge = da < 12 ? 255 - da * 18 : 0;
        uint8_t ring = ((r + 4) & 63) < 2 && r < 240 ? 45 : 0;
        uint8_t b = wedge > ring ? wedge : ring;
        if (r < 3) b = 255;
        if (r > 240) b = 0;
        fxBuf[i] = b ? fxScale(green, b > 45 ? b : 45) : 0;
        if (!wedge && ring) fxBuf[i] = dim;
        if (r < 3) fxBuf[i] = green;
      }
      for (int i = 0; i < 16; i++) {
        if (rdLife[i] == 0 && random(0, 40) == 0) {
          rdAng[i] = sweep;
          rdRad[i] = 30 + random(0, 180);
          rdLife[i] = 40 + random(0, 40);
        }
        if (rdLife[i] == 0) continue;
        rdLife[i]--;
        // fxSin: 128±127; radio LUT ~0..255 ≈ 0..91 px
        int cx = 80 + ((int)(fxSin[(uint8_t)(rdAng[i] + 64)] - 128) * (int)rdRad[i]) / 400;
        int cy = 42 + ((int)(fxSin[rdAng[i]] - 128) * (int)rdRad[i]) / 400;
        if (cx < 1 || cx >= FX_W - 1 || cy < 1 || cy >= FX_H - 1) continue;
        uint8_t b = min(255, rdLife[i] * 6);
        uint16_t c = fxScale(green, b);
        fxBuf[cy * FX_W + cx] = c;
        fxBuf[cy * FX_W + cx + 1] = c;
        fxBuf[(cy + 1) * FX_W + cx] = c;
      }
      period = 20;
      break;
    }
    case 14: {  // Caleidoscopio (6 gajos)
      for (int i = 0; i < FX_W * FX_H; i++) {
        uint8_t a = (uint8_t)(fxAng[i] + t);
        // 6 sectores de ~42.67 → usamos 43
        uint8_t sec = 43;
        uint8_t fold = a % (sec * 2);
        if (fold > sec) fold = sec * 2 - fold;
        fxBuf[i] = fxPal[(uint8_t)(fxRad[i] + fold * 3 + (t >> 1))];
      }
      break;
    }
    case 15: {  // Gusanos de colores
      for (int i = 0; i < FX_W * FX_H; i++) fxMx[i] = fxMx[i] > 8 ? fxMx[i] - (fxMx[i] >> 3) - 3 : 0;
      for (int w = 0; w < 5; w++) {
        wmDir[w] += (int8_t)(fxSin[(uint8_t)(t + w * 50)] - 128) >> 5;
        int step = 180 + fxSpeed * 20;
        wmX[w] += ((int)(fxSin[(uint8_t)(wmDir[w] + 64)] - 128) * step) / 128;
        wmY[w] += ((int)(fxSin[wmDir[w]] - 128) * step) / 128;
        int hx = wmX[w] >> 8, hy = wmY[w] >> 8;
        if (hx < 0) { hx = FX_W - 1; wmX[w] = hx << 8; }
        if (hx >= FX_W) { hx = 0; wmX[w] = 0; }
        if (hy < 0) { hy = FX_H - 1; wmY[w] = hy << 8; }
        if (hy >= FX_H) { hy = 0; wmY[w] = 0; }
        for (int dy = -1; dy <= 1; dy++)
          for (int dx = -1; dx <= 1; dx++) {
            int px = hx + dx, py = hy + dy;
            if (px < 0 || px >= FX_W || py < 0 || py >= FX_H) continue;
            fxMx[py * FX_W + px] = 255;
            fxHeat[py * FX_W + px] = wmHue[w];  // tono por gusano
          }
        wmHue[w] += 1 + fxSpeed / 5;
      }
      for (int i = 0; i < FX_W * FX_H; i++) {
        uint8_t b = fxMx[i];
        fxBuf[i] = b ? fxScale(fxPal[fxHeat[i]], b) : 0;
      }
      break;
    }
    case 16: {  // Lluvia con relámpagos
      memset(fxBuf, 0, FX_W * FX_H * 2);
      uint16_t drop = tft.color565(120, 160, 255);
      for (int i = 0; i < 40; i++) {
        stDropY[i] += stDropSp[i] + fxSpeed / 3;
        if (stDropY[i] >= FX_H) {
          stDropY[i] = random(-20, 0);
          stDropX[i] = random(0, FX_W);
          stDropSp[i] = 1 + random(0, 3);
        }
        int x = stDropX[i], y = stDropY[i];
        if (y >= 0 && y < FX_H - 2 && x >= 0 && x < FX_W) {
          fxBuf[y * FX_W + x] = drop;
          if (y + 1 < FX_H) fxBuf[(y + 1) * FX_W + x] = fxScale(drop, 160);
          if (y + 2 < FX_H) fxBuf[(y + 2) * FX_W + x] = fxScale(drop, 80);
        }
      }
      if (stFlash == 0 && millis() > stNextBolt) {
        stFlash = 2 + random(0, 2);
        stNextBolt = millis() + 2500 + random(0, 5000) - fxSpeed * 150;
      }
      if (stFlash > 0) {
        uint8_t b = stFlash == 1 ? 100 : 220;
        uint16_t flash = fxScale(tft.color565(200, 220, 255), b);
        for (int i = 0; i < FX_W * FX_H; i++) {
          uint16_t c = fxBuf[i];
          if (!c) fxBuf[i] = flash;
          else fxBuf[i] = 0xFFFF;
        }
        stFlash--;
      }
      period = 24;
      break;
    }
    case 17: {  // Marea (nivel que sube y baja + onda)
      uint16_t water = fxHasCol ? fxCol : tft.color565(30, 120, 255);
      uint16_t deep = fxScale(water, 140);
      uint16_t sky = tft.color565(4, 8, 20);
      int mid = FX_H / 2;
      int level = mid + ((int)(fxSin[(uint8_t)(fxT >> 3)] - 128) * (FX_H / 3)) / 128;
      for (int x = 0; x < FX_W; x++) {
        int wave = (fxSin[(uint8_t)(x * 3 + t)] - 128) >> 4;
        int surf = level + wave;
        for (int y = 0; y < FX_H; y++) {
          if (y > surf + 1) fxBuf[y * FX_W + x] = deep;
          else if (y >= surf - 1) fxBuf[y * FX_W + x] = water;
          else fxBuf[y * FX_W + x] = sky;
        }
      }
      period = 22;
      break;
    }
    case 18: {  // Carita kawaii: cambia de expresión
      const uint16_t ink = tft.color565(64, 36, 48);
      const uint16_t skin = tft.color565(255, 214, 186);
      const uint16_t blush = tft.color565(255, 130, 160);
      const uint16_t mouth = tft.color565(180, 60, 90);
      int bob = ((int)fxSin[(uint8_t)(fxT >> 2)] - 128) >> 5;
      int cx = 80, cy = 46 + bob;
      // 6 expresiones × 16 pasos. El parpadeo cae al final de las dos primeras.
      int ph = (fxT / 6) % 96;
      int expr = ph / 16;
      bool blink = expr < 2 && (ph % 16) >= 13;
      for (int y = 0; y < FX_H; y++) {
        uint16_t bg = tft.color565(255 - y / 3, 150 + y / 5, 200 + y / 6);
        for (int x = 0; x < FX_W; x++) fxBuf[y * FX_W + x] = bg;
      }
      kEllipse(cx, cy, 54, 36, ink);
      kEllipse(cx, cy, 51, 33, skin);
      kEllipse(cx - 22, cy + 10, 8, 5, blush);
      kEllipse(cx + 22, cy + 10, 8, 5, blush);
      kEllipse(cx - 16, cy - 16, 6, 3, 0xFFFF);  // brillo
      int ey = cy - 6;
      if (expr == 2) {
        kHeart(cx - 16, ey, tft.color565(255, 50, 100));
        kHeart(cx + 16, ey, tft.color565(255, 50, 100));
      } else if (expr == 4) {
        kEyeShut(cx - 16, ey + 2, ink);
        kEyeShut(cx + 16, ey + 2, ink);
      } else if (expr == 5) {
        kEyeChev(cx - 16, ey, false, ink);
        kEyeChev(cx + 16, ey, true, ink);
      } else if (expr == 1 && !blink) {
        kEyeShut(cx - 16, ey, ink);
        kEyeOpen(cx + 16, ey, 8, ink, 0xFFFF);
      } else if (blink) {
        kEyeShut(cx - 16, ey, ink);
        kEyeShut(cx + 16, ey, ink);
      } else if (expr == 3) {
        kEyeOpen(cx - 16, ey, 8, ink, 0xFFFF);
        kEyeOpen(cx + 16, ey, 8, ink, 0xFFFF);
      } else {
        kEyeOpen(cx - 16, ey, 9, ink, 0xFFFF);
        kEyeOpen(cx + 16, ey, 9, ink, 0xFFFF);
      }
      if (expr == 3) kEllipse(cx, cy + 12, 5, 7, mouth);
      else if (expr == 4) kSmile(cx, cy + 10, 6, 2, 2, mouth);
      else if (expr == 5) {
        kSmile(cx - 5, cy + 8, 5, 4, 2, mouth);
        kSmile(cx + 5, cy + 8, 5, 4, 2, mouth);
      } else {
        kSmile(cx, cy + 6, 16, 8, 3, mouth);
      }
      if (expr == 2) {
        kStar(18, 14, 4, tft.color565(255, 230, 80));
        kStar(142, 18, 3, 0xFFFF);
      }
      if (expr == 4) {
        for (int i = 0; i < 6; i++) {
          kPix(cx + 36 + i, cy - 40, ink);
          kPix(cx + 41 - i, cy - 40 + i, ink);
          kPix(cx + 36 + i, cy - 34, ink);
        }
      }
      period = 33;
      break;
    }
    default:
      break;
  }
  fxPush();
  fxNext = millis() + period;
}

void saveFx(bool on) {
  prefs.begin("hebilla", false);
  prefs.putBool("fx", on);
  if (on) {
    prefs.putUChar("fxid", fxId);
    prefs.putUChar("fxs", fxSpeed);
    prefs.putUShort("fxc", fxCol);
    prefs.putBool("fxhc", fxHasCol);
  }
  prefs.end();
}

void loadFx() {  // autoarranque del efecto
  prefs.begin("hebilla", true);
  bool on = prefs.getBool("fx", false);
  if (on) {
    fxId = prefs.getUChar("fxid", 1);
    fxSpeed = prefs.getUChar("fxs", 5);
    fxCol = prefs.getUShort("fxc", 0);
    fxHasCol = prefs.getBool("fxhc", false);
  }
  prefs.end();
  if (on) gameReq = 8;
}

// ---------- Tamagotchi (Shedinja, #292) ----------
// Lógica adaptada de TamaPoke: 1 tick = 1 minuto, nivel = 1 + horas de vida. Solo avanza mientras el juego está abierto.
// Los cuidados los manda la app por INPUT: 9 comer, 10 jugar, 11 luz, 12 bañar, 13 mimar. La placa informa los stats por STATE: {"t":[comida,ánimo,energía,limpieza,popós,nivel,dormido]}.
#define TM_W 320
#define TM_H 170
#define TM_SC 3
#define TM_GROUND 148
TFT_eSprite tmSpr(&tft);
uint8_t tmFull, tmJoy, tmEne, tmHyg, tmPoops;
uint32_t tmAge;
bool tmSleep = false, tmOk = false, tmSync = true;
uint32_t tmTickAt, tmFrameAt, tmActUntil, tmMsgUntil, tmLastMs, tmDrawAt, tmBehUntil, tmZAt;
uint8_t tmAnim, tmFrame, tmSaveCnt;
float tmX = 160, tmTarget = 160;
int8_t tmDir = 1;
enum { TB_IDLE, TB_WALK, TB_FLAIR };
uint8_t tmBeh = TB_IDLE;
const char* tmMsg = "";

struct TmP { float x, y, vx, vy; uint8_t type; int16_t life; };  // 0 corazón 1 baya 2 burbuja 3 chispa 4 zzz
TmP tmP[12];

void tmSpawn(uint8_t type, float x, float y, float vx, float vy, int16_t life) {
  for (auto& p : tmP)
    if (p.life <= 0) { p = {x, y, vx, vy, type, life}; return; }
}

uint8_t tmAdd(int v, int d) { return (uint8_t)constrain(v + d, 0, 100); }
uint8_t tmDrop(uint8_t v, uint8_t d, uint8_t fl) { return v > fl ? (uint8_t)max<int>(fl, v - d) : v; }
uint8_t tmLowest() { return min(min(tmFull, tmJoy), min(tmEne, tmHyg)); }
uint32_t tmLevel() { return min<uint32_t>(999, 1 + tmAge / 60); }

void tmLoad() {
  Preferences p;
  p.begin("tama", true);
  tmFull = p.getUChar("f", 80); tmJoy = p.getUChar("j", 80); tmEne = p.getUChar("e", 80);
  tmHyg = p.getUChar("h", 100); tmPoops = p.getUChar("p", 0); tmAge = p.getUInt("a", 0);
  tmSleep = p.getBool("s", false);
  p.end();
}

void tmSave() {
  Preferences p;
  p.begin("tama", false);
  p.putUChar("f", tmFull); p.putUChar("j", tmJoy); p.putUChar("e", tmEne);
  p.putUChar("h", tmHyg); p.putUChar("p", tmPoops); p.putUInt("a", tmAge);
  p.putBool("s", tmSleep);
  p.end();
}

void tmReport() {
  ack("{\"t\":[" + String(tmFull) + "," + String(tmJoy) + "," + String(tmEne) + "," + String(tmHyg) + "," +
      String(tmPoops) + "," + String(tmLevel()) + "," + String(tmSleep ? 1 : 0) + "]}");
}

void tmSay(const char* m) { tmMsg = m; tmMsgUntil = millis() + 1500; }
void tmAct(uint32_t ms) { tmActUntil = millis() + ms; tmBeh = TB_IDLE; tmBehUntil = millis() + ms + 800; }

void tmStep() {  // un minuto de juego
  if (tmSleep) {
    tmEne = tmAdd(tmEne, 6);
    if (tmAge % 2 == 0) { tmFull = tmDrop(tmFull, 1, 30); tmJoy = tmDrop(tmJoy, 1, 35); }
    if (tmAge % 3 == 0) tmHyg = tmDrop(tmHyg, 1, 45);
  } else {
    tmFull = tmAdd(tmFull, -2);
    tmEne = tmAdd(tmEne, -1);
    if (tmFull > 40 && tmPoops < 3 && random(100) < 15) tmPoops++;
    tmHyg = tmAdd(tmHyg, -(1 + 4 * tmPoops));
    int j = -1;
    if (tmFull < 30) j -= 2;
    if (tmHyg < 30) j -= 2;
    tmJoy = tmAdd(tmJoy, j);
  }
  tmAge++;
  tmSync = true;
  if (++tmSaveCnt >= 5) { tmSaveCnt = 0; tmSave(); }
}

void tmBar(int x, const char* label, uint8_t v) {
  tmSpr.setTextDatum(TL_DATUM);
  tmSpr.setTextSize(1);
  tmSpr.setTextColor(TFT_WHITE);
  tmSpr.drawString(label, x, 3);
  uint16_t c = v > 50 ? tft.color565(60, 220, 110) : v > 25 ? tft.color565(250, 200, 50) : tft.color565(240, 70, 70);
  tmSpr.drawRect(x, 13, 72, 10, tft.color565(110, 110, 130));
  tmSpr.fillRect(x + 1, 14, v * 70 / 100, 8, c);
}

void tmDrawAnim(uint8_t ai, uint8_t fr, int ax, int ay) {
  const SprAnim& a = SPR[ai];
  const uint16_t* px = a.px + (uint32_t)fr * a.w * a.h;
  int x0 = ax + a.ox * TM_SC, y0 = ay + a.oy * TM_SC;
  for (int y = 0; y < a.h; y++) {
    for (int x = 0; x < a.w;) {
      uint16_t c = px[y * a.w + x];
      int x2 = x + 1;
      while (x2 < a.w && px[y * a.w + x2] == c) x2++;
      if (c != SPR_KEY) tmSpr.fillRect(x0 + x * TM_SC, y0 + y * TM_SC, (x2 - x) * TM_SC, TM_SC, c);
      x = x2;
    }
  }
}

void tmHeart(int x, int y, uint16_t c) {
  static const uint8_t h[6] = {0x36, 0x7F, 0x7F, 0x3E, 0x1C, 0x08};
  for (int r = 0; r < 6; r++)
    for (int b = 0; b < 7; b++)
      if (h[r] & (0x40 >> b)) tmSpr.fillRect(x + b * 2, y + r * 2, 2, 2, c);
}

void tmDrawScene() {
  uint32_t now = millis();
  // cielo en 6 franjas + ground
  static const uint8_t day[6][3] = {{60, 120, 215}, {80, 140, 225}, {105, 160, 235}, {130, 180, 240}, {155, 200, 245}, {175, 215, 248}};
  static const uint8_t ngt[6][3] = {{6, 8, 24}, {10, 12, 34}, {14, 16, 44}, {18, 20, 54}, {22, 24, 62}, {26, 28, 70}};
  int bh = TM_GROUND / 6 + 1;
  for (int i = 0; i < 6; i++) {
    const uint8_t* c = tmSleep ? ngt[i] : day[i];
    tmSpr.fillRect(0, i * bh, TM_W, bh, tft.color565(c[0], c[1], c[2]));
  }
  if (tmSleep) {
    tmSpr.fillCircle(272, 52, 14, tft.color565(240, 240, 200));
    tmSpr.fillCircle(279, 48, 12, tft.color565(10, 12, 34));
    for (int i = 0; i < 16; i++) {
      int sx = (i * 73 + 20) % 300 + 8, sy = 30 + (i * 41) % 90;
      if (((now / 450) + i) % 4) tmSpr.fillRect(sx, sy, 2, 2, TFT_WHITE);
    }
  } else {
    uint16_t cl = tft.color565(245, 248, 255);
    for (int i = 0; i < 3; i++) {
      int cx = (int)((now / 120 + i * 130) % 420) - 60, cy = 40 + i * 22;
      tmSpr.fillRoundRect(cx, cy, 46, 11, 5, cl);
      tmSpr.fillRoundRect(cx + 10, cy - 6, 22, 10, 5, cl);
    }
  }
  tmSpr.fillRect(0, TM_GROUND, TM_W, TM_H - TM_GROUND, tft.color565(46, 120, 66));
  tmSpr.fillRect(0, TM_GROUND, TM_W, 3, tft.color565(90, 175, 100));
  // popó
  uint16_t brown = tft.color565(120, 80, 40);
  for (int i = 0; i < tmPoops; i++) {
    int x = 40 + i * 110 + (i * 37) % 30;
    tmSpr.fillRect(x, TM_GROUND + 10, 14, 6, brown);
    tmSpr.fillRect(x + 3, TM_GROUND + 5, 8, 6, brown);
    tmSpr.fillRect(x + 5, TM_GROUND + 1, 4, 5, brown);
  }
  // sombra + mascota
  tmSpr.fillEllipse((int)tmX, TM_GROUND + 4, 24, 5, tft.color565(30, 90, 50));
  tmDrawAnim(tmAnim, tmFrame, (int)tmX, TM_GROUND);
  // partículas
  for (auto& p : tmP) {
    if (p.life <= 0) continue;
    int x = (int)p.x, y = (int)p.y;
    switch (p.type) {
      case 0: tmHeart(x - 7, y - 6, tft.color565(255, 90, 130)); break;
      case 1:
        tmSpr.fillCircle(x, y, 6, tft.color565(235, 50, 80));
        tmSpr.fillRect(x - 1, y - 9, 3, 4, tft.color565(70, 190, 80));
        break;
      case 2: tmSpr.drawCircle(x, y, 3 + (p.life / 120) % 4, tft.color565(220, 245, 255)); break;
      case 3:
        tmSpr.fillRect(x - 1, y - 4, 3, 9, tft.color565(255, 230, 90));
        tmSpr.fillRect(x - 4, y - 1, 9, 3, tft.color565(255, 230, 90));
        break;
      default:
        tmSpr.setTextDatum(MC_DATUM); tmSpr.setTextSize(2); tmSpr.setTextColor(TFT_WHITE);
        tmSpr.drawString("z", x, y);
    }
  }
  // HUD
  tmSpr.fillRect(0, 0, TM_W, 27, tft.color565(10, 14, 30));
  tmBar(4, "COMIDA", tmFull);
  tmBar(84, "ANIMO", tmJoy);
  tmBar(164, "ENERGIA", tmEne);
  tmBar(244, "LIMPIEZA", tmHyg);
  tmSpr.setTextDatum(TL_DATUM);
  tmSpr.setTextSize(1);
  tmSpr.setTextColor(TFT_WHITE);
  tmSpr.drawString("Nv " + String(tmLevel()), 4, TM_GROUND + 14);
  if (now < tmMsgUntil) {
    tmSpr.setTextDatum(TC_DATUM);
    tmSpr.setTextSize(2);
    tmSpr.setTextColor(TFT_BLACK);
    tmSpr.drawString(tmMsg, TM_W / 2 + 1, 36);
    tmSpr.setTextColor(TFT_WHITE);
    tmSpr.drawString(tmMsg, TM_W / 2, 35);
  }
  tmSpr.pushSprite(0, 0);
}

void tmReset() {
  tmLoad();
  tmSpr.setAttribute(PSRAM_ENABLE, 1);
  tmOk = tmSpr.createSprite(TM_W, TM_H) != nullptr;
  memset(tmP, 0, sizeof(tmP));
  tmTickAt = millis() + 60000;
  tmFrameAt = 0; tmActUntil = 0; tmMsgUntil = 0; tmFrame = 0; tmAnim = SPR_IDLE_I; tmSaveCnt = 0;
  tmX = tmTarget = 160; tmBeh = TB_IDLE; tmBehUntil = millis() + 2000; tmLastMs = millis(); tmDrawAt = 0; tmZAt = 0;
  tmSync = true;
}

void tmEnd() {
  tmSave();
  if (tmOk) tmSpr.deleteSprite();
  tmOk = false;
}

void tmDo(int k) {
  if (k < 9 || k > 13) return;
  float cx = tmX, top = TM_GROUND - 28 * TM_SC;
  if (k == 11) {
    tmSleep = !tmSleep;
    tmSay(tmSleep ? "Buenas noches" : "Buen dia");
  } else if (tmSleep) {
    tmSay("Zzz...");
    return;
  } else if (k == 9) {
    if (tmFull >= 100) { tmSay("Lleno"); return; }
    tmFull = tmAdd(tmFull, 25); tmAct(1600); tmSay("Nyam!");
    tmSpawn(1, cx, 30, 0, 110, 800);
    tmSpawn(0, cx, top, 0, -30, 1000);
  } else if (k == 10) {
    if (tmEne < 15) { tmSay("Cansado"); return; }
    tmJoy = tmAdd(tmJoy, 25); tmEne = tmAdd(tmEne, -10); tmFull = tmAdd(tmFull, -5); tmAct(2200); tmSay("Yupi!");
    for (int i = 0; i < 6; i++) tmSpawn(3, cx + random(-40, 40), top + random(0, 40), random(-30, 30), -random(40, 90), 900);
  } else if (k == 12) {
    tmPoops = 0; tmHyg = 100; tmAct(1600); tmSay("Limpio");
    for (int i = 0; i < 10; i++) tmSpawn(2, cx + random(-35, 35), TM_GROUND - random(0, 60), random(-10, 10), -random(25, 55), 1000);
  } else {
    tmJoy = tmAdd(tmJoy, 5); tmAct(1200); tmSay("<3");
    for (int i = 0; i < 3; i++) tmSpawn(0, cx + random(-30, 30), top + 20, random(-15, 15), -random(35, 60), 1100);
  }
  tmSync = true;
  tmSave();
}

void tmTick() {
  int k;
  while ((k = popKey())) tmDo(k);
  uint32_t now = millis();
  uint32_t dt = min<uint32_t>(100, now - tmLastMs);
  tmLastMs = now;
  if (now >= tmTickAt) { tmTickAt += 60000; tmStep(); }
  if (tmSync) { tmSync = false; tmReport(); }
  if (!tmOk) return;

  bool act = now < tmActUntil;
  bool sad = tmLowest() < 25;
  // comportamiento: caminar, girar o quedarse quieto
  if (tmSleep || act || sad) {
    if (tmBeh != TB_IDLE) tmBeh = TB_IDLE;
  } else if (tmBeh == TB_WALK) {
    float step = 38.0f * dt / 1000.0f;
    if (fabsf(tmTarget - tmX) <= step) { tmX = tmTarget; tmBeh = TB_IDLE; tmBehUntil = now + random(2000, 5000); }
    else tmX += tmDir * step;
  } else if (now >= tmBehUntil) {
    int r = random(100);
    if (r < 45) {
      tmTarget = random(50, 270);
      if (fabsf(tmTarget - tmX) < 25) tmTarget = tmX < 160 ? tmX + 60 : tmX - 60;
      tmDir = tmTarget > tmX ? 1 : -1;
      tmBeh = TB_WALK;
    } else if (r < 65) {
      tmBeh = TB_FLAIR; tmBehUntil = now + 1300;
    } else {
      tmBehUntil = now + random(2000, 5000);
    }
  } else if (tmBeh == TB_FLAIR && now >= tmBehUntil) {
    tmBeh = TB_IDLE; tmBehUntil = now + random(2000, 5000);
  }

  uint8_t want = act || tmBeh == TB_FLAIR ? SPR_TWIRL_I
               : tmSleep ? SPR_SLEEP_I
               : sad ? SPR_HURT_I
               : tmBeh == TB_WALK ? (tmDir > 0 ? SPR_WALKR_I : SPR_WALKL_I)
               : SPR_IDLE_I;
  if (want != tmAnim) { tmAnim = want; tmFrame = 0; tmFrameAt = 0; }
  if (now >= tmFrameAt) {
    const SprAnim& a = SPR[tmAnim];
    tmFrame = (tmFrame + 1) % a.n;
    tmFrameAt = now + max<uint32_t>(70, a.dur[tmFrame] * 23);
  }
  // zzz al dormir
  if (tmSleep && now >= tmZAt) { tmZAt = now + 1400; tmSpawn(4, tmX + 20, TM_GROUND - 55, 14, -22, 1800); }
  // partículas
  for (auto& p : tmP) {
    if (p.life <= 0) continue;
    p.x += p.vx * dt / 1000.0f;
    p.y += p.vy * dt / 1000.0f;
    p.life -= dt;
    if (p.type == 1 && p.y > TM_GROUND - 70) p.life = 0;  // la baya llega a la boca
  }
  if (now < tmDrawAt) return;
  tmDrawAt = now + (tmSleep ? 60 : 40);
  tmDrawScene();
}

void gameProcess() {
  if (imgBlit) {
    imgBlit = false;
    if (imgBuf) pushImg();
  }
  if (gameReq) {
    int r = gameReq;
    gameReq = 0;
    if (r >= 1 && r <= 10) {
      if (gameId == 9 && r != 9) doomEnd();
      if (gameId == 10 && r != 10) tmEnd();
      gameId = r;
      bool sameFx = (r == 8 && st.mode == MODE_GAME && fxStarted == fxId);
      if (st.mode != MODE_GAME) prevSt = st;
      gifStop();
      portENTER_CRITICAL(&mux);
      st.mode = MODE_GAME;
      portEXIT_CRITICAL(&mux);
      while (popKey()) {}
      if (r == 1) snReset(); else if (r == 2) pgReset(); else if (r == 3) dnReset(); else if (r == 4) fbReset(); else if (r == 5) drawReset(); else if (r == 6) pairDraw(true); else if (r == 7) drawReset(); else if (r == 9) doomBegin(); else if (r == 10) tmReset(); else if (!sameFx) { fxStart(); fxStarted = fxId; }
      if (r == 8 && !fxNoSave) saveFx(true);
      if (r != 8) fxStarted = -1;
    } else if (r == -1 && st.mode == MODE_GAME) {
      if (gameId == 9) doomEnd();
      if (gameId == 10) tmEnd();
      if (gameId == 8) { saveFx(false); fxStarted = -1; }
      portENTER_CRITICAL(&mux);
      st = prevSt;
      dirty = true;
      portEXIT_CRITICAL(&mux);
      if (st.mode == MODE_GIF && !gifStart()) st.mode = MODE_TEXT;
    }
  }
  if (st.mode == MODE_GAME) {
    if (gameId == 1) snTick(); else if (gameId == 2) pgTick(); else if (gameId == 3) dnTick(); else if (gameId == 4) fbTick(); else if (gameId == 5 || gameId == 7) drawTick(); else if (gameId == 8) fxTick(); else if (gameId == 9) doomTick(); else if (gameId == 10) tmTick(); else pairTick();
  }
}

// ---------- comandos ----------

void applyCommand(const char* json) {
  noSave = false;
  JsonDocument doc;
  if (deserializeJson(doc, json)) return;
  const char* c = doc["c"] | "";

  if (!strcmp(c, "text")) {
    String t = toAscii(doc["t"] | "");  // asigna heap: fuera de la sección crítica
    uint16_t fg = parseColor(doc["fg"] | "#FFFFFF", TFT_WHITE);
    uint16_t bg = parseColor(doc["bg"] | "#000000", TFT_BLACK);
    uint8_t size = constrain((int)(doc["size"] | 3), 1, 8);
    const char* e = doc["e"] | "";
    uint8_t tfx = 0;
    if (!strcmp(e, "rainbow")) tfx = 1;
    else if (!strcmp(e, "blink")) tfx = 2;
    else if (!strcmp(e, "scroll")) tfx = 3;
    else if (!strcmp(e, "wave")) tfx = 4;
    portENTER_CRITICAL(&mux);
    st.mode = MODE_TEXT;
    st.text = t;
    st.fg = fg; st.bg = bg; st.size = size; st.tfx = tfx;
    dirty = true;
    portEXIT_CRITICAL(&mux);
    return;
  }
  if (!strcmp(c, "img_show")) {
    DBG("img_show: chunks=%u bytes=%u bad=%u (esperado %u)\n", rxChunks, rxBytes, rxBad, IMG_BYTES);
    rxChunks = rxBytes = rxBad = 0;
  }

  portENTER_CRITICAL(&mux);
  if (false) {
  } else if (!strcmp(c, "color")) {
    st.mode = MODE_COLOR;
    st.bg = parseColor(doc["bg"] | "#000000", TFT_BLACK);
  } else if (!strcmp(c, "anim")) {
    st.mode = MODE_ANIM;  // por ahora solo "rainbow"
    st.speed = constrain((int)(doc["speed"] | 5), 1, 10);
  } else if (!strcmp(c, "fx")) {
    const char* n = doc["n"] | "";
    static const char* names[] = {
        "", "rainbow", "breathing", "plasma", "tunnel", "ripples", "spectrum", "fire", "stars", "matrix",
        "lava", "aurora", "pulse", "radar", "kaleido", "worms", "storm", "tide", "kawaii",
    };
    for (int i = 1; i < 19; i++) if (!strcmp(n, names[i])) fxId = i;
    fxSpeed = constrain((int)(doc["s"] | 5), 1, 10);
    const char* col = doc["col"] | (const char*)nullptr;
    fxHasCol = col != nullptr;
    if (col) fxCol = parseColor(col, 0xFFFF);
    fxNoSave = doc["p"] | false;
    gameReq = 8;
  } else if (!strcmp(c, "img_blit")) {
    imgBlit = true;
  } else if (!strcmp(c, "sleep")) {
    sleepReq = true;
  } else if (!strcmp(c, "pair")) {
    pairReq = true;
  } else if (!strcmp(c, "forget")) {
    forgetReq = true;
  } else if (!strcmp(c, "game")) {
    const char* n = doc["n"] | "";
    gameReq = !strcmp(n, "snake") ? 1 : !strcmp(n, "pong") ? 2 : !strcmp(n, "dino") ? 3 : !strcmp(n, "flappy") ? 4 : !strcmp(n, "draw") ? 5 : !strcmp(n, "player") ? 7 : !strcmp(n, "doom") ? 9 : !strcmp(n, "tama") ? 10 : (!strcmp(n, "off") ? -1 : 0);
  } else if (!strcmp(c, "img_show")) {
    st.mode = MODE_IMAGE;
    saveImgFlag = true;
  } else if (!strcmp(c, "bright")) {
    st.bright = constrain((int)(doc["v"] | 200), 0, 255);
    noSave = doc["p"] | false;
  }
  bool isBright = !strcmp(c, "bright");
  if (!isBright) dirty = true;
  portEXIT_CRITICAL(&mux);
  if (isBright) setBrightness(st.bright);  // sin redibujar: no parpadea
}

// ---------- BLE ----------

void cmdPush(const char* v, size_t n) {
  if (n >= CQ_LEN) return;
  portENTER_CRITICAL(&mux);
  if (((cqH + 1) % CQ_N) == cqT) cqT = (cqT + 1) % CQ_N;  // llena: descarta el más viejo
  memcpy(cmdQ[cqH], v, n);
  cmdQ[cqH][n] = 0;
  cqH = (cqH + 1) % CQ_N;
  portEXIT_CRITICAL(&mux);  // se procesa en loop(), no en la tarea BLE
}

class CmdCallbacks : public NimBLECharacteristicCallbacks {
  void onWrite(NimBLECharacteristic* c) override {
    std::string v = c->getValue();
    cmdPush(v.data(), v.size());
  }
};

// Chunk de imagen: [offset u32 LE][datos]. Se copia directo al buffer.
void imgChunk(const uint8_t* d, size_t n) {
  if (!imgBuf || n <= 4) { rxBad++; return; }
  uint32_t off;
  memcpy(&off, d, 4);
  size_t len = n - 4;
  if (off > IMG_BYTES || len > IMG_BYTES - off) { rxBad++; return; }
  rxChunks++;
  rxBytes += len;
  memcpy(imgBuf + off, d + 4, len);
}

class ImgCallbacks : public NimBLECharacteristicCallbacks {
  void onWrite(NimBLECharacteristic* c) override {
    std::string v = c->getValue();
    imgChunk((const uint8_t*)v.data(), v.size());
  }
};

// Paquetes GIF: 01 BEGIN [count u16][delay u16 * count] | 02 DATA [off u16][bytes]
//               03 FRAME_END [idx u16] (0xFFFF = paleta) | 04 PLAY
void gifPacket(const uint8_t* d, size_t n) {
  if (!n) return;
  switch (d[0]) {
    case 1:
      if (n >= 3) {
        uint16_t c = d[1] | (d[2] << 8);
        if (c == 0 || c > GIF_MAX || n < (size_t)(3 + 2 * c)) return;
        gCount = c;
        memcpy(gDelays, d + 3, 2 * c);
        gBeginFlag = true;
      }
      break;
    case 2:
      if (n > 3 && gifStage) {
        uint16_t off = d[1] | (d[2] << 8);
        size_t len = n - 3;
        if (off + len <= GF_BYTES) memcpy(gifStage + off, d + 3, len);
      }
      break;
    case 3:
      if (n >= 3) gFrameEnd = d[1] | (d[2] << 8);
      break;
    case 4:
      gPlayFlag = true;
      break;
  }
}

class GifCallbacks : public NimBLECharacteristicCallbacks {
  void onWrite(NimBLECharacteristic* c) override {
    std::string v = c->getValue();
    gifPacket((const uint8_t*)v.data(), v.size());
  }
};

class InputCallbacks : public NimBLECharacteristicCallbacks {
  void onWrite(NimBLECharacteristic* c) override {
    std::string v = c->getValue();
    for (char ch : v) pushKey((uint8_t)ch);
  }
};

class DrawCallbacks : public NimBLECharacteristicCallbacks {
  void onWrite(NimBLECharacteristic* c) override {
    std::string v = c->getValue();
    dqPush((const uint8_t*)v.data(), v.size());
  }
};

class ServerCallbacks : public NimBLEServerCallbacks {
  void onConnect(NimBLEServer*, ble_gap_conn_desc* desc) override {
    linkUp = true;
    linkAuthed = false;
    linkHandle = desc->conn_handle;
    linkAt = millis();
  }
  void onDisconnect(NimBLEServer*) override {
    linkUp = false;
    linkAuthed = false;
    if (!pairingOpen) hidePasskey();
    NimBLEDevice::startAdvertising();
  }
  void onAuthenticationComplete(ble_gap_conn_desc* desc) override {
    if (desc->sec_state.encrypted) {
      linkAuthed = true;
      if (pairingOpen && desc->sec_state.bonded) pairingDone = true;
    }
  }
};

void setupBle() {
  NimBLEDevice::init("Hebilla");
  NimBLEDevice::setMTU(247);
  NimBLEDevice::setSecurityAuth(true, true, true);          // bonding + MITM + LE Secure Connections
  NimBLEDevice::setSecurityIOCap(BLE_HS_IO_DISPLAY_ONLY);   // el código se muestra en la pantalla
  hidePasskey();
  NimBLEServer* server = NimBLEDevice::createServer();
  server->setCallbacks(new ServerCallbacks());
  NimBLEService* svc = server->createService(SERVICE_UUID);

  NimBLECharacteristic* cmd = svc->createCharacteristic(
      CMD_UUID, NIMBLE_PROPERTY::WRITE | NIMBLE_PROPERTY::WRITE_NR | NIMBLE_PROPERTY::WRITE_AUTHEN);
  cmd->setCallbacks(new CmdCallbacks());

  NimBLECharacteristic* img = svc->createCharacteristic(
      IMG_UUID, NIMBLE_PROPERTY::WRITE_NR | NIMBLE_PROPERTY::WRITE | NIMBLE_PROPERTY::WRITE_AUTHEN);
  img->setCallbacks(new ImgCallbacks());

  NimBLECharacteristic* inp = svc->createCharacteristic(
      INPUT_UUID, NIMBLE_PROPERTY::WRITE_NR | NIMBLE_PROPERTY::WRITE | NIMBLE_PROPERTY::WRITE_AUTHEN);
  inp->setCallbacks(new InputCallbacks());

  NimBLECharacteristic* drw = svc->createCharacteristic(
      DRAW_UUID, NIMBLE_PROPERTY::WRITE_NR | NIMBLE_PROPERTY::WRITE | NIMBLE_PROPERTY::WRITE_AUTHEN);
  drw->setCallbacks(new DrawCallbacks());

  NimBLECharacteristic* gif = svc->createCharacteristic(
      GIF_UUID, NIMBLE_PROPERTY::WRITE_NR | NIMBLE_PROPERTY::WRITE | NIMBLE_PROPERTY::WRITE_AUTHEN);
  gif->setCallbacks(new GifCallbacks());

  NimBLECharacteristic* doom = svc->createCharacteristic(
      DOOM_UUID, NIMBLE_PROPERTY::NOTIFY | NIMBLE_PROPERTY::READ_AUTHEN);
  doomSetLink(doom);

  stateChar = svc->createCharacteristic(
      STATE_UUID, NIMBLE_PROPERTY::READ | NIMBLE_PROPERTY::READ_AUTHEN | NIMBLE_PROPERTY::NOTIFY);
  batPct = batteryPercent(batteryMilliVolts());
  String init = "{\"ok\":1,\"b\":" + String(st.bright) + ",\"bat\":" + String(batPct) + "}";
  stateChar->setValue((const uint8_t*)init.c_str(), init.length());

  svc->start();
  NimBLEAdvertising* adv = NimBLEDevice::getAdvertising();
  adv->addServiceUUID(SERVICE_UUID);
  adv->setScanResponse(true);
  adv->start();
}

// ---------- arduino ----------

void setup() {
  BM("setup_enter");
  Serial.begin(115200);
  BM("serial");
  // Tras despertar con KEY (ext0) los holds de deep sleep siguen activos y bloquean los GPIO.
  gpio_deep_sleep_hold_dis();
  gpio_hold_dis((gpio_num_t)PIN_BL);
  gpio_hold_dis((gpio_num_t)PIN_POWER_ON);
  rtc_gpio_deinit(GPIO_NUM_14);
  pinMode(PIN_POWER_ON, OUTPUT);
  digitalWrite(PIN_POWER_ON, HIGH);

  BM("gpio");
  tft.init();
  tft.setRotation(1);  // horizontal 320x170, USB a la derecha
  ledcSetup(0, 5000, 8);
  ledcAttachPin(PIN_BL, 0);
  BM("tft_init");

  imgBuf = (uint8_t*)heap_caps_malloc(IMG_BYTES, MALLOC_CAP_SPIRAM);
  if (!imgBuf) imgBuf = (uint8_t*)malloc(IMG_BYTES);
  if (imgBuf) memset(imgBuf, 0, IMG_BYTES);

  gifStage = (uint8_t*)malloc(GF_BYTES);
  BM("alloc");
  LittleFS.begin(true);
  BM("littlefs");

  loadState();
  BM("loadState");
  loadFx();
  BM("loadFx");

  pinMode(0, INPUT_PULLUP);   // BOOT
  pinMode(14, INPUT_PULLUP);  // KEY

  render();  // primero la pantalla: el init de BLE (~45 ms) ya no retrasa el primer cuadro
  BM("first_render");
  setupBle();
  BM("ble");
  if (NimBLEDevice::getNumBonds() == 0) openPairing(180000);  // primer uso
}

void publishBattery(bool force) {
  int pct = batteryPercent(batteryMilliVolts());
  if (!force && batPct >= 0 && abs(pct - batPct) < 2) return;
  batPct = pct;
  if (!stateChar || !linkAuthed) return;
  char buf[24];
  int n = snprintf(buf, sizeof(buf), "{\"bat\":%d}", pct);
  stateChar->setValue((const uint8_t*)buf, n);
  stateChar->notify();
}

#ifdef HEBILLA_BENCH
#include "bench.h"
#endif

void loop() {
#ifdef HEBILLA_BENCH
  benchSerial();
#endif
  // BOOT 2 s = abrir emparejamiento · KEY 5 s = olvidar todos los celus
  static uint32_t b1At = 0, b2At = 0;
  static bool b2Fired = false;
  if (!digitalRead(0)) {
    if (!b1At) b1At = millis();
    else if (millis() - b1At > 2000 && !pairingOpen) openPairing(60000);
  } else b1At = 0;
  if (!digitalRead(14)) {
    if (!b2At) b2At = millis();
    else if (!b2Fired && millis() - b2At > 5000) { b2Fired = true; forgetAll(); }
  } else { b2At = 0; b2Fired = false; }

  if (sleepReq) { sleepReq = false; goToSleep(); }
  if (pairReq) { pairReq = false; if (!pairingOpen) openPairing(60000); }
  if (forgetReq) { forgetReq = false; forgetAll(); }
  // Una conexión que no se autentica en 8 s se corta (fuera del emparejamiento).
  if (linkUp && !linkAuthed && !pairingOpen && millis() - linkAt > 8000) {
    NimBLEDevice::getServer()->disconnect(linkHandle);
    linkUp = false;
  }

  while (cqT != cqH) {
    static char cur[CQ_LEN];
    portENTER_CRITICAL(&mux);
    memcpy(cur, cmdQ[cqT], CQ_LEN);
    cqT = (cqT + 1) % CQ_N;
    portEXIT_CRITICAL(&mux);
    applyCommand(cur);
    if (!noSave) saveState();
  }
  gifProcess();
  gameProcess();
  if (dirty) render();
  if (saveImgFlag) {
    saveImgFlag = false;
    saveImage();
  }
  animTick();
  textFxTick();
  gifTick();

  // La app se suscribe justo después de autenticarse: el primer aviso espera 1,5 s.
  static bool wasAuthed = false, batForce = false;
  static uint32_t nextBat = 0;
  if (!linkAuthed) wasAuthed = false;
  else if (!wasAuthed) {
    wasAuthed = true;
    batForce = true;
    nextBat = millis() + 1500;
  }
  if (linkAuthed && (int32_t)(millis() - nextBat) >= 0) {
    publishBattery(batForce);
    batForce = false;
    nextBat = millis() + 30000;
  }

  delay(1);
}
