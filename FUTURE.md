# Later: standalone tuner (ESP32 + small screen, no computer)

- Start from esp32/miniz_reader/miniz_reader.ino (read-only, builds; never uploaded or tried on a car).
- Spare parts in inventory: ESP32 WROOM-32D, 0.96"/1.3" I2C OLEDs, encoder, buttons.
- Needs first: each data byte mapped to its setting (see app/PROTOCOL.md), then backup before any write.
