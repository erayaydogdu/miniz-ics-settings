// Read-only Mini-Z ICS reader for ESP32 WROOM-32D. It never sends a write command.
// Wiring: GPIO16 (RX2) to car signal; GPIO17 (TX2) through 1k to the same wire; GND to car GND.
// Join Wi-Fi "MiniZ-ICS", then open http://192.168.4.1
#include <WiFi.h>
#include <WebServer.h>

const char *WIFI_NAME = "MiniZ-ICS";
const char *WIFI_PASS = "change-me-1234";  // change before uploading (8+ characters)
const int RX_PIN = 16, TX_PIN = 17;

struct Read { const char *name; uint8_t cmd; int length; };  // length includes our echoed byte
const Read VE[]   = {{"steering", 0xC5, 18}, {"esc", 0xA5, 18}};
const Read EVO2[] = {{"info (C6)", 0xC6, 17}, {"version (C7)", 0xC7, 13},
                     {"main (C5)", 0xC5, 20}, {"extra (C6)", 0xC6, 17}};

WebServer server(80);

String exchange(const Read &r, bool isVe) {
  uint8_t buf[64];
  int n = 0;
  while (Serial2.available()) Serial2.read();
  Serial2.write(r.cmd);
  for (uint32_t start = millis(); millis() - start < 1000;) {
    if (Serial2.available()) {
      int b = Serial2.read();
      if (n < (int)sizeof(buf)) buf[n++] = b;
    } else if (n >= r.length) {
      delay(20);
      if (!Serial2.available()) break;
    }
    delay(1);
  }

  String out = String(r.name) + ": ";
  for (int i = 0; i < n; i++) {
    char hex[4];
    snprintf(hex, sizeof(hex), "%02x ", buf[i]);
    out += hex;
  }
  out += "\n  -> ";
  if (n == 0) out += "nothing, not even our own byte: check RX wire and resistor";
  else if (buf[0] != r.cmd) out += "first byte is not our echo: check wiring";
  else if (n == 1) out += "cable echo works, but the car did not answer";
  else if (n < r.length) out += "short reply";
  else if (isVe) {
    uint8_t sum = 0;
    for (int i = 1; i <= 16; i++) sum += buf[i];
    if (sum != buf[17]) out += "checksum wrong";
    else if (buf[1] != 0x5A) out += "checksum ok, but start marker is not 0x5A";
    else out += "OK";
  } else out += "got " + String(n) + " bytes";
  return out + "\n";
}

void page(const String &result) {
  server.send(200, "text/html",
    "<meta name=viewport content='width=device-width,initial-scale=1'>"
    "<h2>Mini-Z reader</h2>"
    "<p><a href=/ve><button>Read MR-03 VE</button></a> "
    "<a href=/evo2><button>Read EVO2</button></a></p>"
    "<pre style='white-space:pre-wrap'>" + result + "</pre>");
}

template <size_t N> void readAll(const Read (&list)[N], bool isVe) {
  String result;
  for (const Read &r : list) {
    result += exchange(r, isVe);
    delay(500);
  }
  Serial.println(result);
  page(result);
}

void setup() {
  Serial.begin(115200);
  Serial2.begin(9600, SERIAL_8N1, RX_PIN, TX_PIN);
  WiFi.softAP(WIFI_NAME, WIFI_PASS);
  server.on("/", [] { page(""); });
  server.on("/ve", [] { readAll(VE, true); });
  server.on("/evo2", [] { readAll(EVO2, false); });
  server.begin();
}

void loop() { server.handleClient(); }
