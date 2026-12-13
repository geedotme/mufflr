# Bose QuietComfort Headphones (2023)

| | |
|---|---|
| Driver | `MufflrBose/BoseQCDriver.swift` (`bose.qc-headphones`) |
| Support level | Supported |
| Device ID | vendor `0x009E`, product `0x4075` |
| Firmware tested | `1.0.6-80+f5f219b` |
| Transport | Classic Bluetooth, RFCOMM on the Serial Port service (UUID `0x1101`) |
| Protocol | Bose BMAP |

Everything below was found by observing the headphones while changing settings in the Bose phone app,
then confirmed by writing from the Mac and reading the value back. "Confirmed" means checked against
the real headphones; anything else is marked.

## Transport

The headphones publish several RFCOMM services over SDP. BMAP is on the one with the Serial Port
service class (`0x1101`); on the tested unit that is channel 9. Other channels speak Apple iAP2
(`FF 55 …`) or stay silent. Opening the BMAP channel does not disturb audio, and the phone app can
stay connected at the same time.

## Packet format

```
[function block] [function] [operator] [payload length] [payload…]
```

| Operator | Value | Direction |
|---|---|---|
| SET | `0x00` | host → headphones (no reply seen) |
| GET | `0x01` | host → headphones |
| SET_GET | `0x02` | host → headphones; reply is the new value |
| STATUS | `0x03` | reply |
| ERROR | `0x04` | reply; payload is an error code |
| START | `0x05` | host → headphones |
| RESULT | `0x06` | reply |
| PROCESSING | `0x07` | reply |

ERROR codes seen: `01` bad length, `05` operator not supported, `06` invalid data.

## Functions

| ID | Sample | Meaning | Status |
|---|---|---|---|
| `00.01` | `1.1.0` | BMAP version | confirmed |
| `00.03` | `40 75 0C` | product ID and variant | confirmed |
| `00.05` | ASCII | firmware version | confirmed |
| `00.06` | 6 bytes | headset Bluetooth address | confirmed |
| `00.07` | ASCII | serial number | likely |
| `01.02` | `00` + ASCII | device name | confirmed |
| `01.03` | `81 00 01 81 5E 00 00` | voice prompts: byte 0 bit `0x20` = on; the rest is probably language | confirmed |
| `01.04` | `00` | auto-off in minutes, `0` = never | confirmed |
| `01.05` | `0B 00 03` | current noise level (`steps value flags`), set by the active mode | likely |
| `01.07` | `F6 0A 00 00` ×3 | EQ, per band `min max value band`, signed; bands 0 bass, 1 mid, 2 treble | confirmed |
| `01.09` | `80 09 10 …` | Shortcut Button; byte 2 is the action | confirmed |
| `01.0A` | `07` | bit 0 = multipoint | confirmed |
| `01.0B` | `01 02 0F` | Self Voice; byte 1: 0 off, 1 low, 2 medium, 3 high | confirmed |
| `01.0E` | `01` | mirrors Remember My Mode | confirmed |
| `02.02` | `3C FF FF 00` | battery, byte 0 = percent | confirmed |
| `04.04` | `03 <address> <address>` | paired devices: a mask of which are connected (bit n = device n), then 6-byte addresses | confirmed |
| `04.05` | `<address> 01 02 03 <name>` | one paired device, queried with its address: status (bit 0 = connected), two unknown bytes, name | confirmed |
| `04.09` | `<address>` | address of the device asking, i.e. the Mac | confirmed |
| `05.01` | `00 02 01 <address>` | device currently playing | confirmed |
| `05.05` | `20 0E` | volume, `max current` | confirmed |
| `1F.03` | `00` | current mode slot | confirmed |
| `1F.05` | `01` | Remember My Mode | confirmed |
| `1F.06` | 47 bytes | mode record for a slot (see below) | confirmed |
| `1F.07` | `00 01 02 03` | slots in the mode button rotation | likely |
| `1F.08` | `04 0F` | `slot count, filled mask` | confirmed |

Block `0x12` handles authentication and block `0x19` holds diagnostics counters. Mufflr never
touches either.

### Shortcut Button actions

| Value | Action | Status |
|---|---|---|
| `0x10` | Spotify | confirmed |
| `0x03` | Hear battery level | confirmed |
| `0x0E` | Off | inferred from the Bose app, not confirmed; Mufflr shows it but won't write it |

### Auto-off values

`0` never, `20`, `40` and `180` minutes are confirmed. `5` and `60` are assumed, so Mufflr shows them
when the headphones already use them but doesn't offer them.

## Writing settings

| Setting | Packet | Reply |
|---|---|---|
| Volume | `05 05 02 01 <0–32>` | STATUS `max value` |
| EQ band | `01 07 02 02 <int8 value> <band>` | STATUS with all bands |
| Auto-off | `01 04 02 01 <minutes>` | STATUS |
| Self Voice | `01 0B 02 02 01 <level>` | STATUS `01 level 0F` |
| Voice prompts | `01 03 02 01 <flags>` | none; read `01.03` back |
| Shortcut | `01 09 02 03 80 09 <action>` | STATUS with the full config |
| Remember My Mode | `1F 05 02 01 <0/1>` | STATUS |
| Multipoint | `01 0A 02 01 <flags>` | STATUS. Accepted with an unchanged value; turning it off is untested |
| Switch mode | `1F 03 05 02 <slot> 00` (START) | PROCESSING; read `1F.03` back. SET_GET gives ERROR 05 |

## Paired devices

| Action | Write | Reply |
|---|---|---|
| Connect | `04 01 05 07 00 <address>` | PROCESSING with the address; the device connects a few seconds later |
| Disconnect | `04 02 05 06 <address>` | none; the `04.04` mask clears when the device has gone |

Both were tested by disconnecting and reconnecting a phone. Mufflr checks the result by re-reading `04.04`,
and never disconnects the Mac it runs on. `04.03` (probably "forget device") is not used.

## Listening modes

The headphones store 4 mode slots. Slots 0 and 1 are the built-in Quiet and Aware; slots 2 and 3 hold
custom modes picked from a fixed list. Modes live on the headphones, so the Mac and the phone app
always agree.

### Mode record

`GET 1F.06` with the slot number as payload returns 47 bytes:

```
[0] slot  [1] 00  [2] preset id  [3] deletable  [4] ?  [5] in use
[6..37] name, ASCII, zero-padded
[41] 0x09  [42] noise level (0 = strongest cancelling, 10 = none)  [43] [44] unknown
[46] Wind Block (0/1)
```

The Bose app labels a mode by its preset id and ignores the stored name.

| Preset id | Mode |
|---|---|
| 1 | Quiet (built-in) |
| 2 | Aware (built-in) |
| 7 | Commute |
| 8 | Outdoor |
| 9 | Workout |
| 10 | Home |
| 11 | Work |
| 12 | Music |
| 13 | Focus |
| 14 | Relax |
| 20 | Run |
| 21 | Walk |

Ids 3–6, 15–19 and 22 are not presets: the Bose app hides a mode that uses them.

### Adding or editing a mode

1. Write the slot with `SET_GET 1F.06` and exactly 39 bytes (any other length gives ERROR 01):
   `[slot] [00] [preset] [name ×32] [noise] [43] [44] [wind]`.
   The headphones may not reply; the slot is stored but not yet in use.
2. Enable it by setting its bit in the mask: `1F 08 02 02 04 <mask>`.
3. Switch to it: `1F 03 05 02 <slot> 00`.

The result matches byte for byte what the Bose app writes.

### Deleting a mode

Clear the slot's bit in the mask: `1F 08 02 02 04 <mask>`. If the deleted mode was active, the
headphones switch to Quiet.

## Open questions

- Byte 4 and bytes 43–44 of the mode record.
- `05.04` and `1F.04` changed from 0 to 1 once during testing; meaning unknown.
- Whether the headphones push changes (for example from the mode button). Mufflr polls instead.
