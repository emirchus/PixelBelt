#include "doom_belt.h"

#include <LittleFS.h>
#include <NimBLEDevice.h>
#include <TFT_eSPI.h>
#include <esp_heap_caps.h>
#include <esp_timer.h>
#include <string.h>

#include <DoomGlue.h>
#include <DoomSound.h>
#include <doomgeneric.h>
#include <doomgeneric_fs.h>
#include <palette_esp32.h>

extern TFT_eSPI tft;
extern volatile bool linkUp;
extern volatile uint16_t linkHandle;
int popKey();

// El celu repite la tecla cada 40 ms mientras está apretada. Si pasa este
// tiempo sin repetir, se suelta. shortcut: no hay evento de soltar en el
// protocolo, hace falta uno si el BLE se atrasa más de esto.
static const uint32_t kHoldMs = 160;
static const int kBarY = 168;  // en 320×200 la barra ocupa las últimas 32 filas
static const int kBarBytes = 320 * 32;

class BeltDisplay : public IDoomDisplay {
 public:
  bool begin() override { return true; }
  void beginFrame() override {}
  void writeRow(int x, int y, const uint16_t* rgb565, int count) override {
    // Las dos filas de abajo ya son la barra: en la hebilla van en negro.
    static uint16_t black[320];
    const uint16_t* src = y >= kBarY ? black : rgb565;
    tft.setSwapBytes(true);
    tft.pushImage(x, y, count, 1, src);
    tft.setSwapBytes(false);
  }
  void endFrame() override {}
  int width() const override { return 320; }
  int height() const override { return 170; }
};

class BeltInput : public IDoomInput {
 public:
  void begin() override {
    for (int i = 0; i < 9; i++) {
      lastMs[i] = 0;
      held[i] = edgeDown[i] = edgeUp[i] = false;
    }
  }

  void update() override {
    int k;
    uint32_t now = millis();
    while ((k = popKey())) {
      if (k >= 1 && k <= 8) lastMs[k] = now;
    }
    for (int i = 1; i <= 8; i++) {
      bool down = lastMs[i] != 0 && now - lastMs[i] < kHoldMs;
      edgeDown[i] = down && !held[i];
      edgeUp[i] = !down && held[i];
      held[i] = down;
    }
  }

  bool down(DoomButton b) override { return held[idx(b)]; }
  bool pressed(DoomButton b) override { return edgeDown[idx(b)]; }
  bool released(DoomButton b) override { return edgeUp[idx(b)]; }

 private:
  static int idx(DoomButton b) { return (int)b + 1; }  // Up..Select = 0..7
  uint32_t lastMs[9] = {};
  bool held[9] = {};
  bool edgeDown[9] = {};
  bool edgeUp[9] = {};
};

// PCM mono 11025 Hz, 8 bits sin signo (128 = silencio). El mezclador entrega
// int16; si el bloque es silencio no se manda.
class BeltPcm : public IDoomPCMOutput {
 public:
  bool begin(uint32_t rate) override {
    pcmR = pcmW = 0;
    rateHz = rate;
    nextUs = 0;
    return true;
  }
  void write(const int16_t* samples, size_t count) override {
    // El mezclador no se frena solo: espera que write() bloquee al ritmo del audio. Sin esto
    // acapara la CPU 0, el IDLE no corre y el watchdog reinicia la placa al abrir Doom.
    int64_t now = esp_timer_get_time();
    if (nextUs < now) nextUs = now;
    nextUs += (int64_t)count * 1000000 / rateHz;
    if (nextUs - now >= 1000) vTaskDelay(pdMS_TO_TICKS((nextUs - now) / 1000));
    int32_t peak = 0;
    for (size_t i = 0; i < count; i++) {
      int32_t a = samples[i] < 0 ? -samples[i] : samples[i];
      if (a > peak) peak = a;
    }
#ifdef HEBILLA_BENCH
    if (peak >= 400) Serial.printf("B pcm peak=%d n=%u link=%d\n", (int)peak, (unsigned)count, (int)linkUp);
#endif
    if (peak < 400) return;
    for (size_t i = 0; i < count; i++) {
      int v = samples[i] >> 8;
      if (v > 127) v = 127;
      else if (v < -128) v = -128;
      uint16_t n = (pcmW + 1) & 8191;
      if (n == pcmR) return;
      pcm[pcmW] = (uint8_t)(v + 128);
      pcmW = n;
    }
  }
  void end() override { pcmR = pcmW = 0; }

  uint32_t rateHz = 11025;
  int64_t nextUs = 0;
  uint8_t pcm[8192] = {};
  volatile uint16_t pcmR = 0, pcmW = 0;
};

static BeltDisplay display;
static BeltInput input;
static BeltPcm pcm;
static NimBLECharacteristic* doomCh = nullptr;
static bool live = false;

static uint8_t* lastBar = nullptr;
static uint8_t* rle = nullptr;
static size_t rleLen = 0, rleOff = 0;
static uint32_t nextHud = 0;
static bool sendPal = false;
static int palAt = 0;

static void say(const char* a, const char* b) {
  tft.fillScreen(TFT_BLACK);
  tft.setTextDatum(MC_DATUM);
  tft.setTextColor(TFT_WHITE, TFT_BLACK);
  tft.setTextSize(2);
  tft.drawString(a, 160, 70);
  tft.setTextColor(tft.color565(150, 150, 150), TFT_BLACK);
  tft.drawString(b, 160, 100);
}

static int room(int header) {
  if (!doomCh || doomCh->getSubscribedCount() == 0 || !linkUp) return 0;
  uint16_t mtu = NimBLEDevice::getServer()->getPeerMTU(linkHandle);
  int n = (int)mtu - 3 - header;
  if (n < 16) return 0;
  if (n > 220) n = 220;
  return n;
}

static void pumpLink() {
  uint8_t pkt[240];
  int budget = 10;
#ifdef HEBILLA_BENCH
  static uint32_t lastDbg = 0;
  if (millis() - lastDbg > 1500) {
    lastDbg = millis();
    Serial.printf("B pump sub=%d link=%d mtu=%d backlog=%d room=%d\n", doomCh ? (int)doomCh->getSubscribedCount() : -1, (int)linkUp,
                  linkUp ? (int)NimBLEDevice::getServer()->getPeerMTU(linkHandle) : -1, (int)((pcm.pcmW - pcm.pcmR) & 8191), room(1));
  }
#endif

  int n = room(1);
  while (budget > 0 && n > 0 && pcm.pcmR != pcm.pcmW) {
    pkt[0] = 0xA1;
    int k = 0;
    while (k < n && pcm.pcmR != pcm.pcmW) {
      pkt[1 + k] = pcm.pcm[pcm.pcmR];
      pcm.pcmR = (pcm.pcmR + 1) & 8191;
      k++;
    }
    doomCh->notify(pkt, k + 1);
    budget--;
  }

  while (sendPal && budget > 0 && (n = room(2)) > 0) {
    pkt[0] = 0xB1;
    pkt[1] = (uint8_t)palAt;
    int k = 0;
    while (k + 2 <= n && palAt < 256) {
      uint16_t c = DG_PaletteColor565((uint8_t)palAt);
      pkt[2 + k] = c & 0xFF;
      pkt[3 + k] = c >> 8;
      k += 2;
      palAt++;
    }
    doomCh->notify(pkt, 2 + k);
    budget--;
    if (palAt >= 256) {
      palAt = 0;
      sendPal = false;
    }
  }
  if (sendPal) return;

  n = room(5);
  while (budget > 0 && n > 0 && rleOff < rleLen) {
    pkt[0] = 0xB0;
    pkt[1] = rleOff & 0xFF;
    pkt[2] = (rleOff >> 8) & 0xFF;
    pkt[3] = rleLen & 0xFF;
    pkt[4] = (rleLen >> 8) & 0xFF;
    size_t k = rleLen - rleOff;
    if ((int)k > n) k = n;
    memcpy(pkt + 5, rle + rleOff, k);
    doomCh->notify(pkt, 5 + k);
    rleOff += k;
    budget--;
  }
}

static void hudCapture() {
  if (!lastBar || !rle || !DG_ScreenBuffer) return;
  if (rleOff < rleLen || sendPal) return;
  if ((int32_t)(millis() - nextHud) < 0) return;
  const uint8_t* src = DG_ScreenBuffer + kBarY * 320;
  if (!memcmp(src, lastBar, kBarBytes)) return;
  memcpy(lastBar, src, kBarBytes);
  size_t o = 0, i = 0;
  while (i < (size_t)kBarBytes) {
    uint8_t v = src[i];
    size_t j = i + 1;
    while (j < (size_t)kBarBytes && j - i < 255 && src[j] == v) j++;
    rle[o++] = (uint8_t)(j - i);
    rle[o++] = v;
    i = j;
  }
  rleLen = o;
  rleOff = 0;
  palAt = 0;
  sendPal = true;
  nextHud = millis() + 200;
}

void doomSetLink(NimBLECharacteristic* ch) { doomCh = ch; }

void doomBegin() {
  if (live) return;
  File f = LittleFS.open("/doom1.wad", "r");
  size_t sz = f ? f.size() : 0;
  if (f) f.close();
  if (sz < 1000000) {
    say("FALTA DOOM", "doom1.wad en la flash");
    return;
  }
  say("DOOM", "cargando...");
  if (!lastBar) lastBar = (uint8_t*)heap_caps_malloc(kBarBytes, MALLOC_CAP_SPIRAM);
  if (!rle) rle = (uint8_t*)heap_caps_malloc(kBarBytes * 2, MALLOC_CAP_SPIRAM);
  if (lastBar) memset(lastBar, 0xFF, kBarBytes);
  rleLen = rleOff = 0;
  sendPal = false;
  palAt = 0;
  nextHud = 0;
  DG_FS = &LittleFS;
  DG_Display = &display;
  DG_Input = &input;
  DG_PCM = &pcm;
  input.begin();
  DoomGlue_Begin("/doom1.wad");
  while (popKey()) {}
  live = true;
}

void doomTick() {
  if (!live) return;
  pumpLink();
  DoomGlue_Tick();
  hudCapture();
  pumpLink();
}

void doomEnd() {
  if (!live) return;
  DoomGlue_Shutdown();
  live = false;
  DG_Display = nullptr;
  DG_Input = nullptr;
  DG_PCM = nullptr;
  rleLen = rleOff = 0;
  sendPal = false;
  palAt = 0;
}

bool doomActive() { return live; }
