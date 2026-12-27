# Grampad

Weighs small things on a MacBook trackpad.

![A ball sinking into a purple sheet, reading 182 g](docs/steady.png)

The sheet is your trackpad. It sags under whatever you put on it, and the window heats up from blue to red as the weight grows.

*Pictures made with simulated weights.*

## Weigh something

You need a Mac with a Force Touch trackpad, macOS 14 or later, and the Xcode Command Line Tools (`xcode-select --install`).

```sh
./build.sh
open build/Grampad.app
```

1. Press Space to start. The pointer freezes so the item cannot click on anything.
2. Put the item on the trackpad and let go.
3. Wait for "Steady". Return saves the reading.

| Key | |
|---|---|
| Space | Zero, for example with a bowl on |
| Return | Save the reading |
| U | Grams or ounces |
| K | Calibrate |
| Esc | Stop, and free the pointer |

**Calibrate:** weigh something you know, 20 g or more, then press K and type its real weight. Ten US nickels are 50 g.

![A heavier item just after landing, with ripples](docs/landing.png)

## What to expect

- Hands off while it reads. Anything pressing on the trackpad counts, fingers too.
- The trackpad reports whole numbers that are close to grams, so very light things are hard to weigh.
- It only zeroes when you press Space.
- A heavier item may make the trackpad click. That is normal.
- Keep it to small, dry things. This is not for medicine, postage or anything else where the weight matters.

## How it works

Swift, AppKit and Metal. The weight comes from MultitouchSupport, a private macOS framework, so a macOS update could break it and the app cannot go on the App Store.

The framework reports pressure in two ways. Each touch has its own, but only for things the trackpad senses like skin, which is why other trackpad scales need a finger on the glass. It also reports the force on the whole pad and its balance point, touch or no touch. Grampad uses that one.

- `Sources/ScaleCore`: averaging, steadiness, zeroing, calibration, and the physics of the sheet. No trackpad code, so it can be tested alone.
- `Sources/Grampad`: the app, the drawing and the trackpad reader.
- `Sources/SelfTest`: checks that use simulated weights.

```sh
swift run -c release SelfTest              # checks
swift run -c release Grampad --listen 10   # prints what the trackpad reports for 10 seconds
```

The app keeps a log of the last weighing in `~/Library/Logs/Grampad/last.csv`. It stays on your Mac.

[TrackWeight](https://github.com/KrishKrosh/TrackWeight) weighed things on a trackpad first and found that the pressure values are in grams.
