# Grampad

Weighs small things on a MacBook trackpad.

![A ball sinking into purple silk, reading 182 g, with an average of three tries](docs/steady.png)

The silk is your trackpad. It lies flat until something presses, then sags and folds under it, and the window heats up from blue to red as the weight grows.

*Pictures made with simulated weights.*

## Get it

**[Download Grampad](https://github.com/knm2412/grampad/releases/latest/download/Grampad.zip)**

You need a MacBook with Apple silicon (M1 or later) and macOS 14 or later. It has only been tested on an M2 MacBook Air so far.

1. Unzip it and move Grampad to your Applications folder.
2. Open it. macOS says it cannot check the app, because it is not signed with a paid Apple developer account. Click Done.
3. Go to System Settings, Privacy & Security, scroll down and click Open Anyway. You only do this once.

Or build it yourself with the Xcode Command Line Tools (`xcode-select --install`):

```sh
./build.sh
open build/Grampad.app
```

## Weigh something

![Four steps: rest a finger, put the item beside it, lift the finger, take the item off and tap once](docs/guide.png)

1. Press Space to start. The pointer freezes so the item cannot click on anything.
2. Hold one finger on the trackpad. This keeps it awake.
3. Put the item on beside your finger.
4. Lift your finger. The weight is taken just after it leaves, so it does not matter how still you held it.
5. Take the item off and tap the trackpad once before the next one. The trackpad falls asleep and calls whatever is on it zero, so without the tap it can start below zero and read too light. If that happens, Grampad says so and does not count the try.

One try can be off by a gram or two. Weigh the same item again as often as you like: the average of all its tries shows under the number. Delete drops the last try if it slipped.

Press N when you are done with an item. Grampad asks whether to log it. If you do, give it a name, and it goes into the `Grampad Logbook` folder in your home folder as a small text file with the average, every try and the date.

Press L to see the logbook. Swipe a row left with two fingers and click the red Delete button to delete it. With a mouse, right-click the row. Deleted items go to the Trash.

![The logbook, with a name, tries, date and weight on each row](docs/logbook.png)

**Without a finger:** just put the item down. From about 20 g its own weight wakes the trackpad. This is only a rough weight, because the trackpad catches it while your hand is still letting go.

**With foil (experimental):** press F and lay a strip of kitchen foil from the metal beside the trackpad onto its edge. The idea is that the trackpad takes it for a very still finger and stays awake. If the screen says "Foil sensed", press Space to zero and use it like a kitchen scale.

| Key | |
|---|---|
| Space | Zero, for example with a bowl on |
| U | Grams or ounces |
| K | Calibrate |
| N | Next item: log this one or not |
| Delete | Drop the last try |
| L | Open or close the logbook, on any screen (Command-L while typing a name). Weighing goes on when you close it |
| H | How to weigh |
| F | Foil mode on or off |
| Esc | Stop, and free the pointer |

**Calibrate:** weigh something you know, 20 g or more, then press K and type its real weight. Ten US nickels are 50 g.

## What to expect

- The number on screen stays after you take the item off, because the trackpad is asleep by then. The next touch refreshes it.
- While your finger is down, its push is part of the number, so the number is dimmed.
- Something wider than the trackpad rests partly on the metal around it and reads too light. Put a bottle cap or another small thing in the middle, weigh it, press Space to zero it, and balance the item on top.
- The trackpad reports whole numbers that are close to grams, so very light things are hard to weigh.
- It only zeroes when you press Space.
- A heavier item may make the trackpad click. That is normal.
- Keep it to small, dry things. This is not for medicine, postage or anything else where the weight matters.

## How it works

Swift, AppKit and Metal. The weight comes from MultitouchSupport, a private macOS framework, so a macOS update could break it and the app cannot go on the App Store.

The framework reports pressure in two ways. Each touch has its own, and there is also the force on the whole pad with its balance point. Without a touch, the trackpad fades any weight to zero within about a second and goes to sleep. When a finger lifts, the first few readings are the item alone, and Grampad locks the weight on those. When an item lands without a finger, Grampad keeps the top of the readings.

- `Sources/ScaleCore`: averaging, steadiness, zeroing, calibration, and the physics of the silk. No trackpad code, so it can be tested alone.
- `Sources/Grampad`: the app, the drawing and the trackpad reader.
- `Sources/SelfTest`: checks that use simulated weights.

```sh
swift run -c release SelfTest              # checks
swift run -c release Grampad --try-log /tmp/log   # logs and deletes a made-up item, off the screen
swift run -c release SelfTest --replay <file>   # runs a weighing from ~/Library/Logs/Grampad again
swift run -c release Grampad --listen 10   # prints what the trackpad reports for 10 seconds
```

The app keeps a log of the last ten weighings in `~/Library/Logs/Grampad`. They stay on your Mac.

[TrackWeight](https://github.com/KrishKrosh/TrackWeight) weighed things on a trackpad first and found that the pressure values are in grams.

[MIT license](LICENSE)
