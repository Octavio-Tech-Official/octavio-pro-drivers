# Octavio Bridge and StreamG2 with Crestron

## SIMPL+ module: `Octavio Bridge-StreamG2 IP v1.1.usp`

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
  previous; Bridge: inputs, presets 1-3, night mode, loudness, spatial mode.
- Feedback: connected, power, `Volume_Fb` (0-65535) and
  `Volume_Percent_Fb` (0-100), mute, playing, title, artist, status;
  Bridge: one flag per input and preset, input name, preset number and name
  (names from the Octavio app, read again every minute; "Modified settings"
  and preset 0 when the settings were changed after selecting a preset),
  night mode, loudness, spatial mode.

**Status:** written against the official SIMPL+ language reference, not
yet compiled: there is no SIMPL+ compiler outside Windows. Please report
any compile error.

## Crestron Home

No Crestron Home driver yet. Without it, any Crestron program can use the
product's protocol directly (TCP port 23, see [PROTOCOL.md](../PROTOCOL.md)).
