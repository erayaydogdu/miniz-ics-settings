# Mini-Z Settings

A small Mac app that reads and changes the ICS settings of Kyosho Mini-Z cars through an ordinary FT232RL USB serial adapter.

| Car | Read | Write |
|---|---|---|
| MR-03 VE | Works on a real car | Works on a real car (one small write so far) |
| MA-030 EVO2 | Works on a real car | Works on a real car (one small write so far) |
| MR-04 EVO2 | Works on a real car | Works on a real car (small test write) |

Not made or approved by Kyosho. Writing with an adapter not made by Kyosho could damage the car's board. Use at your own risk.

## Wiring (MR-03 VE, 4-pin ICS plug)
Set the adapter to 3.3 V.

- Adapter RXD to plug pin 2 (signal)
- Adapter TXD through a 1k resistor to the same pin 2
- Adapter GND to plug pin 4
- Leave VCC, DTR and CTS unconnected

The MA-030 EVO2 was read with the same adapter. The app detects which EVO2 model is connected.

## Use
1. Plug the cable into the car, then hold the car's pairing button while switching it on. This is the same for every model.
2. Press **Read car**. The app recognises the car type.
3. Name the car once. Next time, confirm the car the app suggests. Save setups under it with **Save setup…**.
4. Change settings, or pick a saved setup and press **Use on connected car…**. Then press **Write to car…** and confirm.

**Factory settings…** fills in Kyosho's defaults for you to check before writing. EVO2 reverse timing is left alone, because its value depends on the radio.

Each setting has a short tip on hover and an info button. The graphs show the direction of each effect, not measured values.

Cars and setups are plain files in `~/Library/Application Support/Mini-Z Settings/Garage`, one folder per car.

Before writing, the app reads the car again and saves a backup. Afterwards it reads the car back to check. Only named settings are changed, never calibration or unknown bytes.

## Build
Needs macOS 14 or later and Xcode's Swift tools. This runs the tests on a simulated car, then builds `app/Mini-Z Settings.app`:

```bash
app/mac/build.sh
```

## Folders
- `app/mac`: the Mac app and its tests
- `app/PROTOCOL.md`: message formats and what each byte means
- `app/probe.py`: read-only command-line reader
- `backups`: MR-03 VE and MA-030 EVO2 settings backups, also used by the tests
- `esp32/miniz_reader`: early read-only ESP32 version, never tried on hardware; its EVO2 reading is out of date
- `scripts`: helpers used to study the original programs
