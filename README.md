<p align="center"><img src="docs/assets/icon.png" width="128" alt="Mufflr icon"></p>

<h1 align="center">Mufflr</h1>

<p align="center">Control your headphones from the Mac menu bar.</p>

Mufflr is a small, open-source macOS menu bar app for headphones whose makers only ship phone apps.
It talks to the headphones directly over Bluetooth, so there is no account, no cloud and no phone needed.

> **Status: 0.1 (early).** Only the Bose QuietComfort Headphones (2023) are supported so far.
> Mufflr is built so other headphones can be added. See [Adding a device](CONTRIBUTING.md#adding-a-device).

## Features

- Battery level
- Switch listening modes; edit custom modes (noise cancelling level, Wind Block), add and delete them
- Volume
- 3-band equalizer with presets
- Headphone settings: Shortcut Button, Self Voice, Auto-Off, Voice Prompts, Remember My Mode, Multipoint
- Launch at login

## Supported headphones

| Headphones | Status |
|---|---|
| Bose QuietComfort Headphones (2023) | Supported |

Support levels:

- **Supported**: tested end to end by a maintainer on real hardware.
- **Community**: added and tested by a contributor who owns the device.
- **Experimental**: reads work, some writes are untested.

## Requirements

- macOS 26 (Tahoe) or later
- Headphones paired with the Mac in System Settings › Bluetooth

## Build from source

You need Xcode 26 or later (Swift 6.2+).

Clone this repository, then from its folder:

```sh
make app          # builds dist/Mufflr.app (ad-hoc signed)
open dist/Mufflr.app
```

Ad-hoc builds get a new identity every time, so macOS asks for Bluetooth permission again after each
rebuild. To keep the permission, create a local signing certificate once; later builds use it
automatically:

```sh
scripts/create-local-signing-identity.sh
```

Other targets:

```sh
make test         # run unit tests
make run          # build and launch
make demo         # run against simulated headphones, no hardware needed
make lint         # check formatting with swift-format
```

The first time Mufflr connects, macOS asks for Bluetooth permission.

## How it works

Mufflr is split into small modules:

```
MufflrApp        SwiftUI menu bar app
  └─ MufflrCore  device-independent model: capabilities, commands, driver and transport protocols
       ├─ MufflrBose       Bose BMAP protocol and the QC Headphones driver
       └─ MufflrBluetooth  device discovery and the RFCOMM transport (IOBluetooth)
```

The app only knows about capabilities (battery, modes, equalizer, settings…). Each driver says which
capabilities its headphones have, so adding a new brand means writing a driver, not changing the UI.
See [docs/architecture.md](docs/architecture.md), and [docs/devices](docs/devices) for what is known
about each device's protocol.

## Contributing

Contributions are welcome, especially support for new headphones. Read [CONTRIBUTING.md](CONTRIBUTING.md).

## License

Mufflr is free software, licensed under the [GNU General Public License v3.0](LICENSE).

## Disclaimer

Mufflr is an independent project. It is not affiliated with, endorsed by or sponsored by Bose Corporation
or any other headphone maker. Product names are trademarks of their owners and are used only to describe
compatibility. The protocol support was built by observing the headphones' own Bluetooth traffic.
Use at your own risk.
