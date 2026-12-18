# Octavio Bridge and StreamG2 with Loxone

Two templates for Loxone Config:

| File | Type | Role |
|---|---|---|
| `VO_Octavio.xml` | Virtual Output | commands over HTTP (port 8091) |
| `VI_Octavio.xml` | Virtual HTTP Input | status, polled every 5 s from `/v1/state` |

1. Give the product a DHCP reservation.
2. In Loxone Config, import both templates (Virtual Outputs and Virtual
   Inputs → Import template), then replace `192.168.1.50` with the
   product's address in both.
3. Drag the commands and inputs you need onto your blocks.

Commands: power (on/standby), volume (analog 0-100), volume up/down, mute,
play/pause, next, previous, and on the Bridge: inputs, preset (analog 1-3),
night mode, loudness, spatial mode, room calibration.

Status inputs: power, volume, mute, preset, input, night mode, loudness,
spatial mode, health. "Input code" is the code of the 4th letter of the
input name: 105 Optical, 49 RCA 1, 50 RCA 2, 99 USB-C, 101 streaming.

Notes:
- The Miniserver cannot receive the product's pushed TCP lines, so the
  status is polled (5 s). Commands are immediate.
- In standby the product refuses volume, mute and sound settings; an input
  or preset command wakes it up by itself.
- If the installer enabled a token on the product, add `?token=<token>` to
  each command and to the input address.

`build.py` generates both files; `test_templates.py <ip>` checks every
recognition against `/v1/state` and plays the commands on a real product.
