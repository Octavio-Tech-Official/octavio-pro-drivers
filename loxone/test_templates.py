#!/usr/bin/env python3
"""Check the Loxone templates against a real device:

- the Virtual HTTP Input recognitions (\\v, \\1, \\sN) applied to /v1/state,
  with the templates' linear scaling;
- the Virtual Output commands (GET), state read back after each one.

    python3 test_templates.py <device-ip>
"""

from __future__ import annotations

import json
import re
import sys
import time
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
    base = f"http://{ip}:8091"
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
    print("state :", {k: state[k] for k in ("power", "volume", "mute", "preset", "source", "night", "health")})

    outs = {c.get("Title"): c for c in vo.iter("VirtualOutCmd")}

    def press(title, on=True, v=None):
        cmd = outs[title].get("CmdOn" if on else "CmdOff")
        if v is not None:
            cmd = cmd.replace("<v>", str(v))
        code = urllib.request.urlopen(base + cmd).status
        time.sleep(1)
        print(f"{title:14s} {'on ' if on else 'off'} {v if v is not None else '':<5} HTTP {code} →", inputs()[0])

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
    press("Input RCA 1")
    press("Input RCA 2")
    press("Volume", v=volume)


if __name__ == "__main__":
    main()
