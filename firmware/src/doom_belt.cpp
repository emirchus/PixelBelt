#include "doom_belt.h"

#include <LittleFS.h>
#include <TFT_eSPI.h>

#include <DoomGlue.h>
#include <doomgeneric_fs.h>

extern TFT_eSPI tft;
int popKey();

// El celu repite la tecla cada 40 ms mientras está apretada. Si pasa este
// tiempo sin repetir, se suelta. shortcut: no hay evento de soltar en el
// protocolo, hace falta uno si el BLE se atrasa más de esto.
static const uint32_t kHoldMs = 160;

class BeltDisplay : public IDoomDisplay {
 public:
  bool begin() override { return true; }
  void beginFrame() override {}
  void writeRow(int x, int y, const uint16_t* rgb565, int count) override {
    tft.setSwapBytes(true);
    tft.pushImage(x, y, count, 1, rgb565);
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

static BeltDisplay display;
static BeltInput input;
static bool live = false;

static void say(const char* a, const char* b) {
  tft.fillScreen(TFT_BLACK);
  tft.setTextDatum(MC_DATUM);
  tft.setTextColor(TFT_WHITE, TFT_BLACK);
  tft.setTextSize(2);
  tft.drawString(a, 160, 70);
  tft.setTextColor(tft.color565(150, 150, 150), TFT_BLACK);
  tft.drawString(b, 160, 100);
}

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
  DG_FS = &LittleFS;
  DG_Display = &display;
  DG_Input = &input;
  input.begin();
  DoomGlue_Begin("/doom1.wad");
  while (popKey()) {}
  live = true;
}

void doomTick() {
  if (live) DoomGlue_Tick();
}

void doomEnd() {
  if (!live) return;
  DoomGlue_Shutdown();
  live = false;
  DG_Display = nullptr;
  DG_Input = nullptr;
}

bool doomActive() { return live; }
