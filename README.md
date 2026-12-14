<p align="center"><img src="docs/assets/icon.png" width="128" alt="Mufflr icon"></p>

<h1 align="center">Mufflr</h1>

<p align="center">Your headphones, in the Mac menu bar.</p>

**Supported headphones**

- Bose QuietComfort Headphones (2023) (full feature parity with the Android app)

More headphones can be added; see [Adding a device](CONTRIBUTING.md#adding-a-device).

<p align="center">
  <b>Download for</b>
  <a href="https://github.com/geedotme/mufflr/releases/latest/download/Mufflr-AppleSilicon.zip"><b>Apple silicon</b></a>
  ·
  <a href="https://github.com/geedotme/mufflr/releases/latest/download/Mufflr-Intel.zip"><b>Intel</b></a>
</p>

<p align="center"><img src="docs/assets/screenshots/hero.jpg" alt="Mufflr's panel open below its menu bar icon"></p>

Some headphones only come with a phone app. Mufflr puts their controls on your Mac, one click away in
the menu bar. It talks to the headphones directly over Bluetooth: no account, no cloud, no phone.

<p align="center">
  <img src="docs/assets/screenshots/home.jpg" width="24%" alt="Battery, modes and volume">
  <img src="docs/assets/screenshots/equalizer.jpg" width="24%" alt="Equalizer">
  <img src="docs/assets/screenshots/devices.jpg" width="24%" alt="Paired devices">
  <img src="docs/assets/screenshots/home-light.jpg" width="24%" alt="Light appearance">
</p>

## What it does

- Battery level at a glance
- Listening modes: switch, add, edit noise cancelling and Wind Block, delete
- Volume and a 3-band equalizer with presets
- Paired devices: see what's playing, connect or disconnect your phone or the Mac
- Headphone settings: Shortcut Button, Self Voice, Auto-Off, Voice Prompts, Multipoint and more

Requires **macOS 26** or later.

## Install

1. Download Mufflr for your Mac: [Apple silicon](https://github.com/geedotme/mufflr/releases/latest/download/Mufflr-AppleSilicon.zip) (M1 and later) or
   [Intel](https://github.com/geedotme/mufflr/releases/latest/download/Mufflr-Intel.zip). Not sure? Choose Apple menu › About This Mac: "Chip: Apple M…" means
   Apple silicon. Unzip it and drag **Mufflr** to Applications.
2. Open it. Mufflr isn't notarized by Apple yet, so macOS blocks it the first time. Click **Done**,
   then go to **System Settings › Privacy & Security** and click **Open Anyway**.
3. Allow Bluetooth when asked. The headphones icon appears in the menu bar.

Pair your headphones with the Mac in System Settings › Bluetooth first. On a MacBook with a notch and a
full menu bar, the icon can hide behind the notch; ⌘-drag other icons out of the way to make room.

## Build from source

Needs Xcode 26 or later.

```sh
make app      # builds dist/Mufflr.app
make test     # runs the tests
make demo     # runs with simulated headphones, no hardware needed
```

To keep the Bluetooth permission across rebuilds, run `scripts/create-local-signing-identity.sh` once.
[docs/architecture.md](docs/architecture.md) explains how the app and its device drivers fit together.

## License

Free and open source under the [GNU GPL v3](LICENSE). Contributions welcome; see
[CONTRIBUTING.md](CONTRIBUTING.md).

Mufflr is an independent project, not affiliated with or endorsed by Bose or any other headphone maker.
Product names are trademarks of their owners and are used only to describe compatibility.
