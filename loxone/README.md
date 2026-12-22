# Octavio Bridge and StreamG2 with Loxone

Templates for Loxone Config:

| File | Type | Role |
|---|---|---|
| `VO_Octavio.xml` | Virtual Output | commands over HTTP (port 8091) |
| `VIU_Octavio.xml` | Virtual UDP Input | status in real time (recommended) |
| `VI_Octavio.xml` | Virtual HTTP Input | status polled every 5 s, if UDP is not possible |

1. Give the product and the Miniserver a DHCP reservation.
2. Tell the product where to send its status, once, from a browser:
   `http://<product-ip>:8091/v1/cmd/udp_push/<miniserver-ip>:7000?client=loxone`
   (kept across restarts; `.../udp_push/off` stops it).
3. In Loxone Config, import `VO_Octavio.xml` and `VIU_Octavio.xml`
   (Virtual Outputs / Virtual Inputs → Import template), then replace
   `192.168.1.50` with the product's address in both.
4. Drag the commands and inputs you need onto your blocks.

Commands: power (on/standby), volume (analog 0-100), volume up/down, mute,
play/pause, next, previous, maximum volume, volume on startup (analog, or
keep previous volume), and on the Bridge: inputs, preset (analog 1-3),
night mode, loudness, spatial mode, room calibration, THX Spatial Audio
(off = StereoToSpatial by IRCAM), preset at startup and preset for each
input (analog 1-3, or the matching "No preset" command).

Status inputs: power, volume, mute, preset, input, night mode, loudness,
spatial mode, room calibration, health, playback, maximum volume, volume on
startup, preset at startup and per input (0 none), optical input format,
THX Spatial Audio, THX available. Codes, where the value is a word:

- "Input code", 4th letter of the input: 105 Optical, 49 RCA 1, 50 RCA 2,
  99 USB-C, 101 streaming.
- "Playback code", 2nd letter: 108 playing, 97 paused, 116 stopped.
- "Input format code", 1st letter: 110 no signal, 112 PCM, 97 AC-3
  (multichannel and stereo read the same).

The title of the track playing is not available: Loxone virtual inputs only
read numbers.

Notes:
- UDP datagrams read `octavio <key> <value>` (for example
  `octavio volume 42`); the full state is resent every 60 s.
- With `VI_Octavio.xml` instead, the status is polled every 5 s.
- In standby the product refuses volume, mute and sound settings; an input
  or preset command wakes it up by itself.
- THX Spatial Audio works only on products where THX is enabled ("THX
  available" = 1); the product refuses it otherwise. Changing the algorithm
  interrupts the sound for a few seconds.
- Each preset is tied to one input at most: choosing a preset for an input
  clears it from the input that had it.
- If a password is enabled on the product (Octavio app: Settings →
  Advanced settings → Home automation), add `&token=<password>` to the
  `udp_push` address of step 2, to each command and to the HTTP input
  address.

`build.py` generates the files. `test_templates.py <product-ip>` checks the
HTTP input against `/v1/state` and plays the commands on a real product
(it changes settings and does not restore them all);
`test_templates.py <product-ip> <this-machine-ip>` checks the UDP input on
real datagrams.
