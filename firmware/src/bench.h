// Solo se compila con -e bench (ver tools/bench.py). Incluido desde main.cpp: usa sus globales.
#pragma once
// Solo para medir: comandos por serial (P marcas de arranque, R reinicio, I/G siembra imagen/GIF, M mide).
static void benchRun() {
  auto us = []() { return (uint32_t)esp_timer_get_time(); };
  uint32_t t;
  t = us(); int mv = batteryMilliVolts(); Serial.printf("B battery_read_us=%u (%d mV)\n", us() - t, mv);
  t = us(); saveState(); Serial.printf("B saveState_us=%u\n", us() - t);
  t = us();
  applyCommand("{\"c\":\"text\",\"t\":\"Hola Hebilla\",\"fg\":\"#FFFFFF\",\"bg\":\"#000000\",\"size\":3}");
  Serial.printf("B applyCommand_text_us=%u\n", us() - t);
  t = us(); render(); Serial.printf("B render_text_us=%u\n", us() - t);
  if (imgBuf) {
    st.mode = MODE_IMAGE;
    t = us(); render(); Serial.printf("B render_image_us=%u\n", us() - t);
  }
  File f = LittleFS.open("/anim.bin", "r");
  if (f) {
    f.close();
    t = us(); bool ok = gifStart(); Serial.printf("B gifStart_us=%u ok=%d count=%u\n", us() - t, ok, pCount);
    if (ok) {
      uint32_t tot = 0, mx = 0;
      for (int i = 0; i < 20; i++) {
        pNext = 0;
        t = us(); gifTick(); uint32_t d = us() - t; tot += d; if (d > mx) mx = d;
      }
      Serial.printf("B gifTick_avg_us=%u max=%u\n", tot / 20, mx);
    }
    gifStop();
  }
  static const int ids[] = {1, 3, 4, 7, 12, 18};
  for (int id : ids) {
    fxId = id; gameReq = 8; st.mode = MODE_TEXT; fxStarted = -1;
    t = us(); gameProcess(); uint32_t open = us() - t;
    uint32_t tot = 0, mx = 0;
    for (int i = 0; i < 20; i++) {
      fxNext = 0; t = us(); fxTick(); uint32_t d = us() - t; tot += d; if (d > mx) mx = d;
    }
    Serial.printf("B fx%d open_us=%u tick_avg_us=%u max=%u\n", id, open, tot / 20, mx);
    gameReq = -1; gameProcess();
  }
  for (int g = 1; g <= 7; g++) {
    st.mode = MODE_TEXT; gameReq = g;
    t = us(); gameProcess(); Serial.printf("B game%d open_us=%u\n", g, us() - t);
    gameReq = -1; gameProcess();
  }
  Serial.println("B done");
  dirty = true;
}

static void benchSerial() {
  while (Serial.available()) {
    char c = Serial.read();
    if (c == 'P') {
      for (int i = 0; i < bmC; i++) Serial.printf("B %-14s %8u us  (+%u)\n", bmN[i], bmT[i], i ? bmT[i] - bmT[i - 1] : 0);
      Serial.printf("B heap=%u maxblk=%u psram=%u\n", ESP.getFreeHeap(), ESP.getMaxAllocHeap(), ESP.getFreePsram());
      Serial.println("B end");
    } else if (c == 'R') {
      ESP.restart();
    } else if (c == 'I') {
      uint16_t* pal = (uint16_t*)imgBuf;
      for (int i = 0; i < 256; i++) pal[i] = (i >> 3) << 11 | (i >> 2) << 5 | (255 - i) >> 3;
      for (int y = 0; y < IMG_H; y++) for (int x = 0; x < IMG_W; x++) imgBuf[PAL_BYTES + y * IMG_W + x] = (x + y) & 255;
      uint32_t t = esp_timer_get_time(); saveImage();
      Serial.printf("B saveImage_us=%u\n", (uint32_t)esp_timer_get_time() - t);
      st.mode = MODE_IMAGE; saveState(); Serial.println("B seeded image");
    } else if (c == 'G') {
      uint16_t n = 40; uint16_t d[40];
      for (int i = 0; i < n; i++) d[i] = 100;
      LittleFS.remove("/anim.bin");
      File w = LittleFS.open("/anim.bin", "w");
      w.write((uint8_t*)&n, 2); w.write((uint8_t*)d, n * 2);
      uint16_t pal[256];
      for (int i = 0; i < 256; i++) pal[i] = (i >> 3) << 11 | (i >> 2) << 5 | (255 - i) >> 3;
      w.write((uint8_t*)pal, PAL_BYTES);
      for (int i = 0; i < n; i++) {
        for (int k = 0; k < GF_W * GF_H; k++) gifStage[k] = (k % GF_W + i * 4 + k / GF_W) & 255;
        w.write(gifStage, GF_BYTES);
      }
      w.close();
      gifStart(); saveState(); Serial.println("B seeded gif");
    } else if (c == 'U') {  // 'U' tipo(g/i/c) len(u16 LE) datos: inyecta un paquete como si llegara por BLE
      uint8_t h[3];
      Serial.readBytes(h, 3);
      static uint8_t pk[513];
      uint16_t n = h[1] | (h[2] << 8);
      if (n > sizeof(pk) - 1) n = sizeof(pk) - 1;
      Serial.readBytes(pk, n);
      if (h[0] == 'g') gifPacket(pk, n);
      else if (h[0] == 'i') imgChunk(pk, n);
      else if (h[0] == 'k') { for (int i = 0; i < n; i++) pushKey(pk[i]); }
      else if (h[0] == 'c') { pk[n] = 0; cmdPush((const char*)pk, n); }
      Serial.println("B k");  // el serial USB solo guarda 256 B: el cliente espera esto antes del siguiente paquete
    } else if (c == 'S') {  // sumas para comparar con lo que se mandó
      uint32_t a = 0, b = 0;
      for (int i = 0; i < IMG_BYTES; i++) a += imgBuf[i] * (i % 251 + 1);
      File f = LittleFS.open("/img.bin", "r");
      size_t fs = f ? f.size() : 0;
      if (f) { for (int i = 0; i < IMG_BYTES && f.available(); i++) b += f.read() * (i % 251 + 1); f.close(); }
      File wad = LittleFS.open("/doom1.wad", "r");
      Serial.printf("B wad_size=%u fs_free=%u\n", wad ? (unsigned)wad.size() : 0u, (unsigned)(LittleFS.totalBytes() - LittleFS.usedBytes()));
      if (wad) wad.close();
      File g = LittleFS.open("/anim.bin", "r");
      Serial.printf("B status img_ram=%u img_file=%u img_file_size=%u anim_size=%u mode=%d gif_count=%u\n", a, b, (unsigned)fs, g ? (unsigned)g.size() : 0u, (int)st.mode, pCount);
      if (g) g.close();
    } else if (c == 'M') {
      benchRun();
    }
  }
}
