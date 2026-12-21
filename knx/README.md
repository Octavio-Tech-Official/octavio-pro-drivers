# Octavio Bridge and StreamG2 with KNX

The product has no native KNX interface. KNX installations drive it through
a KNX/IP logic gateway, using the product's local IP API (no cloud).

## LogicMachine and Wiser for KNX (Schneider)

Two Lua scripts in `logicmachine/`:

| Script | Type | Role |
|---|---|---|
| `octavio_commands.lua` | Event script, tag `octavio` | KNX command → product (HTTP) |
| `octavio_feedback.lua` | Resident script, sleep 0 | Product → KNX status (TCP 23, real time) |

1. Give the product a DHCP reservation.
2. Create the group addresses below (or edit the tables at the top of both
   scripts), and set `IP` in both scripts. If a password is enabled on the
   product (Octavio app: Settings → Advanced settings → Home automation),
   set `PASSWORD` in both scripts too.
3. Add the tag `octavio` to every command address, then create the event
   script on that tag and the resident script.

| Function | Command GA | Status GA | DPT |
|---|---|---|---|
| Power (on / standby) | 1/1/1 | 1/2/1 | 1.001 |
| Volume 0-100 % | 1/1/2 | 1/2/2 | 5.001 |
| Volume + / − | 1/1/3 | — | 3.007 (one step per telegram) |
| Mute | 1/1/4 | 1/2/4 | 1.001 |
| Input: 1 Optical, 2 RCA 1, 3 RCA 2, 4 USB-C (status 0 = streaming) | 1/1/5 | 1/2/5 | 5.010 |
| Preset 1-3 (status 0 = modified settings) | 1/1/6 | 1/2/6 | 5.010 |
| Night mode | 1/1/7 | 1/2/7 | 1.001 |
| Loudness | 1/1/8 | 1/2/8 | 1.001 |
| Spatial mode | 1/1/9 | 1/2/9 | 1.001 |
| Name of the active preset (text) | — | 1/2/10 | 16.001 |

Input, preset, night mode, loudness and spatial mode exist on the Bridge
only.

The preset name address carries the name given in the Octavio app, read
again every minute. DPT 16.001 holds 14 characters: longer names are cut,
and modified settings read `Modified` ("Modified settings" does not fit).
Set `PRESET_NAME_GA` to `nil` in `octavio_feedback.lua` if you do not use
it. Use the status addresses for push-button LEDs and visualisations:
they follow every change, including those made with the Octavio app.

In standby the product refuses volume, mute and sound settings; send power
on first (an input or preset command wakes it up by itself).

`logicmachine/test_harness.lua` runs both scripts under Lua 5.1 against a
real product (`lua5.1 test_harness.lua <ip>`, with luasocket).

## Other gateways

Any gateway that can send an HTTP GET can control the product with the
one-URL commands, for example:

```
http://<ip>:8091/v1/cmd/power/on?client=knx
http://<ip>:8091/v1/cmd/volume/40?client=knx
http://<ip>:8091/v1/cmd/preset/2?client=knx
```

- **Thinknx**: "Ethernet Gateway" HTTP GET commands with these URLs, or TCP
  strings (`volume 40` with CR) on port 23.
- **Gira HomeServer**: HTTP or IP telegrams with the same strings.

Feedback needs either the TCP connection on port 23 (one line per change)
or polling `http://<ip>:8091/v1/state` (JSON). The full list of keys and
values is in `PROTOCOL.md`.
