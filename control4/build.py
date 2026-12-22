#!/usr/bin/env python3
"""Build the Control4 drivers: dist/octavio_bridge.c4z and dist/octavio_streamg2.c4z.

Both share src/driver.lua; driver.xml is generated per product (the StreamG2
has no inputs and no presets). Keep the .c4z file names stable: Composer
identifies a driver by its file name.
"""

from __future__ import annotations

import datetime
import pathlib
import zipfile
from xml.dom import minidom

ROOT = pathlib.Path(__file__).parent
VERSION = 3  # integer, bump on every release
MODIFIED = datetime.date.today().strftime("%m/%d/%Y") + " 12:00"

INPUTS = [  # id, name, Control4 class
    (3000, "Optical", "DIGITAL_OPTICAL"),
    (3001, "RCA 1", "STEREO"),
    (3002, "RCA 2", "STEREO"),
    (3003, "USB-C", "STEREO"),
]

PRODUCTS = {
    "bridge": {"name": "Octavio Bridge", "model": "Bridge", "inputs": INPUTS, "presets": True},
    "streamg2": {"name": "Octavio StreamG2", "model": "StreamG2", "inputs": [], "presets": False},
}


def connection(cid, name, ctype, consumer, audiosource, classes, proxy=True, ports=""):
    binding = ' proxybindingid="5001"' if proxy else ""
    cls = "".join(f"<class><classname>{c}</classname>{ports}</class>" for c in classes)
    return (
        f"<connection{binding}><id>{cid}</id><facing>6</facing>"
        f"<connectionname>{name}</connectionname><type>{ctype}</type>"
        f"<consumer>{consumer}</consumer><audiosource>{audiosource}</audiosource>"
        f"<videosource>False</videosource><linelevel>True</linelevel>"
        f"<classes>{cls}</classes></connection>"
    )


def prop(name, ptype="STRING", default="", readonly=True, items=None, bounds=None):
    xml = f"<property><name>{name}</name><type>{ptype}</type>"
    if items:
        xml += "<items>" + "".join(f"<item>{i}</item>" for i in items) + "</items>"
    if bounds:
        xml += f"<minimum>{bounds[0]}</minimum><maximum>{bounds[1]}</maximum>"
    xml += f"<readonly>{'true' if readonly else 'false'}</readonly><default>{default}</default></property>"
    return xml


def command(name, description, param, items):
    return (
        f"<command><name>{name}</name><description>{description}</description>"
        f"<params><param><name>{param}</name><type>LIST</type><items>"
        + "".join(f"<item>{i}</item>" for i in items)
        + "</items></param></params></command>"
    )


def driver_xml(p: dict) -> str:
    inputs = p["inputs"]
    caps = [
        ("has_discrete_volume_control", "True"),
        ("has_up_down_volume_control", "True"),
        ("has_discrete_mute_control", "True"),
        ("has_toggle_mute_control", "True"),
        ("has_discrete_input_select", "True" if inputs else "False"),
        ("can_switch", "True" if inputs else "False"),
        ("has_discrete_surround_mode_select", "True" if p["presets"] else "False"),
        ("can_upclass", "False"),
        ("can_downclass", "False"),
        ("audio_consumer_count", str(len(inputs))),
        ("audio_provider_count", "1"),
        ("video_consumer_count", "0"),
        ("video_provider_count", "0"),
        ("has_discrete_bass_control", "False"),
        ("has_discrete_treble_control", "False"),
        ("has_discrete_balance_control", "False"),
        ("has_discrete_loudness_control", "False"),
    ]
    capabilities = "".join(f"<{k}>{v}</{k}>" for k, v in caps)
    if p["presets"]:
        # Static list: surround modes exist only in driver.xml (receiver proxy
        # reference: no notification or API changes them at runtime). The names
        # from the Octavio app go to the Preset N Name properties and PRESET_NAME.
        capabilities += "<surround_modes>" + "".join(
            f"<surround_mode><name>Preset {i}</name><id>{i}</id></surround_mode>" for i in (1, 2, 3)
        ) + "</surround_modes>"

    port = (
        "<ports><port><number>23</number><auto_connect>False</auto_connect>"
        "<monitor_connection>True</monitor_connection><keep_connection>False</keep_connection>"
        "<keep_alive>True</keep_alive></port></ports>"
    )
    connections = [
        connection(5001, p["name"], 2, "False", "False", ["RECEIVER"], proxy=False),
        connection(6001, "Network", 4, "True", "False", ["TCP"], proxy=False, ports=port),
        *[connection(cid, name, 6, "True", "False", [cls]) for cid, name, cls in inputs],
        connection(4000, "Audio Output", 6, "False", "True", ["STEREO", "SPEAKER"]),
        connection(7000, "Room Selection", 7, "False", "True", ["AUDIO_SELECTION", "AUDIO_VOLUME"], proxy=False),
    ]

    properties = [
        prop("Driver Version"),
        prop("Model", default=p["model"]),
        prop("Service Version"),
        prop("Connection Status", default="Not connected"),
        prop("Password", readonly=False),
        prop("Debug Mode", "LIST", "Off", readonly=False, items=["Off", "On"]),
    ]
    # Device settings: driver.lua hides them until the device reports them.
    properties += [
        prop("Maximum Volume", "RANGED_INTEGER", "100", readonly=False, bounds=(0, 100)),
        prop("Volume at Startup", "LIST", "Previous volume", readonly=False,
             items=["Previous volume", "Fixed level", "Range set in the Octavio app"]),
        prop("Startup Volume Level", "RANGED_INTEGER", "30", readonly=False, bounds=(0, 100)),
    ]
    commands = [
        command("Playback", "Streaming on NAME: PARAM1", "Action", ["Play/Pause", "Play", "Pause", "Next", "Previous"]),
    ]
    if p["presets"]:
        properties += [prop(f"Preset {i} Name") for i in (1, 2, 3)]
        choices = ["None", "Preset 1", "Preset 2", "Preset 3"]
        properties += [
            prop(name, "LIST", "None", readonly=False, items=choices)
            for name in ("Preset at Startup", "Preset for Optical", "Preset for RCA 1", "Preset for RCA 2",
                         "Preset for USB-C", "Preset for Streaming")
        ]
        properties += [
            prop("Spatial Algorithm", "LIST", "StereoToSpatial by IRCAM", readonly=False,
                 items=["StereoToSpatial by IRCAM", "THX Spatial Audio"]),
            prop("THX Available"),
            prop("Optical Input Format"),
        ]
        commands += [
            command("Select Preset", "Select NAME preset PARAM1", "Preset", ["1", "2", "3"]),
            *[
                command(name, f"{name} on NAME: PARAM1", "State", ["On", "Off", "Toggle"])
                for name in ("Set Night Mode", "Set Loudness", "Set Spatial Mode", "Set Room Calibration")
            ],
            command("Set Spatial Algorithm", "Set NAME spatial algorithm to PARAM1",
                    "Algorithm", ["StereoToSpatial by IRCAM", "THX Spatial Audio"]),
        ]
    events = [("Connected", "When NAME connects"), ("Disconnected", "When NAME disconnects")]
    if p["presets"]:
        events += [
            ("Preset Changed", "When the preset of NAME changes"),
            ("Night Mode Changed", "When the night mode of NAME changes"),
        ]

    xml = (
        "<devicedata>"
        "<copyright>Copyright 2026 IOT Symphony</copyright>"
        f"<manufacturer>Octavio</manufacturer><name>{p['name']}</name><model>{p['model']}</model>"
        f"<creator>IOT Symphony</creator><created>12/18/2026 12:00</created><modified>{MODIFIED}</modified>"
        f"<version>{VERSION}</version><control>lua_gen</control><controlmethod>IP</controlmethod>"
        "<driver>DriverWorks</driver><auto_update>false</auto_update>"
        "<minimum_os_version>3.0.0</minimum_os_version><roomAutoBind></roomAutoBind>"
        # SDDP: the device announces this Type, Composer matches it to the driver.
        f"<search_types><type>octavio:receiver:{p['model']}</type></search_types>"
        f'<proxies qty="1"><proxy proxybindingid="5001" name="{p["name"]}">receiver</proxy></proxies>'
        f"<capabilities>{capabilities}</capabilities>"
        f"<connections>{''.join(connections)}</connections>"
        '<config><script file="driver.lua"/><documentation file="www/documentation.html"/>'
        "<identify_text>The product is discovered automatically on the network (SDDP).</identify_text>"
        f"<properties>{''.join(properties)}</properties>"
        "<actions><action><name>Reconnect</name><command>RECONNECT</command></action></actions>"
        f"<commands>{''.join(commands)}</commands></config>"
        "<events>"
        + "".join(
            f"<event><id>{i}</id><name>{n}</name><description>{d}</description></event>"
            for i, (n, d) in enumerate(events, 1)
        )
        + "</events></devicedata>"
    )
    return minidom.parseString(xml).toprettyxml(indent="  ")


def main() -> None:
    dist = ROOT / "dist"
    dist.mkdir(exist_ok=True)
    lua = (ROOT / "src" / "driver.lua").read_text(encoding="utf-8")
    doc = (ROOT / "src" / "www" / "documentation.html").read_text(encoding="utf-8")
    for key, product in PRODUCTS.items():
        out = dist / f"octavio_{key}.c4z"
        with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
            z.writestr("driver.xml", driver_xml(product))
            z.writestr("driver.lua", lua)
            z.writestr("www/documentation.html", doc)
        print(out.relative_to(ROOT))


if __name__ == "__main__":
    main()
