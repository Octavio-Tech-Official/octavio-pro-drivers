#!/usr/bin/env python3
"""Generate the Savant component profiles: octavio_bridge.xml, octavio_streamg2.xml.

Blueprint needs the file name to be the lower-case "manufacturer_model". Bump
RPM_XML_VERSION on every change, or Blueprint keeps the previous profile.
Structure follows public Savant profiles (no official schema is public).
"""

from __future__ import annotations

import pathlib
from xml.dom import minidom

ROOT = pathlib.Path(__file__).parent
RPM_XML_VERSION = "1.3"
LC = "Audio_processor"

INPUTS = [  # connector name, Savant media type, device source
    ("Optical", "optical_digital", "spdif"),
    ("RCA 1", "rca_stereo", "aux1"),
    ("RCA 2", "rca_stereo", "aux2"),
    ("USB-C", "rca_stereo", "usbc"),  # no USB audio type in Savant profiles
]

PRODUCTS = {
    "bridge": {"model": "Bridge", "inputs": INPUTS, "bridge": True},
    "streamg2": {"model": "StreamG2", "inputs": [], "bridge": False},
}

SWITCHES = [  # device key, Savant state, action name
    ("night", "CurrentNightMode", "NightMode"),
    ("loudness", "CurrentLoudness", "Loudness"),
    ("spatial", "CurrentSpatialMode", "SpatialMode"),
    ("room_eq", "CurrentRoomCalibration", "RoomCalibration"),
]


AUTO_PRESETS = [  # device source, Savant state and action suffix
    ("spdif", "Optical"),
    ("aux1", "RCA1"),
    ("aux2", "RCA2"),
    ("usbc", "USBC"),
    ("stream", "Streaming"),
]
INPUT_FORMATS = {"none": "No signal", "pcm": "PCM", "ac3": "AC-3 multichannel", "ac3_stereo": "AC-3 stereo"}
ALGORITHMS = {"ircam": "StereoToSpatial by IRCAM", "thx": "THX Spatial Audio"}


def cmd(text: str, params: str = "", *more: str) -> str:
    """One command, or several in sequence (`more`: extra command strings without parameters)."""
    plist = f"<parameter_list>{params}</parameter_list>" if params else ""
    commands = f'<command response_required="no"><command_string type="character">{text}</command_string>{plist}'
    commands += '<delay ms_delay="100"/></command>'
    commands += "".join(
        f'<command response_required="no"><command_string type="character">{t}</command_string>'
        '<delay ms_delay="100"/></command>'
        for t in more
    )
    return f'<command_interface interface="ip">{commands}</command_interface>'


def action(name: str, body: str, argument: str = "", note: str = "") -> str:
    arg = f'<action_argument name="{argument}" note="{note}"/>' if argument else ""
    return f'<action name="{name}">{arg}{body}</action>'


def on_off_map(state: str, on: str = "on", off: str = "off") -> str:
    return (
        '<data type="character" terminator_type="end_of_data"><data_map match_required="yes">'
        f'<map key="{on}"><update state="{state}" type="string">ON</update></map>'
        f'<map key="{off}"><update state="{state}" type="string">OFF</update></map>'
        "</data_map></data>"
    )


def label_map(state: str, labels: dict) -> str:
    maps = "".join(f'<map key="{k}"><update state="{state}" type="string">{v}</update></map>' for k, v in labels.items())
    return f'<data type="character" terminator_type="end_of_data"><data_map match_required="yes">{maps}</data_map></data>'


def param_action(name: str, prefix: str, argument: str, note: str) -> str:
    return action(
        name,
        cmd(prefix, f'<parameter parameter_data_type="character" action_argument="{argument}"/>'),
        argument,
        note,
    )


def status(name: str, prefix: str, data: str) -> str:
    return (
        f'<status_message name="{name}"><constant type="character">{prefix} </constant>'
        f"{data}</status_message>"
    )


def plain(state: str, typ: str = "string") -> str:
    return f'<data type="character" terminator_type="end_of_data"><update state="{state}" type="{typ}"/></data>'


def state_var(name: str, binding: str, default: str) -> str:
    return (
        f'<state_variable name="{name}" state_center_binding="{binding}" '
        f'state_center_type="string" owning_logical_component="{LC}">{default}</state_variable>'
    )


def profile(p: dict) -> str:
    inputs = p["inputs"]
    out_name = "SPEAKERS" if p["bridge"] else "OUT"
    out_type = "speakers_stereo" if p["bridge"] else "rca_stereo"

    media = "".join(
        f'<input name_on_component="{name}"><audio_media type="{mtype}"/>'
        '<resource resource_type="AV_AUDIOSWITCH_FUNCTION"/></input>'
        for name, mtype, _ in inputs
    )
    media += (
        f'<output name_on_component="{out_name}"><audio_media type="{out_type}"/>'
        '<resource resource_type="AV_VOLUMECONTROL_FUNCTION"/>'
        '<resource resource_type="AV_AMPLIFIER_FUNCTION"/></output>'
        '<data name_on_component="LAN"><combined_media><data_media type="ethernet"/>'
        '<control port="23"/></combined_media></data>'
    )

    variables = (
        '<volume_state_variable name="Volume_current" state_center_binding="CurrentVolume" '
        f'state_center_type="integer" owning_logical_component="{LC}" granularity="1" '
        'min_value="0" max_value="100">0</volume_state_variable>'
        + state_var("Mute_current", "CurrentMuteStatus", "OFF")
        + state_var("Power_current", "CurrentPowerStatus", "OFF")
        + state_var("Playback_current", "CurrentPlayback", "")
        + state_var("MediaTitle_current", "CurrentMediaTitle", "")
        + state_var("MediaArtist_current", "CurrentMediaArtist", "")
        + state_var("MaxVolume_current", "CurrentMaxVolume", "")
        + state_var("PowerOnVolume_current", "CurrentPowerOnVolume", "")
    )
    if p["bridge"]:
        variables += state_var("Input_current", "CurrentInput", "") + state_var("Preset_current", "CurrentPreset", "")
        variables += "".join(state_var(f"{state}_var", state, "OFF") for _, state, _ in SWITCHES)
        variables += "".join(state_var(f"Preset{i}Name_var", f"Preset{i}Name", f"Preset {i}") for i in (1, 2, 3))
        variables += state_var("BootPreset_current", "CurrentBootPreset", "")
        variables += "".join(state_var(f"AutoPreset{n}_current", f"CurrentAutoPreset{n}", "") for _, n in AUTO_PRESETS)
        variables += state_var("InputFormat_current", "CurrentInputFormat", "")
        variables += state_var("SpatialAlgorithm_current", "CurrentSpatialAlgorithm", "")
        variables += state_var("ThxAvailable_current", "ThxAvailable", "NO")

    if inputs:
        implementations = "".join(
            f'<implementation><input name_on_component="{name}">'
            f'<action_to_select name="SelectInput"><arg name="InputName">{source}</arg></action_to_select>'
            f'</input><output name_on_component="{out_name}"/></implementation>'
            for name, _, source in inputs
        )
    else:
        implementations = f'<implementation><output name_on_component="{out_name}"/></implementation>'

    statuses = [
        status("CurrentPowerStatus", "power", on_off_map("CurrentPowerStatus", "on", "standby")),
        status("CurrentVolume", "volume", plain("CurrentVolume", "integer")),
        status("CurrentMuteStatus", "mute", on_off_map("CurrentMuteStatus")),
        status("CurrentPlayback", "playback", plain("CurrentPlayback")),
        status("CurrentMediaTitle", "media_title", plain("CurrentMediaTitle")),
        status("CurrentMediaArtist", "media_artist", plain("CurrentMediaArtist")),
        status("CurrentMaxVolume", "max_volume", plain("CurrentMaxVolume")),
        status("CurrentPowerOnVolume", "power_on_volume", plain("CurrentPowerOnVolume")),
    ]
    if p["bridge"]:
        statuses += [
            status("CurrentInput", "source", plain("CurrentInput")),
            status("CurrentPreset", "preset", plain("CurrentPreset")),
        ]
        statuses += [status(state, key, on_off_map(state)) for key, state, _ in SWITCHES]
        # "info preset1 Cinema"; the trailing space of the prefix skips "info preset1_icon movie".
        statuses += [status(f"Preset{i}Name", f"info preset{i}", plain(f"Preset{i}Name")) for i in (1, 2, 3)]
        statuses.append(status("CurrentBootPreset", "boot_preset", plain("CurrentBootPreset")))
        statuses += [
            status(f"CurrentAutoPreset{n}", f"auto_preset_{src}", plain(f"CurrentAutoPreset{n}")) for src, n in AUTO_PRESETS
        ]
        statuses.append(status("CurrentInputFormat", "input_format", label_map("CurrentInputFormat", INPUT_FORMATS)))
        statuses.append(
            status("CurrentSpatialAlgorithm", "spatial_algorithm", label_map("CurrentSpatialAlgorithm", ALGORITHMS))
        )
        statuses.append(status("ThxAvailable", "thx_available", label_map("ThxAvailable", {"yes": "YES", "no": "NO"})))

    universal = action("PowerOn", cmd("power on")) + action("PowerOff", cmd("power standby"))
    volume = (
        action(
            "SetVolume",
            cmd(
                "volume ",
                '<volume_parameter volume_state_variable="Volume_current" action_argument="VolumeValue" '
                'parameter_data_type="character"/>',
            ),
            "VolumeValue",
            "0-50 (Savant volume scale, converted to the device's 0-100)",
        )
        + action("IncreaseVolume", cmd("volume up"))
        + action("DecreaseVolume", cmd("volume down"))
        + action("MuteOn", cmd("mute on"))
        + action("MuteOff", cmd("mute off"))
    )

    custom = action("MuteToggle", cmd("mute toggle")) + action("PowerToggle", cmd("power toggle"))
    custom += action("PlayPause", cmd("playback toggle")) + action("NextTrack", cmd("playback next"))
    custom += action("PreviousTrack", cmd("playback previous"))
    custom += action("Play", cmd("playback play")) + action("Pause", cmd("playback pause"))
    custom += param_action("SetMaxVolume", "max_volume ", "MaxVolume", "0-100 (device scale)")
    custom += param_action("SetPowerOnVolume", "power_on_volume ", "PowerOnVolume", "0-100, or last (volume before standby)")
    # The device pushes every change; "client savant" keeps the TCP session
    # alive and names the control system for Octavio support;
    # "state ?" asks for the full state when the host starts ("info ?": preset names).
    custom += action("Ping", cmd("client savant") + '<execute_on_schedule period_ms="60000"/>')
    refresh = cmd("client savant", "", "state ?", "info ?") if p["bridge"] else cmd("client savant", "", "state ?")
    custom += action("RefreshState", refresh + '<execute_on_schedule period_ms="0"/>')
    if p["bridge"]:
        # Preset names can be changed in the Octavio app at any time.
        custom += action("RefreshPresetNames", cmd("info ?") + '<execute_on_schedule period_ms="60000"/>')
    if p["bridge"]:
        custom += action(
            "SelectInput",
            cmd("source ", '<parameter parameter_data_type="character" action_argument="InputName"/>'),
            "InputName",
            "spdif, aux1, aux2 or usbc",
        )
        custom += action(
            "SelectPreset",
            cmd("preset ", '<parameter parameter_data_type="character" action_argument="Preset"/>'),
            "Preset",
            "1, 2 or 3",
        )
        custom += "".join(action(f"SelectPreset{i}", cmd(f"preset {i}")) for i in (1, 2, 3))
        for key, _, name in SWITCHES:
            custom += "".join(
                action(f"{name}{suffix}", cmd(f"{key} {value}"))
                for suffix, value in (("On", "on"), ("Off", "off"), ("Toggle", "toggle"))
            )
        custom += param_action("SetBootPreset", "boot_preset ", "Preset", "1, 2, 3 or none")
        custom += "".join(
            param_action(f"SetAutoPreset{n}", f"auto_preset_{src} ", "Preset", "1, 2, 3 or none") for src, n in AUTO_PRESETS
        )
        # THX is refused by the device where it is not enabled (ThxAvailable NO).
        custom += action("SpatialAlgorithmIRCAM", cmd("spatial_algorithm ircam"))
        custom += action("SpatialAlgorithmTHX", cmd("spatial_algorithm thx"))

    notes = (
        f"Octavio {p['model']}: two-way IP control over TCP port 23 (line-based text protocol). "
        "The device pushes every state change, including changes made with the Octavio app. "
        "Profile provided as is by Octavio. Not affiliated with or endorsed by Savant Systems, Inc. "
        "Version 1.0: initial profile. Version 1.1: preset name states. Version 1.2: identifies itself to the product. "
        "Version 1.3: playback state and now playing (CurrentPlayback, CurrentMediaTitle, CurrentMediaArtist), "
        "SetMaxVolume and SetPowerOnVolume with their states. CurrentMediaTitle and CurrentMediaArtist read unknown "
        "when the streaming service gives no such information."
    )
    if p["bridge"]:
        notes += (
            " Presets: SelectPreset1..3 or SelectPreset (1-3). CurrentPreset reads 1, 2, 3, or custom when the"
            " settings were changed after selecting a preset. The names given in the Octavio app are in the"
            " Preset1Name..Preset3Name states, read again every minute."
            " Preset at power-up and per input: SetBootPreset, SetAutoPresetOptical..SetAutoPresetStreaming (1, 2, 3 or"
            " none); a preset is tied to one input at most. CurrentInputFormat: signal on the optical input. Spatial"
            " algorithm: SpatialAlgorithmIRCAM, SpatialAlgorithmTHX; THX Spatial Audio works only where ThxAvailable"
            " reads YES, the product refuses it otherwise. Switching interrupts the sound for a few seconds."
        )

    xml = (
        '<component xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" '
        'xsi:noNamespaceSchemaLocation="racepoint_component_profile.xsd" '
        f'manufacturer="Octavio" model="{p["model"]}" device_class="AV_processor" '
        f'minimum_component_engine_version="0.0" rpm_xml_version="{RPM_XML_VERSION}">'
        f"<notes>{notes}</notes>"
        "<component_properties><always_repeat_input_selection>true</always_repeat_input_selection></component_properties>"
        '<control_interfaces preferred="ip"><ip port="23" protocol="tcp" response_time_length_ms="200" name_on_component="LAN">'
        '<send_postfix type="hex">0D</send_postfix>'
        '<receive_end_condition test_condition="data" type="hex">0D0A</receive_end_condition>'
        "</ip></control_interfaces>"
        f"<media_interfaces>{media}</media_interfaces>"
        f"<state_variable_list>{variables}</state_variable_list>"
        f'<logical_component logical_component_name="{LC}">'
        f"{implementations}"
        f"<status_messages>{''.join(statuses)}</status_messages>"
        f"<universal_component_actions>{universal}</universal_component_actions>"
        f'<resource_component_actions resource_type="AV_VOLUMECONTROL_FUNCTION">{volume}</resource_component_actions>'
        f"<custom_component_actions>{custom}</custom_component_actions>"
        "</logical_component></component>"
    )
    return minidom.parseString(xml).toprettyxml(indent="  ", encoding="UTF-8").decode()


def main() -> None:
    for key, product in PRODUCTS.items():
        out = ROOT / f"octavio_{key}.xml"
        out.write_text(profile(product), encoding="utf-8")
        print(out.name)


if __name__ == "__main__":
    main()
