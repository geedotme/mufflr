# Architecture

Mufflr is one Swift package with four modules. The app depends on capabilities, not on brands, so
support for new headphones is added as a driver without touching the UI.

```
┌────────────────────────────────────────────────────────────┐
│ MufflrApp            SwiftUI menu bar app                  │
│   HeadphonesController · pages · LaunchAtLogin             │
└──────────────┬──────────────────────────────┬──────────────┘
               │ DeviceState / DeviceCommand  │ discovery
┌──────────────▼───────────────┐  ┌───────────▼──────────────┐
│ MufflrCore                   │  │ MufflrBluetooth          │
│  capability model            │  │  HeadphoneDiscovery      │
│  HeadphoneDriver protocol    │◄─┤  RFCOMMTransport         │
│  ByteTransport protocol      │  │  ConnectionMonitor       │
│  DriverRegistry · DemoDriver │  └──────────────────────────┘
└──────────────▲───────────────┘
               │ implements
┌──────────────┴───────────────┐
│ MufflrBose                   │
│  BMAP packets and client     │
│  BoseQCDriver                │
└──────────────────────────────┘
```

## MufflrCore

The shared vocabulary. No Bluetooth, no UI, no brand-specific code.

- **`DeviceState`**: what the app shows. Every capability is optional: battery, listening modes,
  volume, equalizer (any number of bands), settings and audio source. The UI hides what a driver
  leaves out.
- **`DeviceSetting`**: a generic toggle or choice with a title and a one-line hint. Drivers describe
  their own settings, so new settings need no UI work.
- **`DeviceCommand`**: every change the UI can ask for.
- **`HeadphoneDriver`**: `refresh(_:)`, `perform(_:)` and `close()`. Each returns the whole updated
  state, so the UI never has to merge partial results.
- **`ByteTransport`**: a byte stream. Drivers are written against it, so they can be tested with a
  fake transport and reused over BLE later.
- **`DriverDescriptor`** and **`DriverRegistry`**: which driver handles which Bluetooth Device ID
  (vendor and product ID), and which SDP service UUID it talks to.
- **`DemoDriver`**: simulated headphones for previews, `--demo` and tests.

## Drivers

One module per protocol family. `MufflrBose` holds:

- `BMAPPacket` and `BMAPFrameDecoder`: encoding and splitting the byte stream into packets.
- `BMAPClient`: an actor that sends one request at a time and matches replies by function.
- `BoseQCCodec` and `BoseModeCodec`: pure functions from payloads to model values and back, tested
  against recorded replies.
- `BoseQCDriver`: maps the capability model to BMAP for the QC Headphones.

Device-specific findings live in `docs/devices/`.

## MufflrBluetooth

- `HeadphoneDiscovery` matches paired devices to drivers by their Device ID (SDP PnP Information)
  record and finds the RFCOMM channel by the driver's service UUID. Nothing device-specific is
  hard-coded.
- `RFCOMMTransport` implements `ByteTransport` with IOBluetooth. It opens channels synchronously:
  the asynchronous open never reported completion inside a menu bar app.
- `ConnectionMonitor` reports Bluetooth connects and disconnects, so the app reconnects on its own.

## MufflrApp

- `HeadphonesController` (`@Observable`, main actor) owns the driver. It polls gently (every 5 s while
  the panel is open, every 2 minutes otherwise; the phone app shares the link) and sends only the
  newest value while a slider is dragged.
- Views are small and read `DeviceState`. Pages: home, equalizer, settings, modes, add mode, and the
  not-connected state.

## Concurrency

The package builds in Swift 6 language mode with strict concurrency. IOBluetooth types stay on the
main actor; drivers and the BMAP client are actors; all model types are `Sendable` values.

## Testing

`swift test` runs without hardware. `MufflrBoseTests` drives `BoseQCDriver` against
`FakeBoseHeadphones`, a simulated headset seeded with replies recorded from real hardware, which also
reproduces the quirks the driver must handle (writes without replies, PROCESSING replies, packets
split across reads).
