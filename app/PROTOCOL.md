# Mini-Z ICS messages (read from the original programs; see Status below for what is tested)

Line: 9600 baud, 8N1 (.NET defaults; the programs set no other values). One signal wire, so every sent byte is echoed back first.

Settings mode: hold the car's pairing button while switching it on. Needed for every model (VE and EVO2), confirmed by the user on their cars. Otherwise only the echo comes back.

## MR-03 VE (MR-03VE Manager)
| Action | Send | Reply after echo |
|---|---|---|
| Read chassis type (Android app only) | E5 | 16 data + checksum |
| Read steering | C5 | 16 data + checksum |
| Read brushless ESC | A5 | 16 data + checksum |
| Write steering | D5 + 16 data + checksum | 06 |
| Write brushless ESC | B5 + 16 data + checksum | 06 |

Checksum = low byte of the sum of the 16 data bytes. Data byte 0 is 0x5A. About 500 ms between messages.

The Android app 'ICS SettingVE' 1.8 uses the same 9600 8N1 and the same commands. It accepts FTDI 0403:6001 (FT232R).

## MR-04 EVO2 and MA-030 EVO2 (Kyosho V11_3 / V11_2; checked against Android 'EVO2 ICS Reader' 1.7)
| Action | Send | Reply after echo |
|---|---|---|
| Read throttle | C6 | 15 data + check byte |
| Version / chassis (PC program only) | C7 | 15 data + check byte (reply byte 10 = version, 11 = chassis: 0 = MR-04 EVO2, 1 = MA-030 EVO2, counting the echo as 0) |
| Read steering | C5 | 19 data + check byte |
| Write steering | D5 + 19 data + check byte | 06 |
| Write throttle | D6 + 15 data + check byte | 06 |

Read check byte = inverted low byte of the sum of the data bytes. The write check byte uses the same rule (confirmed in Kyosho's program and the Android app).
The PC program stops at 20 bytes on C5; the Android app requires 21 (echo + 20).

To do: map each data byte to a setting before any write support.

## EVO2 app 1.7 vs 1.9
Message code is identical. One setting changed scale: throttle start punch (7th data byte of the D6 write). 1.7: value + 10. 1.9: value x 10 + 10. Use the 1.9 scale.

## MR-03 VE byte map (app code + one real read; data byte 0 = 0x5A)
Steering (C5): 1 gain (ff=Strong), 2 speed (ff=Fast), 3 punch (8), 4 dead band (03=Wide), 5 damping (02=Smooth), 6 drive frequency (ff), 14 steering gyro gain (180), 15 throttle gyro gain (60).
ESC (A5): 4 flag (00), 5 reverse timing (01="1"), 6 neutral brake (1e="1"), 7 battery save (82=Off), 9 motor time constant (1e="5"), 11 curve (00=Flat), 12 starting punch (12="5"), 13 max speed (0b=Over), 15 neutral range (0c=Wide).
Other bytes: keep exactly as read. Only the values shown are known so far.

All known values for each setting, VE and EVO2, are in `mac/Core.swift` (`describe`). They come from Kyosho's programs and the Android apps. EVO2 values are untested on a real car; its reverse timing, battery limit and brake constant are shown raw.

## Status (2026-12-26)
- MR-03 VE read: works on the real car from the Mac app (FT232RL, one 1k resistor), values match the Android app.
- MR-03 VE write: first small write on the real car from the Mac app worked (reported by the user, 2026-12-26). Both Kyosho's program and SettingVE send D5/B5 + 16 data + sum and expect echo + 06. Like Kyosho's program, the app re-reads the car and changes only the named settings; all other bytes stay as the car has them, also on restore.
- MA-030 EVO2 read: works on the real car, including C7 (chassis 1, version byte 0x11). MR-04 EVO2: chassis 0 comes from Kyosho's program, not yet seen on a real car. EVO2 write: in the app for firmware 10 and 11. First small write on the real MA-030 (firmware 11) worked (reported by the user, 2026-12-26).
- EVO2 version: Kyosho's program counts it as the version byte minus 6 (0 means 10). From version 10, throttle data byte 7 is motor type (low 4 bits: 0 Free, 1 Red, 2 Blue, 3 Green) and motor timing (high 4 bits, 0 to 7). Before that it is maximum speed.
- EVO2 starting punch (throttle data byte 6) is 0 to 100 in Kyosho's program; the Android app shows it on its own scale.

## EVO2 write details (from Kyosho's program)
- Order: D5 steering, wait for 06, about 800 ms, then D6 throttle, wait for 06.
- If the throttle check byte would be C6 or C7 (the read commands), set bit 7 of throttle data byte 0 and recompute. Ignore that bit when reading.
- Throttle data byte 0: bit 1 = reverse off, bit 2 = brushless. Byte 14 = brake feeling (1 to 87). Byte 3 = low voltage limit and byte 8 = brake constant have no control in Kyosho's program.
- Reverse timing (byte 1) counts radio signals. Kyosho's 50/100/150/200/250/300/400/500/700 ms steps: MHS 18 36 54 71 89 108 143 179 250; ASF 6 13 19 25 31 38 50 63 88; Flysky 17 33 50 67 83 100 133 167 233.
- Kyosho's defaults for version 11 match the new MA-030 except starting punch (10; the car has 14), reverse timing (the car has 33) and steering center (128; the car has 130).

## Telling the car types apart
Both types answer C5. The VE sends 17 bytes after the echo (check = sum), the EVO2 sends 20 (check = inverted sum). The app reads C5 first to choose. Works on a real car (reported by the user, 2026-12-26).

## EVO2 cars that do not answer C7 ("VER 1" in Kyosho's program)
A real MR-04 EVO2 answered C5 and C6 but never C7 (three tries, 2026-12-26). Seven different pauses made no difference. Kyosho's programs then set version 1 and chassis type 0 (MR-04 EVO2), and so does the app: throttle byte 7 is maximum speed (19, 14 or 11) instead of motor type and timing. Writing uses the same D5 and D6 messages; a small test write on the real car worked (reported by the user, 2026-12-26). The app refuses to write when C7 is silent but byte 7 is not one of those three values.
A first-generation MR-03 EVO might stay silent too and would then be shown as MR-04 EVO2; not tested.
Such a car reports no ID, so the app can only suggest which saved car it is.

## C7 is not a serial number
Two real cars with firmware 11 (MA-030 and MR-04) sent the same C7 data except the chassis byte. No serial number has been found. The app suggests a saved car from C7 plus the calibration bytes (steering 14 to 18, throttle 3, 8, 12 and 13), and the user confirms it. The model never comes from calibration.
