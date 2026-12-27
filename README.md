# Grampad

Weighs small things on a MacBook trackpad.

![The scale showing 182 g](docs/steady.png)

*Picture made with simulated touches.*

## Weigh something

You need a Mac with a Force Touch trackpad, macOS 14 or later, and the Xcode Command Line Tools (`xcode-select --install`).

```sh
./build.sh
open "build/Grampad.app"
```

1. Press Space to start. The pointer freezes so the item cannot click on anything.
2. Put the item on the trackpad.
3. Wait for "Steady". Return saves the reading.

If nothing shows up, the trackpad cannot feel that item by itself, and a finger has to wake it:

1. Take the item off. Rest one finger lightly on the trackpad and press Space to zero it. Hold still for a second.
2. Put the item beside your finger, without touching it. Keep the finger as it was.

| Key | |
|---|---|
| Space | Zero. Also works with a bowl on |
| Return | Save the reading |
| U | Grams or ounces |
| K | Calibrate |
| Esc | Stop, and free the pointer |

**Calibrate:** weigh something you know, 20 g or more, then press K and type its real weight. Ten US nickels are 50 g.

## What to expect

- Some items need the finger. The trackpad only reports pressure when it senses something like skin or metal.
- The trackpad reports whole numbers that are close to grams. Your finger usually wobbles by more than that, so weigh an item a few times.
- It only zeroes when you press Space. If your finger slips, put it back and carry on. Zero again if an empty trackpad no longer reads about 0.
- A heavier item may make the trackpad click. That is normal.
- Keep it to small, dry things. This is not for medicine, postage or anything else where the weight matters.

## How it works

The app keeps a log of the last weighing in `~/Library/Logs/Grampad/last.csv`. It stays on your Mac.

Swift and AppKit. Pressure comes from MultitouchSupport, a private macOS framework, so a macOS update could break it and the app cannot go on the App Store.

- `Sources/ScaleCore`: zeroing, averaging, steadiness and calibration. No trackpad code, so it can be tested alone.
- `Sources/Grampad`: the app and the trackpad reader.
- `Sources/SelfTest`: checks that use simulated pressure.

```sh
swift run -c release SelfTest                    # checks
swift run -c release Grampad --listen 10   # prints raw pressure for 10 seconds
```

[TrackWeight](https://github.com/KrishKrosh/TrackWeight) did this first and found that the pressure values are in grams.
