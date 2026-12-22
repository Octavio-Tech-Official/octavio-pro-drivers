# Octavio Bridge and StreamG2 with RTI

## Native driver: `octavio.rtidriver`

Built with `python3 rti/build.py` into `rti/dist/`. One driver for both
products (Bridge-only functions are grouped in a "Bridge" category).

Install: Integration Designer → processor → **Add Driver** → choose
`octavio.rtidriver`, then enter the product's IP address in the driver
settings (DHCP reservation recommended), and the **Password** if one is
enabled on the product (Octavio app: Settings → Advanced settings → Home
automation).

- **Functions:** Power (on, standby, toggle), Set Volume 0-100, Volume
  Up/Down (repeat while held), Mute, Playback (streaming). Bridge: Select
  Input, Select Preset, Night Mode, Loudness, Spatial Mode, Room Calibration,
  Spatial Algorithm, Preset at Startup, Preset for Input. Settings: Maximum
  Volume, Volume at Startup (fixed level or previous volume).
- **Variables:** Connected, Health OK, Power, Volume, Mute, Playing, Title,
  Artist, Album. Bridge: Input (text and one flag per input), Preset
  (number, name, one flag per preset, the three preset names from the
  Octavio app, read again every minute), Night Mode, Loudness, Spatial
  Mode, Room Calibration. Preset Name reads "Modified settings" when the
  settings were changed after selecting a preset (Preset = 0). Settings:
  Maximum Volume, Volume at Startup, Keep Previous Volume. Bridge: Optical
  Input Format (No signal, PCM, AC-3 multichannel, AC-3 stereo), Spatial
  Algorithm, THX Active, THX Available, Preset at Startup and Preset for each
  input (preset name or "None").
- **Spatial algorithm:** StereoToSpatial by IRCAM or THX Spatial Audio. THX
  works only on products where THX is enabled (THX Available = Yes); the
  product refuses it otherwise. Switching interrupts the sound for a few
  seconds. Products with a device service older than 1.3 ignore it.
- **Events:** Connected, Disconnected, Preset Changed.

The package is unsigned, for direct distribution to dealers; it is not on
the RTI Driver Store. `rti/test/harness.js` runs the driver script under
Node with a stand-in for the RTI runtime against a real product
(`node rti/test/harness.js <ip>`).

## Without the driver: RTI "Two-Way Strings"

RTI's own Two-Way Strings driver also works, over TCP port 23.

- Framing: end of message `%0A` (the product ends its lines with CR LF).
- Send strings end with `%0D` (carriage return). Periodic ping: `ping%0D`
  (the product answers `pong`).

| Send string | Function |
|---|---|
| `power on%0D` / `power standby%0D` | Power |
| `volume up%0D` / `volume down%0D` | Volume ± (2 steps) |
| `volume <0-100>%0D` | Set volume (parameter as ASCII) |
| `mute toggle%0D` (`on`, `off`) | Mute |
| `source spdif%0D` (`aux1`, `aux2`, `usbc`) | Input (Bridge) |
| `preset 1%0D` (`2`, `3`) | Preset (Bridge) |
| `night toggle%0D` (`on`, `off`) | Night mode (Bridge) |
| `playback toggle%0D` (`next`, `previous`) | Playback (streaming) |

| Receive string (prefix) | Value |
|---|---|
| `volume ` | integer 0-100 |
| `power ` | `on` / `standby` |
| `mute ` | `on` / `off` |
| `source ` | `spdif`, `aux1`, `aux2`, `usbc`, `stream` |
| `preset ` | `1`, `2`, `3`, `custom` |
| `night ` | `on` / `off` |

The product sends its full state when the connection opens, then one line
per change, including changes made with the Octavio app.
