# Later: standalone tuner (ESP32 + small screen, no computer)

- Start from `esp32/miniz_reader/miniz_reader.ino` (read-only, builds; never uploaded or tried on a car).
- Needs a small screen, buttons or an encoder, and a backup before any write.
- What each byte means is in `app/PROTOCOL.md` and `app/mac/Core.swift`.
