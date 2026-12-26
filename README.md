<p align="center"><img src="docs/icon.png" width="128" alt=""></p>

# Mini-Z Settings: Kyosho Mini-Z ICS for Mac

A free, open source Mac app that reads and changes the ICS (I.C.S.) settings of Kyosho Mini-Z RC cars: **MR-03 VE**, **MR-04 EVO2** and **MA-030 EVO2** (AWD). It does on macOS what Kyosho's ICS manager programs do on Windows, so you can tune your car without a Windows PC.

![Mini-Z Settings on a Mac, showing the steering, throttle and gyro settings of an MA-030 EVO2 with graphs](docs/settings.png)

> [!WARNING]
> This is a hobby project, not made or approved by Kyosho. Writing with an adapter not made by Kyosho could damage the car's board, and so could wrong wiring. Use it at your own risk.

## What it does
- Reads and writes steering, throttle and gyro settings, and finds the car's model by itself
- Explains every setting and draws its effect as a graph
- Keeps your cars and their setups in a garage
- Fills in Kyosho's factory settings when you want to start over
- Saves a backup before each write, and reads the car again afterwards to check it
- Exports and opens setup files, so you can share them

## Cars
| Car | Read and write | Notes |
|---|---|---|
| MR-03 VE | ✅ Works | Tried on a real car |
| MR-04 EVO2 | ✅ Works | Tried on real cars |
| MA-030 EVO2 (AWD) | ✅ Works | Tried on a real car |
| MA-020 VE (AWD) | 🟡 Should work, untested | Expected to work like the MR-03 VE. The app will show it as "MR-03 VE". |
| MR-03 EVO, MA-030 EVO (first EVO generation) | ❓ Unknown | May be shown as an MR-04 EVO2. Read only, please do not write. |
| Older brushed cars: MR-02, MR-03, MA-010, MA-015, MA-020, MB-010 Buggy | ❌ Not supported | The app only knows the settings of the brushless VE and EVO2 cars. |

Do you have a car marked 🟡 or ❓? Press **Read car** and [tell us what the app shows](https://github.com/erayaydogdu/miniz-ics-settings/issues). Reading changes nothing in the car.

## Install
You need macOS 14 or later. The app is built for Apple chip and Intel Macs, but has not been tried on an Intel Mac yet.

1. Download the `.dmg` from [Releases](https://github.com/erayaydogdu/miniz-ics-settings/releases) and open it.
2. Drag **Mini-Z Settings** onto **Applications**.
3. Open it. macOS blocks it the first time, because the app is not registered with Apple.
4. Open **System Settings > Privacy & Security**, scroll down and press **Open Anyway**. You do this once.

## USB adapter
Use any adapter that fits the car's one-wire ICS plug and shows up as a serial port on your Mac. The app lists every USB serial port it finds, whatever the brand or chip. Some adapters need a driver.

Only a self-wired FT232RL board has been tried on real cars so far. If you want to build the same one, see [FT232RL wiring](docs/ft232rl.md).

## Use
1. Switch the car off and plug in the cable.
2. Hold the car's **pairing button** while you switch it on. Every model needs this.
3. Press **Read car**, then give the car a name. Next time, the app suggests which car it is and you confirm it.

   ![The app asks which car is connected](docs/confirm.png)
4. Press **Save setup…** before you change anything, so you can always go back.
5. Change settings, press **Write to car…** and check the list. Keep the car on and the cable still until the app says the settings match.

To load a saved setup, pick it on the left and press **Use on connected car…**. Orange numbers show what the car has now.

![A saved setup compared with the connected car](docs/compare.png)

**Good to know**
- A setup fits only the same model with the same firmware.
- The app never changes the car's calibration or any byte it does not understand.
- **Factory settings…** leaves EVO2 reverse timing alone, because Kyosho's value depends on the radio.
- The graphs show the direction of each effect, not measured values.
- Cars and setups are plain files in `~/Library/Application Support/Mini-Z Settings`.

## Problems
| Message | Try this |
|---|---|
| The car did not answer | Switch it off, then hold the pairing button while switching it on. Then check the plug and the batteries. |
| Nothing came back, not even our own signal | The app expects to hear its own signal back on the one wire. Check the adapter's wiring. |
| Plug in the USB adapter | Try another USB cable, since many only charge. Your adapter may need a driver. |

The same help is in the app under **Help**. Still stuck? [Open an issue](https://github.com/erayaydogdu/miniz-ics-settings/issues) with the message, your car and your adapter.

## Questions
**Can I change Mini-Z ICS settings on a Mac?** Yes, that is what this app is for. You need a USB adapter for the car's ICS plug.

**Do I need Kyosho's ICS USB adapter?** No particular one is required, but it must show up as a serial port on your Mac. Kyosho's own adapter has not been tried yet.

**Does it work with the MR-03 EVO, MR-03 Sports, MA-020 or Mini-Z Buggy?** See the [car table](#cars). Reading is fine, but do not write if the app shows a different model than your car. The one exception is the MA-020 VE, which is expected to show as "MR-03 VE".

**Is there a Windows, iPhone or Android version?** No, only macOS.

## Build it yourself
Needs Xcode. The first command runs the tests on a simulated car and builds the app. The second packs the `.dmg` into `dist`.

```bash
app/mac/build.sh
```

```bash
app/mac/dmg.sh
```

- `app/mac`: the app and its tests
- `app/PROTOCOL.md`: message formats and what each byte means
- `app/probe.py`: read-only command-line reader
- `backups`: settings read from real cars, used by the tests
- `esp32/miniz_reader`: early read-only ESP32 version, never tried on hardware; its EVO2 reading is out of date
- `scripts`: helpers used to study the message format

## License
[MIT](LICENSE). Kyosho and Mini-Z are trademarks of Kyosho Corporation. This repo contains none of Kyosho's software.
