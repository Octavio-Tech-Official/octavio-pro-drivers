#!/usr/bin/env python3
"""Generate the Loxone Config templates:

- VO_Octavio.xml: Virtual Output (HTTP commands, port 8091)
- VI_Octavio.xml: Virtual HTTP Input (polls /v1/state)
- VIU_Octavio.xml: Virtual UDP Input (real time, needs udp_push on the product)

Format taken from templates of the Loxone Library; Loxone publishes no schema.
"""

from __future__ import annotations

import pathlib
from xml.sax.saxutils import quoteattr

ROOT = pathlib.Path(__file__).parent
HINT = "Replace the IP address with the product's (DHCP reservation recommended)."
AUTO_PRESET_SOURCES = (("spdif", "Optical"), ("aux1", "RCA 1"), ("aux2", "RCA 2"), ("usbc", "USB-C"),
                       ("stream", "Streaming"))

# Title, CmdOn, CmdOff, analog, hint
OUTPUTS = [
    ("Power", "/v1/cmd/power/on", "/v1/cmd/power/standby", False, "On / standby"),
    ("Volume", "/v1/cmd/volume/<v>", "", True, "0-100"),
    ("Volume up", "/v1/cmd/volume/up", "", False, "+2 per pulse"),
    ("Volume down", "/v1/cmd/volume/down", "", False, "-2 per pulse"),
    ("Mute", "/v1/cmd/mute/on", "/v1/cmd/mute/off", False, ""),
    ("Play/Pause", "/v1/cmd/playback/toggle", "", False, "Streaming only"),
    ("Next", "/v1/cmd/playback/next", "", False, "Streaming only"),
    ("Previous", "/v1/cmd/playback/previous", "", False, "Streaming only"),
    ("Input Optical", "/v1/cmd/source/spdif", "", False, "Bridge only"),
    ("Input RCA 1", "/v1/cmd/source/aux1", "", False, "Bridge only"),
    ("Input RCA 2", "/v1/cmd/source/aux2", "", False, "Bridge only"),
    ("Input USB-C", "/v1/cmd/source/usbc", "", False, "Bridge only"),
    ("Preset", "/v1/cmd/preset/<v>", "", True, "1-3, Bridge only"),
    ("Night mode", "/v1/cmd/night/on", "/v1/cmd/night/off", False, "Bridge only"),
    ("Loudness", "/v1/cmd/loudness/on", "/v1/cmd/loudness/off", False, "Bridge only"),
    ("Spatial mode", "/v1/cmd/spatial/on", "/v1/cmd/spatial/off", False, "Bridge only"),
    ("Room calibration", "/v1/cmd/room_eq/on", "/v1/cmd/room_eq/off", False, "Bridge only"),
    ("THX Spatial Audio", "/v1/cmd/spatial_algorithm/thx", "/v1/cmd/spatial_algorithm/ircam", False,
     "Off: StereoToSpatial by IRCAM. Bridge with THX enabled only"),
    ("Maximum volume", "/v1/cmd/max_volume/<v>", "", True, "0-100"),
    ("Volume on startup", "/v1/cmd/power_on_volume/<v>", "", True, "0-100"),
    ("Keep previous volume", "/v1/cmd/power_on_volume/last", "", False, "Startup at the volume before standby"),
    ("Preset at startup", "/v1/cmd/boot_preset/<v>", "", True, "1-3, Bridge only"),
    ("No preset at startup", "/v1/cmd/boot_preset/none", "", False, "Bridge only"),
] + [
    cmd
    for key, name in AUTO_PRESET_SOURCES
    for cmd in (
        (f"Preset for {name}", f"/v1/cmd/auto_preset_{key}/<v>", "", True, "1-3, Bridge only"),
        (f"No preset for {name}", f"/v1/cmd/auto_preset_{key}/none", "", False, "Bridge only"),
    )
]

# Title, Check, source low, dest low, source high, dest high, max, hint.
# "\1" reads one character as its code: on/off and ok/fault differ by a letter.
INPUTS = [
    ("Power", '"power":"\\1', 111, 1, 115, 0, 1, "1 on, 0 standby"),
    ("Volume", '"volume":\\v', 0, 0, 100, 100, 100, "0-100"),
    ("Mute", '"mute":"o\\1', 102, 0, 110, 1, 1, "1 muted"),
    ("Preset", '"preset":"\\v', 0, 0, 3, 3, 3, "1-3, 0 modified settings (Bridge)"),
    ("Input code", '"source":"\\s3\\1', 0, 0, 255, 255, 255,
     "4th letter of the input: 105 Optical, 49 RCA 1, 50 RCA 2, 99 USB-C, 101 streaming (Bridge)"),
    ("Night mode", '"night":"o\\1', 102, 0, 110, 1, 1, "Bridge"),
    ("Loudness", '"loudness":"o\\1', 102, 0, 110, 1, 1, "Bridge"),
    ("Spatial mode", '"spatial":"o\\1', 102, 0, 110, 1, 1, "Bridge"),
    ("Health", '"health":"\\1', 102, 0, 111, 1, 1, "1 ok, 0 fault"),
    ("Playback code", '"playback":"\\s1\\1', 0, 0, 255, 255, 255,
     "2nd letter: 108 playing, 97 paused, 116 stopped"),
    ("Room calibration", '"room_eq":"o\\1', 102, 0, 110, 1, 1, "Bridge"),
    ("Maximum volume", '"max_volume":\\v', 0, 0, 100, 100, 100, "0-100"),
    ("Volume on startup", '"power_on_volume":\\v', 0, 0, 100, 100, 100,
     "0-100 when a fixed volume is set"),
    ("Preset at startup", '"boot_preset":"\\v', 0, 0, 3, 3, 3, "1-3, 0 none (Bridge)"),
    ("Input format code", '"input_format":"\\1', 0, 0, 255, 255, 255,
     "1st letter: 110 no signal, 112 PCM, 97 AC-3 (multichannel or stereo) (Bridge)"),
    ("THX Spatial Audio", '"spatial_algorithm":"\\1', 105, 0, 116, 1, 1, "1 THX, 0 StereoToSpatial by IRCAM (Bridge)"),
    ("THX available", '"thx_available":"\\1', 110, 0, 121, 1, 1, "1 yes (Bridge)"),
] + [
    (f"Preset for {name}", f'"auto_preset_{key}":"\\v', 0, 0, 3, 3, 3, "1-3, 0 none (Bridge)")
    for key, name in AUTO_PRESET_SOURCES
]


# UDP datagrams are "octavio <key> <value>": the prefix anchors each check.
UDP_INPUTS = [
    ("Power", "octavio power \\1", 111, 1, 115, 0, 1, "1 on, 0 standby"),
    ("Volume", "octavio volume \\v", 0, 0, 100, 100, 100, "0-100"),
    ("Mute", "octavio mute o\\1", 102, 0, 110, 1, 1, "1 muted"),
    ("Preset", "octavio preset \\v", 0, 0, 3, 3, 3, "1-3, 0 modified settings (Bridge)"),
    ("Input code", "octavio source \\s3\\1", 0, 0, 255, 255, 255,
     "4th letter of the input: 105 Optical, 49 RCA 1, 50 RCA 2, 99 USB-C, 101 streaming (Bridge)"),
    ("Night mode", "octavio night o\\1", 102, 0, 110, 1, 1, "Bridge"),
    ("Loudness", "octavio loudness o\\1", 102, 0, 110, 1, 1, "Bridge"),
    ("Spatial mode", "octavio spatial o\\1", 102, 0, 110, 1, 1, "Bridge"),
    ("Health", "octavio health \\1", 102, 0, 111, 1, 1, "1 ok, 0 fault"),
    ("Playback code", "octavio playback \\s1\\1", 0, 0, 255, 255, 255,
     "2nd letter: 108 playing, 97 paused, 116 stopped"),
    ("Room calibration", "octavio room_eq o\\1", 102, 0, 110, 1, 1, "Bridge"),
    ("Maximum volume", "octavio max_volume \\v", 0, 0, 100, 100, 100, "0-100"),
    ("Volume on startup", "octavio power_on_volume \\v", 0, 0, 100, 100, 100,
     "0-100 when a fixed volume is set"),
    ("Preset at startup", "octavio boot_preset \\v", 0, 0, 3, 3, 3, "1-3, 0 none (Bridge)"),
    ("Input format code", "octavio input_format \\1", 0, 0, 255, 255, 255,
     "1st letter: 110 no signal, 112 PCM, 97 AC-3 (multichannel or stereo) (Bridge)"),
    ("THX Spatial Audio", "octavio spatial_algorithm \\1", 105, 0, 116, 1, 1, "1 THX, 0 StereoToSpatial by IRCAM (Bridge)"),
    ("THX available", "octavio thx_available \\1", 110, 0, 121, 1, 1, "1 yes (Bridge)"),
] + [
    (f"Preset for {name}", f"octavio auto_preset_{key} \\v", 0, 0, 3, 3, 3, "1-3, 0 none (Bridge)")
    for key, name in AUTO_PRESET_SOURCES
]


def a(value) -> str:
    return quoteattr(str(value))


def virtual_out() -> str:
    cmds = []
    for title, on, off, analog, hint in OUTPUTS:
        on, off = (c and c + "?client=loxone" for c in (on, off))
        cmds.append(
            f"\t<VirtualOutCmd Title={a(title)} Comment=\"\" CmdOnMethod=\"GET\" CmdOffMethod=\"GET\" "
            f"CmdOn={a(on)} CmdOnHTTP=\"\" CmdOnPost=\"\" CmdOff={a(off)} CmdOffHTTP=\"\" CmdOffPost=\"\" "
            f"CmdAnswer=\"\" HintText={a(hint)} Analog={a(str(analog).lower())} Repeat=\"0\" RepeatRate=\"0\"/>"
        )
    return (
        '<?xml version="1.0" encoding="utf-8"?>\n'
        f'<VirtualOut Title="Octavio" Comment="Octavio Bridge / StreamG2" Address="http://192.168.1.50:8091" '
        f'CmdInit="" HintText={a(HINT)} CloseAfterSend="true" CmdSep="">\n'
        '\t<Info templateType="3" minVersion="15000307"/>\n' + "\n".join(cmds) + "\n</VirtualOut>\n"
    )


def virtual_in() -> str:
    cmds = []
    for title, check, sl, dl, sh, dh, mx, hint in INPUTS:
        cmds.append(
            f"\t<VirtualInHttpCmd Title={a(title)} Comment=\"\" Check={a(check)} Signed=\"false\" Analog=\"true\" "
            f"SourceValLow={a(sl)} DestValLow={a(dl)} SourceValHigh={a(sh)} DestValHigh={a(dh)} "
            f"DefVal=\"0\" MinVal=\"0\" MaxVal={a(mx)} Unit=\"&lt;v&gt;\" HintText={a(hint)}/>"
        )
    return (
        '<?xml version="1.0" encoding="utf-8"?>\n'
        f'<VirtualInHttp Title="Octavio status" Comment="Octavio Bridge / StreamG2" '
        f'Address="http://192.168.1.50:8091/v1/state?client=loxone" HintText={a(HINT)} PollingTime="5">\n'
        '\t<Info templateType="2" minVersion="15031213"/>\n' + "\n".join(cmds) + "\n</VirtualInHttp>\n"
    )


def virtual_in_udp() -> str:
    cmds = []
    for title, check, sl, dl, sh, dh, mx, hint in UDP_INPUTS:
        cmds.append(
            f"\t<VirtualInUdpCmd Title={a(title)} Comment={a(hint)} Address=\"\" Check={a(check)} Signed=\"false\" "
            f"Analog=\"true\" SourceValLow={a(sl)} DestValLow={a(dl)} SourceValHigh={a(sh)} DestValHigh={a(dh)} "
            f"DefVal=\"0\" MinVal=\"0\" MaxVal={a(mx)}/>"
        )
    return (
        '<?xml version="1.0" encoding="utf-8"?>\n'
        '<VirtualInUdp Title="Octavio live" Comment="Octavio Bridge / StreamG2 - set udp_push on the product" '
        'Address="192.168.1.50" Port="7000">\n'
        '\t<Info templateType="1" minVersion="15031213"/>\n' + "\n".join(cmds) + "\n</VirtualInUdp>\n"
    )


def main() -> None:
    (ROOT / "VO_Octavio.xml").write_text(virtual_out(), encoding="utf-8")
    (ROOT / "VI_Octavio.xml").write_text(virtual_in(), encoding="utf-8")
    (ROOT / "VIU_Octavio.xml").write_text(virtual_in_udp(), encoding="utf-8")
    print("VO_Octavio.xml VI_Octavio.xml VIU_Octavio.xml")


if __name__ == "__main__":
    main()
