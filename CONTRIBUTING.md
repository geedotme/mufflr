# Contributing to Mufflr

Thanks for helping. The most valuable contribution is support for headphones you own.

## Getting started

```sh
make test       # unit tests, no hardware needed
make demo       # run the app against simulated headphones
make app        # build dist/Mufflr.app
make snapshots  # render every page to dist/snapshots for a quick layout check
```

You need macOS 26 and Xcode 26 or later. Read [docs/architecture.md](docs/architecture.md) first.

## Guidelines

- Swift 6 language mode with strict concurrency; keep the build free of warnings.
- Format with `make format` (swift-format, config in `.swift-format`).
- Keep pull requests focused, one logical change per commit, with a message that says why.
- Add or update tests for driver and model changes.
- Never commit personal data: Bluetooth addresses, serial numbers or raw logs from your devices.
  Replace addresses in fixtures with `11-22-33-44-55-66`.

## Adding a device

1. **Open a "New device" issue** so others know you are working on it.
2. **Find the protocol.** Look for prior work first (Gadgetbridge and other open-source projects
   document many brands). Otherwise observe the traffic while you change settings in the maker's app.
   Read before you write: only send a write once you know what the value means.
3. **Document it** in `docs/devices/<device>.md` using [the template](docs/devices/TEMPLATE.md).
   Mark every finding as confirmed, likely or a guess.
4. **Write a driver.**
   - Same protocol family as an existing driver: add the product ID to that driver's descriptor and
     handle any differences inside the driver.
   - New family: add a module `Sources/Mufflr<Brand>` that depends only on `MufflrCore`, and implement
     `HeadphoneDriver` on top of `ByteTransport`.
   - Fill in only the capabilities your device has; the UI hides the rest.
5. **Test it** with a fake transport seeded with replies recorded from your device
   (see `Tests/MufflrBoseTests/Fixtures`).
6. **Register it** in `DriverRegistry.mufflr` (`Sources/MufflrApp/Model/HeadphonesController.swift`)
   and add the device to the table in the README.

New drivers start as **Experimental** and become **Community** once a contributor who owns the device
has tested every feature end to end.

## Reporting bugs

Use the bug report issue form. Include your headphones' model and firmware, your macOS version, and
what you expected. Logs are available in Console.app (subsystem `app.mufflr`); remove addresses and
serial numbers before posting.

## License

By contributing you agree that your contributions are licensed under the GPL-3.0, the project's
license.
