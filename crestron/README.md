# Octavio Bridge and StreamG2 with Crestron

## SIMPL+ module: `Octavio Bridge-StreamG2 IP v1.2.usp`

For SIMPL Windows programs on 3-Series and 4-Series processors. Delivered
as source: add it to the program folder, SIMPL Windows compiles it with the
program.

- Parameter `IP_Address` (give the product a DHCP reservation). The module
  connects at program start, reconnects by itself and pings every 20 s.
- Parameter `Password`: required when a password is enabled on the product
  (Octavio app: Settings → Advanced settings → Home automation); leave it
  empty otherwise. Without it, a protected product refuses every command and
  `Status$` reads "Wrong or missing password".
- Inputs: power (on, standby, toggle), volume up/down (repeat while held),
  `Volume_Set` (0-65535), mute (on, off, toggle), play/pause, next,
  previous, `Max_Volume_Set` and `Power_On_Volume_Set` (0-100),
  `Power_On_Volume_Last` (start at the volume before standby); Bridge:
  inputs, presets 1-3, night mode, loudness, spatial mode, room
  calibration, spatial algorithm (`Spatial_IRCAM`, `Spatial_THX`),
  `Boot_Preset_Set` and one `Auto_Preset_<input>_Set` per input (0 none,
  1-3; each preset is tied to one input at most).
- Feedback: connected, power, `Volume_Fb` (0-65535) and
  `Volume_Percent_Fb` (0-100), mute, playing, title, artist, status,
  maximum volume, volume on startup, keep previous volume; Bridge: one flag per input and preset, input name, preset number and name
  (names from the Octavio app, read again every minute; "Modified settings"
  and preset 0 when the settings were changed after selecting a preset),
  night mode, loudness, spatial mode, room calibration, preset at startup
  and per input, optical input format
  (`Input_Format_Fb` 0 no signal, 1 PCM, 2 AC-3 multichannel, 3 AC-3
  stereo, and `Input_Format$`), spatial algorithm, THX available.
- THX Spatial Audio works only on products where THX is enabled
  (`THX_Available_Fb` high); the product refuses it otherwise. Switching
  interrupts the sound for a few seconds. With an older product service
  (API before 1.3), the spatial algorithm signals stay unused.
- Upgrading from v1.1: the symbol has new signals; replace it in the
  program and reconnect its signals.

**Status:** written against the official SIMPL+ language reference, not
yet compiled: there is no SIMPL+ compiler outside Windows. Please report
any compile error.

## Crestron Home

No Crestron Home driver yet. Without it, any Crestron program can use the
product's protocol directly (TCP port 23, see [PROTOCOL.md](../PROTOCOL.md)).
