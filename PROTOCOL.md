# Octavio Bridge and StreamG2 — IP Control Protocol v1

Revision 1.1 — API version `1.1`

This document specifies the local IP control interface of the **Octavio
Bridge** sound processor and of the **Octavio StreamG2** streamer. It is
intended for integrators and for developers of remote-control and
home-automation drivers (AVA, Home Assistant, Unfolded Circle, Sofabaton,
Control4, Crestron, Savant, RTI…).

The interface exposes one command model, available through three
transports:

| Transport | Port | Best for |
|---|---|---|
| HTTP + JSON (REST, plus one-URL commands) | TCP 8091 | webhooks, "button → URL" remotes, scripts |
| WebSocket event stream | TCP 8091, path `/v1/events` | apps and drivers that want live state |
| Line-based text over TCP | TCP 23 | control systems ("send string" / generic TCP drivers) |

All transports operate on the same state: a change made through any of
them (or with the Octavio app, or the remote and the physical controls) is reported on
all of them.

---

## 1. Discovery

The device announces itself with mDNS / DNS-SD on the local network:

| Service type | Port | Use |
|---|---|---|
| `_octavio-ctrl._tcp` | 23 | text protocol |
| `_http._tcp` | 8091 | HTTP API |

Both services carry the same TXT record:

| Key | Example | Meaning |
|---|---|---|
| `model` | `bridge`, `streamg2` | product model |
| `api` | `1` | major API version |
| `path` | `/v1` | HTTP base path |
| `id` | `5d85f1b6-…` | unique device identifier (serial number, or MAC address) |
| `manufacturer` | `Octavio` | |

The instance name is the user-given device name followed by the last four
hex digits of the MAC address, for example `Living Room (e378)`. Use the
`id` TXT value, not the name or the IP address, to recognise a device
across reboots and DHCP changes.

The device also announces itself with **SDDP** (UDP 239.255.255.250:1902),
so that it appears in the Discovered tab of Control4 Composer. Type
`octavio:receiver:Bridge` or `octavio:receiver:StreamG2`, driver
`octavio_bridge.c4z` or `octavio_streamg2.c4z`.

Discovery is a convenience: you can always connect to the device's IP
address directly. A DHCP reservation is recommended for control systems.

---

## 2. Command model

The device state is a flat set of **keys**. Every key can be read; every
key can be written with discrete values. `toggle` is offered in addition,
never instead.

| Key | Write values | Read values | Notes |
|---|---|---|---|
| `power` | `on`, `standby`, `toggle` (`off` = alias of `standby`) | `on`, `standby` | |
| `volume` | integer `0`–`100`, `up`, `down` | integer `0`–`100` | `up`/`down` move by 2 |
| `mute` | `on`, `off`, `toggle` | `on`, `off` | |
| `source` | `spdif`, `aux1`, `aux2`, `usbc` | same, plus `stream` | see below |
| `preset` | `1`, `2`, `3` | `1`, `2`, `3`, `custom` | see below |
| `spatial` | `on`, `off`, `toggle` | `on`, `off` | spatial (virtual surround) processing |
| `night` | `on`, `off`, `toggle` | `on`, `off` | night mode (dynamic range compression) |
| `loudness` | `on`, `off`, `toggle` | `on`, `off` | |

**Products.** The StreamG2 has no physical inputs, presets or sound
processing settings. On a StreamG2, only `power`, `volume`, `mute`,
`playback`, `media_*`, `max_volume`, `power_on_volume`, `health` and `udp_push` exist; `info`
lists them, and any other key answers `unknown_key`. `info` has no
`sources` or `presets` on a StreamG2.

Keys added in API 1.1:

| Key | Write values | Read values | Notes |
|---|---|---|---|
| `playback` | `play`, `pause`, `toggle`, `next`, `previous` | `playing`, `paused`, `stopped` | streaming only, see below |
| `media_title` | — | text | read-only, now playing |
| `media_artist` | — | text | read-only |
| `media_album` | — | text | read-only |
| `media_artwork` | — | URL | read-only, cover art as given by the streaming service |
| `media_service` | — | text | read-only, identifier of the input or streaming service (e.g. `spdif`) |
| `input_format` | — | `none`, `pcm`, `ac3`, `ac3_stereo` | read-only, see below |
| `max_volume` | integer `0`–`100` | same | volume ceiling |
| `power_on_volume` | `last`, integer `0`–`100` | same, plus `limit` | volume applied when the device wakes up |
| `boot_preset` | `1`, `2`, `3`, `none` | same | preset loaded at power-up |
| `auto_preset_spdif` | `1`, `2`, `3`, `none` | same | preset applied when this input is selected |
| `auto_preset_aux1` | `1`, `2`, `3`, `none` | same | |
| `auto_preset_aux2` | `1`, `2`, `3`, `none` | same | |
| `auto_preset_usbc` | `1`, `2`, `3`, `none` | same | |
| `auto_preset_stream` | `1`, `2`, `3`, `none` | same | any network or Bluetooth streaming |
| `room_eq` | `on`, `off`, `toggle` | `on`, `off` | room correction measured by the Octavio app |
| `health` | — | `ok`, `fault` | read-only; `fault` while an internal subsystem does not answer |
| `udp_push` | `<ipv4>:<port>`, `off` | same | UDP copies of state changes, see 8.6 |
| `spatial_algorithm` | `ircam`, `thx` | same | spatial engine of the active preset (API 1.3), see below |
| `thx_available` | — | `yes`, `no` | read-only; `thx` can be selected only when `yes` (API 1.3) |

Writing a read-only key returns a `read_only` error.

Keys and values are case-insensitive on input and always lower-case on
output. Integer values may also be written with a zero decimal part (`42.0`). Any value outside the lists above is rejected with an
`invalid_value` error and nothing is sent to the device.

**Sources.**

| Value | Input |
|---|---|
| `spdif` | Optical |
| `aux1` | RCA 1 |
| `aux2` | RCA 2 |
| `usbc` | USB-C |
| `stream` | read-only: network streaming (AirPlay, Google Cast, Spotify Connect…) or no physical input selected |

`stream` cannot be selected: streaming starts when a phone or a streaming
app starts playing to the Bridge.

**Presets.** The Bridge stores three user presets (names such as "Cinema"
are listed by `info`). `preset` reads `custom` when no stored preset is
active. Since API 1.1, `info` also gives the icon chosen for each preset in
the Octavio app, one of: `movie`, `music`, `television`, `popcorn`,
`microphone`, `speaking_head`, `soccer`, `racing_car`, `esports`, `coffee`,
`celebration`, `bunny`, `gamepad`, `guitar`, `vinyl`, `podcast`, `spa`,
`disco_ball`. Names and icons can change at any time from the app: read
`info` again periodically.

**Persistence.** Settings changed through this interface are saved exactly
as when they are changed from the Octavio app, and survive a power cycle.
`spatial` and `spatial_algorithm` are saved into the active preset, which
stays active: selecting that preset later restores them. `night`, `loudness`, `room_eq`, `boot_preset`,
`auto_preset_*`, `max_volume` and `power_on_volume` are device-wide
settings. Selecting a preset loads its stored settings (for example its
`spatial` value) and does not modify it.

**Playback.** `playback` controls network streaming (AirPlay, Google Cast,
Spotify Connect, Bluetooth…). On a physical input (`spdif`, `aux1`, `aux2`,
`usbc`) it is refused with `unavailable`. `play` and `pause` do nothing if
the player is already in that state. The `media_*` keys are `null` when the
service gives no such information (always the case on physical inputs,
except `media_service`).

**Input format.** On the optical input, `input_format` reports the signal
received: `pcm`, `ac3` (multichannel), `ac3_stereo`, or `none` when no
signal is present. Other inputs and streaming always read `pcm` while
playing, `none` otherwise.

**Spatial algorithm.** `ircam` is StereoToSpatial by IRCAM, available on
every Harmony Bridge; `thx` is THX Spatial Audio, available only where
`thx_available` reads `yes` (otherwise it is refused with `unavailable`).
Show the choice to the user only in that case. Switching reloads the
audio engine: the command answers after a few seconds, during which sound
is briefly interrupted.

**Automatic presets.** Each preset can be tied to at most one source and
each source to at most one preset. Setting `auto_preset_aux1 1` therefore
also clears the source previously tied to preset 1, and clears the preset
previously tied to `aux1`.

**Power-on volume.** `last` restores the volume used before standby; a
number applies that fixed volume. `limit` (read-only) means a min/max range
was set in the Octavio app.

**Room correction.** `room_eq` is device-wide and saved. It has no
audible effect if no room calibration was made with the Octavio app.

**Unknown values.** Right after boot, or if an internal subsystem does not
answer, a key may be momentarily unknown. It reads as `null` in JSON and
`unknown` in the text protocol.

**Volume up/down** change the level by 2 steps. Rapid repeated presses are
accumulated, so holding a button gives a regular ramp.

**Mute.** `mute on` silences every input without changing `volume`. It is
the same mute as the one of the device remote, shown on the device display,
and it stays on through standby and power cycles. Any volume command
(`up`, `down` or a level) also unmutes, as on the remote.

**Standby.**

- `power on` wakes the device; `power standby` puts it in network standby
  (it stays reachable on the network).
- `source` and `preset` commands wake the device automatically, then apply
  (this can take several seconds): one "Cinema" button can do everything.
- `volume`, `mute`, `spatial`, `night`, `loudness`, `playback`,
  `boot_preset`, `auto_preset_*` and `room_eq` are refused in standby with
  a `standby` error. Send `power on` first. `max_volume` and
  `power_on_volume` are accepted in standby.

**Acknowledgement vs. confirmation.** A successful reply means the device
accepted the command and returns the state read back afterwards. The
authoritative confirmation of any change is the state event (WebSocket or
text protocol). Some changes, notably `source`, may take a moment to be
reflected in the state.

---

## 3. HTTP API

Base URL: `http://<device-ip>:8091/v1`. Plain HTTP on the local network.
Responses are `application/json`.

### 3.1 Endpoints

| Method | Path | Purpose |
|---|---|---|
| `GET` | `/v1/info` | device identity, API version, keys and allowed values, source and preset names |
| `GET` | `/v1/state` | full current state |
| `GET` | `/v1/<key>` | one key |
| `PUT` | `/v1/<key>` | set a key, body `{"value": …}` |
| `POST` | `/v1/<key>` | same as `PUT`, for clients that cannot send `PUT` |
| `GET` | `/v1/cmd/<key>/<value>` | command as a single URL (remotes, webhooks) |
| `GET` | `/v1/events` | WebSocket upgrade (section 4) |

`GET /v1/cmd/…` URLs have side effects. They exist for remotes and
webhook senders that can only open a URL. Prefer `PUT` when your client
supports it. The installer can disable them on the device.

### 3.2 Reading

```sh
curl http://192.168.1.50:8091/v1/state
```
```json
{"power":"on","volume":35,"mute":"off","source":"spdif","preset":"2",
 "spatial":"on","night":"off","loudness":"off","playback":"playing", …}
```

`volume`, `max_volume` and a numeric `power_on_volume` are JSON numbers;
every other value is a JSON string (`preset` included: `"2"`). Unknown values are `null`. Field order is not
significant.

```sh
curl http://192.168.1.50:8091/v1/volume
```
```json
{"key":"volume","value":35}
```

```sh
curl http://192.168.1.50:8091/v1/info
```
```json
{
  "api": "1", "api_version": "1.1",
  "service": "octavio-ctrld", "service_version": "1.1.0",
  "manufacturer": "Octavio", "model": "bridge",
  "name": "Living Room", "serial": "5d85f1b6-…", "mac": "50:1E:2D:6A:E3:78",
  "firmware": "304.60.86.0x3d6c47a",
  "keys": [
    {"key":"power","write":["on","standby","off","toggle"],"read":["on","standby"]},
    {"key":"volume","write":["0..100","up","down"],"range":[0,100,2]},
    {"key":"mute","write":["on","off","toggle"],"read":["on","off"]},
    {"key":"source","write":["spdif","aux1","aux2","usbc"],"read":["spdif","aux1","aux2","usbc","stream"]},
    {"key":"preset","write":["1","2","3"],"read":["1","2","3","custom"]},
    {"key":"spatial","write":["on","off","toggle"],"read":["on","off"]},
    {"key":"night","write":["on","off","toggle"],"read":["on","off"]},
    {"key":"loudness","write":["on","off","toggle"],"read":["on","off"]},
    {"key":"media_title","read":["text"]},
    …
  ],
  "sources": [{"id":"spdif","name":"Optical"},{"id":"aux1","name":"RCA 1"},
              {"id":"aux2","name":"RCA 2"},{"id":"usbc","name":"USB-C"}],
  "presets": [{"id":"1","name":"Cinema","icon":"movie"},{"id":"2","name":"Music","icon":"music"},{"id":"3","name":"TV","icon":"television"}],
  "http_port": 8091, "tcp_port": 23, "events": "/v1/events",
  "auth_required": false
}
```

`range` is `[min, max, step of up/down]`. Preset names are chosen by the
user in the Octavio app; display them instead of "Preset 1/2/3".

### 3.3 Writing

```sh
# Canonical form
curl -X PUT -H 'Content-Type: application/json' \
     -d '{"value":"aux1"}' http://192.168.1.50:8091/v1/source
curl -X PUT -d '{"value":42}'   http://192.168.1.50:8091/v1/volume
curl -X PUT -d '{"value":"up"}' http://192.168.1.50:8091/v1/volume
curl -X PUT -d '{"value":2}'    http://192.168.1.50:8091/v1/preset

# One-URL form
curl http://192.168.1.50:8091/v1/cmd/power/on
curl http://192.168.1.50:8091/v1/cmd/volume/down
curl http://192.168.1.50:8091/v1/cmd/preset/1
curl http://192.168.1.50:8091/v1/cmd/night/toggle
```

`value` may be a string, an integer, or a boolean (`true` = `on`, `false` =
`off`; for `power`, `false` = `standby`).

Success, HTTP 200, with the resulting state:

```json
{"ok":true,"state":{"power":"on","volume":42,"mute":"off","source":"aux1",
 "preset":"2","spatial":"on","night":"off","loudness":"off"}}
```

### 3.4 Errors

```json
{"ok":false,"error":{"code":"invalid_value","message":"volume expects an integer 0-100, up or down, got \"abc\""}}
```

| HTTP | `code` | Meaning |
|---|---|---|
| 400 | `invalid_value` | value not allowed for this key, or malformed body |
| 401 | `unauthorized` | token missing or wrong (section 6) |
| 404 | `unknown_key` | key does not exist |
| 405 | `read_only` | the key cannot be written (API 1.1) |
| 404 | `not_found` | unknown endpoint |
| 409 | `standby` | device in standby; send `power on` first |
| 502 | `failed` | the device did not accept or confirm the command |
| 503 | `unavailable` | the function is unavailable: device starting, internal link down, too many clients, or not enabled on this device |
| 504 | `failed` | command timed out |

`code` values are stable and are the field to test; `message` is
human-readable and may change.

---

## 4. WebSocket events

`GET ws://<device-ip>:8091/v1/events` (RFC 6455, version 13; append
`?token=…` if authentication is enabled).

1. On connection, the server sends the full state:
   ```json
   {"state":{"power":"on","volume":35,"mute":"off","source":"spdif","preset":"2","spatial":"on","night":"off","loudness":"off"}}
   ```
2. Then one text message per change:
   ```json
   {"key":"volume","value":36}
   {"key":"spatial","value":"off"}
   ```

Changes are sent only when a value actually changes, whatever caused it
(this API, the Octavio app, the remote control). The server sends a
WebSocket ping every 30 s and closes connections that stay silent for
75 s (standard clients answer pings automatically). Messages sent by the
client are ignored: send commands over HTTP. Up to 16 simultaneous event
clients are accepted. If the connection drops, reconnect: the first
message gives you the full state again.

---

## 5. Text protocol (TCP port 23)

A line-based ASCII protocol in the style of AV processor control
protocols, for control systems that send strings over a raw TCP socket.

- **Input** lines end with CR, LF or CRLF (all accepted). A CR alone ends
  the line immediately.
- **Output** lines always end with CRLF.
- Keys and values are case-insensitive on input; output is lower-case.
- Several clients may be connected at once (up to 16). Every state change
  is sent to **all** connected clients.
- On connection the server sends the full state (one line per key, in the
  order of section 2). No banner.
- Maximum line length: 255 characters.

### 5.1 Grammar

| Send | Reply |
|---|---|
| `<key> <value>` | `<key> <resulting value>` |
| `<key> ?` | `<key> <current value>` |
| `state ?` | one `<key> <value>` line per key |
| `info ?` | `info <field> <value>` lines |
| `ping` | `pong` |
| `auth <token>` | `auth ok` (section 6) |
| anything invalid | `error <code> <message>` |

A reply and a change notification have exactly the same syntax, so a
driver can feed every received line to a single parser.

### 5.2 Example session

```
→ (connect)
← power on
← volume 35
← mute off
← source spdif
← preset 2
← spatial on
← night off
← loudness off
← playback playing
  … (one line per key)
→ volume up
← volume 37
→ preset 1
← preset 1
← spatial off
→ volume 120
← error invalid_value volume expects an integer 0-100, up or down, got "120"
→ ping
← pong
                       (someone changes the volume with the app)
← volume 30
```

When a command changes other keys too (here, preset 1 has spatial off),
those changes follow as notifications. Each line is sent once: the client
that sent the command does not receive the same line twice.

`info ?` returns, for example:

```
info api 1.1
info model bridge
info manufacturer Octavio
info name Living Room
info serial 5d85f1b6-…
info firmware 304.60.86.0x3d6c47a
info version 1.1.0
info keys power,volume,mute,source,preset,spatial,night,loudness,playback,…
info sources spdif,aux1,aux2,usbc
info preset1 Cinema
info preset1_icon movie
info preset2 Music
info preset3 TV
```

### 5.3 Errors

`error <code> <message>`, where `<code>` is one of the codes of section
3.4 (`invalid_value`, `unknown_key`, `unauthorized`, `standby`, `failed`,
`unavailable`). Match on the second word; the message is free text.

### 5.4 Driver recommendations

- Keep one persistent connection; on disconnection, reconnect after a few
  seconds and rely on the state dump to resynchronise.
- Send `ping` every 30–60 s if your platform needs to detect dead links.
- Send one command per line; there is no need to wait between commands,
  they are executed in order.
- Use discrete commands for macros and scenes (`power on`, `source spdif`,
  `preset 1`); keep `toggle` for single-button remotes.

---

## 6. Authentication

Authentication is **disabled by default**: any device on the local network
can control the device, like most AV equipment. The owner or the installer
can enable a password (token) in the Octavio app: Settings → Advanced
settings → Home automation → Protect with a password. The app generates the
token and displays it; enter it in your control system. When enabled, every
request must carry it:

| Transport | How |
|---|---|
| HTTP | header `Authorization: Bearer <token>`, or query parameter `?token=<token>` (for remotes and webhooks that cannot set headers) |
| WebSocket | same as HTTP, on the upgrade request |
| Text | send `auth <token>` first; until then, every command except `ping` returns `error unauthorized`, and no state is sent |

```sh
curl -H 'Authorization: Bearer s3cret' http://192.168.1.50:8091/v1/state
curl 'http://192.168.1.50:8091/v1/cmd/power/on?token=s3cret'
```

`GET /v1/info` stays readable without the token and reports
`"auth_required": true|false`, so a driver can tell the user that a token is
needed. The Roku compatibility (section 8.2.1) is switched off
while a token is set. Traffic is not
encrypted: the token protects against accidental or casual control on the
LAN, not against an attacker able to capture network traffic.

---

## 7. Versioning and compatibility

- The major version is in the URL (`/v1`) and in the mDNS TXT record
  (`api=1`). The full version (`1.3`) is reported by `info`.
- Version 1 evolves **append-only**: new keys, new values, new
  endpoints and new `info` fields may be added; an existing key never
  changes meaning, an existing value is never removed or renamed, an
  error code never changes meaning.
- Clients must therefore ignore unknown JSON fields, unknown keys in the
  state, and unknown lines or keys in the text protocol.
- A change that cannot follow these rules would be published as `/v2`,
  with `/v1` kept alongside.

---

## 8. Integration examples

Replace `192.168.1.50` with the Bridge's address.

### 8.1 AVA Cinema Remote (webhooks)

AVA OS can send HTTP webhooks from Custom UI buttons and from Flows. Use
the one-URL form, method `GET`:

| Button | Webhook URL |
|---|---|
| Power on | `http://192.168.1.50:8091/v1/cmd/power/on` |
| Standby | `http://192.168.1.50:8091/v1/cmd/power/standby` |
| Volume + | `http://192.168.1.50:8091/v1/cmd/volume/up` |
| Volume − | `http://192.168.1.50:8091/v1/cmd/volume/down` |
| Mute | `http://192.168.1.50:8091/v1/cmd/mute/toggle` |
| TV (optical) | `http://192.168.1.50:8091/v1/cmd/source/spdif` |
| Cinema preset | `http://192.168.1.50:8091/v1/cmd/preset/1` |
| Night mode | `http://192.168.1.50:8091/v1/cmd/night/toggle` |

A "Watch TV" button can chain `source/spdif` then `preset/1`: the source
command also wakes the Bridge. With a token, append `?token=…`. On AVA
versions that support `PUT` webhooks, the canonical form also works
(`PUT /v1/volume`, body `{"value":"up"}`, header
`Content-Type: application/json`).

### 8.2 Sofabaton (X1S, X2) and other Wi-Fi remotes

Create a Wi-Fi / IP device with HTTP `GET` commands, one URL per button,
using the same URLs as in 8.1. Discrete commands (`power/on`,
`power/standby`, `source/aux1`) suit activities; `toggle` suits a single
button.

### 8.2.1 Logitech Harmony with a Hub (and Sofabaton): Roku compatibility

Logitech Harmony remotes with a Hub (Elite, Companion, Ultimate, Smart
Control…) cannot send free HTTP commands, but they discover and control
Roku players on the network. The device can present itself as one. Harmony
models without a Hub are infrared only and cannot control the device.

This compatibility is **on by default**. The device answers UPnP/SSDP
searches (`roku:ecp`) and accepts the Roku External Control Protocol on TCP
port 8060.

**Setup.** Scan for Wi-Fi devices in the
Harmony app (remote, Hub and device on the same network). The device appears
as a Roku named `OCTAVIO` plus six characters. Then assign its commands to
the buttons of your activities. Sofabaton remotes find it the same way,
among the Roku devices.

| Roku command | Action | Roku command | Action |
|---|---|---|---|
| Home (or PowerOn) | power on | PowerOff | standby |
| Up (or VolumeUp) | volume up | Down (or VolumeDown) | volume down |
| Select (or VolumeMute) | mute on/off | Play | play/pause (streaming only) |
| Left | preset 1 | Right | preset 2 |
| Enter | preset 3 | Search | night mode on/off |
| Rev | optical input | Fwd | RCA 1 input |
| InstantReplay | RCA 2 input | Info | USB-C input |
| Back | spatial mode on/off | BackSpace | loudness on/off |

Presets and inputs are also listed as Roku channels, for remotes that can
launch them. On the StreamG2, commands it does not have are ignored. Holding
a volume button repeats it if the remote sends key-down and key-up events.
There is no state feedback on the remote.

**Security.** The Roku protocol has no authentication, so the
compatibility is **switched off while a password protects the IP control**,
and comes back when the password is removed. Requests from outside the local
network and from web pages are refused.

### 8.3 Home Assistant

Use the **Octavio integration**
(<https://github.com/Octavio-Tech-Official/octavio-home-assistant>, installable with
HACS): it discovers the device, exposes every key as entities (media player,
preset buttons with their icons, switches, selects) and follows changes
instantly through the WebSocket stream.

Without the integration, the REST and RESTful command integrations of Home
Assistant are enough for simple needs. `configuration.yaml`:

```yaml
rest_command:
  bridge_command:
    url: "http://192.168.1.50:8091/v1/{{ key }}"
    method: put
    content_type: "application/json"
    payload: '{"value": "{{ value }}"}'

rest:
  - resource: "http://192.168.1.50:8091/v1/state"
    scan_interval: 10
    sensor:
      - name: "Bridge volume"
        value_template: "{{ value_json.volume }}"
      - name: "Bridge source"
        value_template: "{{ value_json.source }}"
      - name: "Bridge preset"
        value_template: "{{ value_json.preset }}"
    binary_sensor:
      - name: "Bridge power"
        value_template: "{{ value_json.power == 'on' }}"
```

Script or automation action:

```yaml
action: rest_command.bridge_command
data:
  key: source
  value: spdif
```

### 8.4 Control4, Savant (dedicated drivers) and generic TCP drivers

Dedicated two-way drivers are available
(<https://github.com/Octavio-Tech-Official/octavio-pro-drivers>):

- **Control4**: `octavio_bridge.c4z` and `octavio_streamg2.c4z`, receiver
  proxy with inputs, presets as surround modes, programming commands,
  variables and events.
- **Savant**: component profiles `octavio_bridge.xml` and
  `octavio_streamg2.xml` for the Blueprint component library.
- **RTI**: `octavio.rtidriver` for Integration Designer, plus settings for
  RTI's Two-Way Strings driver.
- **Crestron**: a SIMPL+ module for SIMPL Windows programs.
- **Q-SYS**: `Octavio.qplug`.

Each of them also covers the playback controls and the settings: maximum
volume, volume at startup, preset at startup, preset per input, optical
input format and spatial algorithm.

With a generic TCP command driver instead:

- Address: the Bridge's IP; port `23`; protocol TCP.
- Line terminator: `\r` (carriage return).
- Commands:

| Function | String |
|---|---|
| Power on | `power on\r` |
| Standby | `power standby\r` |
| Volume up / down | `volume up\r` / `volume down\r` |
| Set volume | `volume 40\r` |
| Mute toggle | `mute toggle\r` |
| Optical input | `source spdif\r` |
| Preset 1 | `preset 1\r` |
| Night on / off | `night on\r` / `night off\r` |

If your driver can parse incoming data, each received line has the form
`<key> <value>`. The same strings work with the generic TCP or "send
string" facilities of Crestron, Savant, RTI, URC and similar systems.

A quick manual test from a computer:

```sh
nc 192.168.1.50 23
```

### 8.5 Unfolded Circle Remote Two and Remote 3

Install the **Octavio driver**
(<https://github.com/Octavio-Tech-Official/octavio-unfolded-circle>) as a custom
integration. It discovers the device and provides a media player (with
input and preset on the Bridge), preset buttons, switches, the settings
(maximum volume, volume at startup, preset at startup and per input,
optical input format, spatial algorithm), and simple commands
(`PRESET_1`…, `NIGHT_MODE_TOGGLE`…) to map to physical buttons.

### 8.6 UDP copies of state changes

For systems that listen on a UDP port rather than keep a TCP connection
(Loxone Miniserver), the device can send every state change as a UDP
datagram: `octavio <key> <value>` followed by CRLF, e.g. `octavio volume 42`,
plus the full state every 60 seconds and right after the destination is set.
Set the destination once, it is kept across restarts:

```
http://<device-ip>:8091/v1/cmd/udp_push/192.168.1.20:7000
http://<device-ip>:8091/v1/cmd/udp_push/off
```

`udp_push` is a regular key (read it with `GET /v1/udp_push`).

### 8.7 KNX and Loxone

Ready-made material is in the same repository
(<https://github.com/Octavio-Tech-Official/octavio-pro-drivers>): Lua scripts for the
LogicMachine and Wiser for KNX gateways (commands and real-time status, with
a group address and DPT table), and Loxone Config templates (Virtual Output
and Virtual HTTP Input).

---

## 9. Limits

- Up to 16 text clients and 16 WebSocket clients at the same time.
- No limit is enforced on the command rate, but commands are executed one
  at a time; a long command (waking from standby) delays the ones behind
  it.
- The interface is local only; it is not reachable from the internet.

## Revision history

| Revision | API | Changes |
|---|---|---|
| 1.0 | 1.0 | First publication: power, volume, mute, source, preset, spatial, night, loudness; HTTP, WebSocket, text TCP; mDNS discovery; optional token. |
| 1.1 | 1.1 | StreamG2 support (`model` `streamg2`, reduced key set); preset icons in `info`; playback, now-playing metadata (`media_*`), `input_format`, `max_volume`, `power_on_volume`, `boot_preset`, `auto_preset_*`, `room_eq`, `health`, `udp_push`; error `read_only`. |
| 1.3 | 1.3 | `spatial_algorithm` and `thx_available`. |
