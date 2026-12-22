#!/usr/bin/env python3
"""Play a Savant profile's actions against a real device and decode the
replies with its status messages (prefix constant + data / data_map).

    python3 test_profile.py octavio_bridge.xml 192.168.1.50 [port]

This checks the command strings and the status parsing as written in the
profile; it does not emulate Blueprint itself.
"""

from __future__ import annotations

import socket
import sys
import time
import xml.etree.ElementTree as ET


def load(path):
    root = ET.parse(path).getroot()
    ip = root.find("control_interfaces/ip")
    postfix = bytes.fromhex(ip.find("send_postfix").text)
    actions = {a.get("name"): a for a in root.iter("action")}
    statuses = []
    for sm in root.iter("status_message"):
        prefix = sm.find("constant").text
        data = sm.find("data")
        dmap = data.find("data_map")
        if dmap is not None:
            mapping = {m.get("key"): (m.find("update").get("state"), m.find("update").text) for m in dmap}
            statuses.append((prefix, mapping, None))
        else:
            statuses.append((prefix, None, data.find("update").get("state")))
    return postfix, actions, statuses


def command_bytes(action, args):
    out = []
    for command in action.iter("command"):
        text = command.find("command_string").text or ""
        plist = command.find("parameter_list")
        if plist is not None:
            for param in plist:
                text += str(args[param.get("action_argument")]) if param.get("action_argument") else (param.text or "")
        out.append(text)
    return out


def main():
    path, host = sys.argv[1], sys.argv[2]
    port = int(sys.argv[3]) if len(sys.argv) > 3 else 23
    postfix, actions, statuses = load(path)
    state: dict[str, str] = {}
    sock = socket.create_connection((host, port), timeout=0.2)
    buf = b""

    def pump(seconds):
        nonlocal buf
        end = time.time() + seconds
        while time.time() < end:
            try:
                chunk = sock.recv(4096)
            except socket.timeout:
                continue
            buf += chunk
            while b"\r\n" in buf:
                line, buf = buf.split(b"\r\n", 1)
                text = line.decode("mac_roman")
                for prefix, mapping, plain_state in statuses:
                    if text.startswith(prefix):
                        value = text[len(prefix):]
                        if mapping is not None:
                            if value in mapping:
                                state[mapping[value][0]] = mapping[value][1]
                        else:
                            state[plain_state] = value

    def run(name, wait=1.2, keys=None, **args):
        for text in command_bytes(actions[name], args):
            sock.sendall(text.encode() + postfix)
        pump(wait)
        shown = {k: state.get(k) for k in keys} if keys else dict(sorted(state.items()))
        print(f"{name:22s} {args or ''} → {shown}")

    pump(1.5)
    print("initial state", dict(sorted(state.items())))
    volume = state.get("CurrentVolume", "38")
    run("RefreshState")
    media = ["CurrentPlayback", "CurrentMediaTitle", "CurrentMediaArtist"]
    run("Pause", keys=media)  # streaming only: before any input selection
    run("PlayPause", keys=media)
    run("NextTrack", keys=media)
    run("SetVolume", VolumeValue=30)
    run("IncreaseVolume")
    run("DecreaseVolume")
    run("MuteOn")
    run("MuteOff")
    run("MuteToggle")
    run("MuteToggle")
    if "SelectPreset1" in actions:
        run("SelectPreset1")
        run("SelectPreset", Preset=2)
        run("NightModeToggle")
        run("NightModeOff")
        run("SelectInput", InputName="aux1")
        run("SelectInput", InputName="aux2")
    settings = ["CurrentMaxVolume", "CurrentPowerOnVolume"]
    if "SelectPreset1" in actions:
        settings += ["CurrentBootPreset", "CurrentAutoPresetOptical", "CurrentAutoPresetStreaming"]
    run("SetMaxVolume", keys=settings, MaxVolume=80)
    run("SetPowerOnVolume", keys=settings, PowerOnVolume=25)
    run("SetPowerOnVolume", keys=settings, PowerOnVolume="last")
    if "SelectPreset1" in actions:
        run("SetBootPreset", keys=settings, Preset=1)
        run("SetAutoPresetOptical", keys=settings, Preset=2)
        run("SetBootPreset", keys=settings, Preset="none")
        run("SetAutoPresetOptical", keys=settings, Preset="none")
        algo = ["CurrentSpatialAlgorithm", "ThxAvailable", "CurrentInputFormat"]
        run("SpatialAlgorithmTHX", wait=8, keys=algo)
        run("SpatialAlgorithmIRCAM", wait=8, keys=algo)
    run("SetMaxVolume", keys=settings, MaxVolume=100)
    run("Ping")
    run("SetVolume", VolumeValue=volume)


if __name__ == "__main__":
    main()
