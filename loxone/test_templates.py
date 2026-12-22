#!/usr/bin/env python3
"""Check the Loxone templates against a real device:

- the Virtual HTTP Input recognitions (\\v, \\1, \\sN) applied to /v1/state,
  with the templates' linear scaling;
- the Virtual Output commands (GET), state read back after each one.

    python3 test_templates.py <device-ip>[:<http-port>]
"""

from __future__ import annotations

import json
import re
import sys
import time
import urllib.error
import urllib.request
import xml.etree.ElementTree as ET

ROOT = __file__.rsplit("/", 1)[0]


def recognize(check: str, text: str):
    """Minimal Loxone command recognition: literal prefix, \\sN skip, then \\v or \\1."""
    m = re.match(r"^(.*?)((?:\\s\d+)*)(\\v|\\1)$", check)
    prefix, skips, kind = m.group(1), m.group(2), m.group(3)
    i = text.find(prefix)
    if i < 0:
        return None
    pos = i + len(prefix) + sum(int(n) for n in re.findall(r"\\s(\d+)", skips))
    if kind == "\\1":
        return ord(text[pos])
    num = re.match(r"-?\d+(\.\d+)?", text[pos:])
    return float(num.group(0)) if num else None


def scale(raw, cmd):
    sl, dl, sh, dh = (float(cmd.get(k)) for k in ("SourceValLow", "DestValLow", "SourceValHigh", "DestValHigh"))
    return raw if sh == sl else dl + (raw - sl) * (dh - dl) / (sh - sl)


def main():
    ip = sys.argv[1]
    base = f"http://{ip if ':' in ip else ip + ':8091'}"
    vi = ET.parse(f"{ROOT}/VI_Octavio.xml").getroot()
    vo = ET.parse(f"{ROOT}/VO_Octavio.xml").getroot()

    def inputs():
        text = urllib.request.urlopen(base + "/v1/state").read().decode()
        out = {}
        for cmd in vi.iter("VirtualInHttpCmd"):
            raw = recognize(cmd.get("Check"), text)
            out[cmd.get("Title")] = None if raw is None else round(scale(raw, cmd), 2)
        return out, json.loads(text)

    values, state = inputs()
    print("inputs:", values)
    print("state :", {k: state.get(k) for k in ("power", "volume", "mute", "preset", "source", "night", "health",
                                                 "playback", "input_format", "power_on_volume", "spatial_algorithm",
                                                 "thx_available")})

    outs = {c.get("Title"): c for c in vo.iter("VirtualOutCmd")}

    last = dict(values)

    def press(title, on=True, v=None):
        cmd = outs[title].get("CmdOn" if on else "CmdOff")
        if v is not None:
            cmd = cmd.replace("<v>", str(v))
        try:
            code = urllib.request.urlopen(base + cmd).status
        except urllib.error.HTTPError as e:  # refused (standby, input without playback...)
            code = e.code
        time.sleep(1)
        now = inputs()[0]
        changed = {k: x for k, x in now.items() if last.get(k) != x}
        last.update(now)
        print(f"{title:22s} {'on ' if on else 'off'} {v if v is not None else '':<5} HTTP {code} → changed", changed)

    volume = state["volume"]
    press("Volume", v="30.0")  # Loxone may send analog values with a decimal
    press("Volume up")
    press("Volume down")
    press("Mute")
    press("Mute", on=False)
    press("Preset", v=1)
    press("Preset", v=2)
    press("Night mode")
    press("Night mode", on=False)
    press("Room calibration", on=False)
    press("Room calibration")
    press("Play/Pause")  # refused (503) on a physical input
    press("Play/Pause")
    press("Maximum volume", v="80.0")
    press("Volume on startup", v=25)
    press("Keep previous volume")
    press("Maximum volume", v=100)
    press("Preset at startup", v="1.0")
    press("No preset at startup")
    press("Preset for RCA 1", v=2)
    press("Preset for Optical", v=2)  # clears RCA 1
    press("No preset for Optical")
    if state.get("thx_available") == "yes":
        press("THX Spatial Audio")
        press("THX Spatial Audio", on=False)
    press("Input RCA 1")
    press("Input RCA 2")
    press("Volume", v=volume)


if __name__ == "__main__" and len(sys.argv) == 2:
    main()


def udp_test(ip: str, me: str):
    """Real time: set udp_push to this machine, apply VIU checks to each datagram."""
    import socket

    viu = ET.parse(f"{ROOT}/VIU_Octavio.xml").getroot()
    cmds = list(viu.iter("VirtualInUdpCmd"))
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    sock.bind(("", 7000))
    sock.settimeout(0.3)
    base = f"http://{ip if ':' in ip else ip + ':8091'}/v1/cmd/"
    values: dict[str, float] = {}

    def drain(seconds):
        end = time.time() + seconds
        while time.time() < end:
            try:
                data, _ = sock.recvfrom(512)
            except socket.timeout:
                continue
            text = data.decode()
            for cmd in cmds:
                raw = recognize(cmd.get("Check"), text)
                if raw is not None:
                    values[cmd.get("Title")] = round(scale(raw, cmd), 2)

    urllib.request.urlopen(base + f"udp_push/{me}:7000")
    drain(2)
    print("UDP état complet :", values)
    volume = values.get("Volume", 38)
    for path, label in (("volume/30", "volume 30"), ("mute/on", "mute on"), ("mute/off", "mute off"),
                        ("preset/1", "preset 1"), ("preset/2", "preset 2"),
                        ("room_eq/off", "room EQ off"), ("room_eq/on", "room EQ on"),
                        ("max_volume/80", "max 80"), ("max_volume/100", "max 100"),
                        ("power_on_volume/25", "startup vol 25"), ("power_on_volume/last", "startup vol last"),
                        ("boot_preset/3", "startup 3"), ("boot_preset/none", "startup none"),
                        ("auto_preset_usbc/1", "USB-C 1"), ("auto_preset_usbc/none", "USB-C none"),
                        ("source/aux1", "RCA 1"),
                        ("source/aux2", "RCA 2"), (f"volume/{int(volume)}", "volume restauré")):
        before = dict(values)
        urllib.request.urlopen(base + path)
        drain(1.2)
        print(f"UDP après {label:16s}:", {k: x for k, x in values.items() if before.get(k) != x})
    urllib.request.urlopen(base + "udp_push/off")


if __name__ == "__main__" and len(sys.argv) > 2:
    udp_test(sys.argv[1], sys.argv[2])
