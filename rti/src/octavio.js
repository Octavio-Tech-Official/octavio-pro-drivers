// Octavio Bridge / StreamG2 driver for RTI (XP processors).
//
// Two-way control over the device's line-based text protocol on TCP port 23
// (PROTOCOL.md of the device service): one "<key> <value>" line per state
// change, the full state on connect, commands in the same form.
// ES5 only: the RTI script engine predates modern JavaScript.
// Provided as is by Octavio. Not affiliated with or endorsed by RTI.

var PORT = 23;
var PING_MS = 20000;
var INFO_MS = 60000; // preset names can be changed in the Octavio app at any time
var CUSTOM_PRESET_NAME = "Modified settings";
var RETRY_MS = 5000;

var Debug = Config.Get("DebugTrace") == "true";
var Host = Config.Get("IPAddress");
var Password = Config.Get("Token") || ""; // setting labelled "Password"; variable kept for existing projects

var SOURCES = { spdif: "Optical", aux1: "RCA 1", aux2: "RCA 2", usbc: "USB-C", stream: "Streaming" };
var SWITCHES = { night: "Night", loudness: "Loudness", spatial: "Spatial", room_eq: "RoomCalibration" };
var MEDIA = { media_title: "Title", media_artist: "Artist", media_album: "Album" };
var PRESET_SETTINGS = {
  boot_preset: "BootPreset", auto_preset_spdif: "AutoPreset_spdif", auto_preset_aux1: "AutoPreset_aux1",
  auto_preset_aux2: "AutoPreset_aux2", auto_preset_usbc: "AutoPreset_usbc", auto_preset_stream: "AutoPreset_stream"
};
var INPUT_FORMATS = { none: "No signal", pcm: "PCM", ac3: "AC-3 multichannel", ac3_stereo: "AC-3 stereo" };
var ALGORITHMS = { ircam: "StereoToSpatial by IRCAM", thx: "THX Spatial Audio" };

var gBuffer = "";
var gConnected = false;
var gLastRx = 0;
var gPresetNames = ["Preset 1", "Preset 2", "Preset 3"];
var gPreset = 0;
var gPresetSettings = {}; // raw boot_preset / auto_preset_* values, shown with the preset names

var gComm = new TCP(OnCommRx);
gComm.OnConnectFunc = OnConnect;
gComm.OnDisconnectFunc = OnDisconnect;
gComm.OnConnectFailedFunc = OnDisconnect;
var gRetryTimer = new Timer();
var gPingTimer = new Timer();
var gInfoTimer = new Timer();

function Log(msg) {
  if (Debug) System.Print("Octavio: " + msg + "\r\n");
}

function Now() {
  return new Date().getTime();
}

function Connect() {
  if (!Host) {
    System.Print("Octavio: set the IP address in the driver settings\r\n");
    return;
  }
  Log("connecting to " + Host);
  gComm.Open(Host, PORT);
}

function Send(line) {
  if (!gConnected) {
    Log("offline, dropped: " + line);
    return;
  }
  Log("-> " + line);
  gComm.Write(line + "\r");
}

function OnConnect() {
  gConnected = true;
  gBuffer = "";
  gLastRx = Now();
  SystemVars.Write("Connected", true);
  Send("client rti"); // lets Octavio support know which system is used
  if (Password != "") Send("auth " + Password);
  Send("info ?"); // preset names; the device sends its full state by itself
  gPingTimer.Start(OnPing, PING_MS);
  gInfoTimer.Start(OnInfoRefresh, INFO_MS);
  System.SignalEvent("CONNECTED");
}

function OnDisconnect() {
  var was = gConnected;
  gConnected = false;
  SystemVars.Write("Connected", false);
  gPingTimer.Stop();
  gInfoTimer.Stop();
  if (was) System.SignalEvent("DISCONNECTED");
  gComm.Close();
  gRetryTimer.Start(OnRetry, RETRY_MS);
}

function OnRetry() {
  gRetryTimer.Stop();
  if (!gConnected) Connect();
}

function OnPing() {
  if (!gConnected) return;
  if (Now() - gLastRx > 2 * PING_MS) {
    Log("no answer, reconnecting");
    OnDisconnect();
    return;
  }
  Send("ping");
  gPingTimer.Start(OnPing, PING_MS);
}

function OnInfoRefresh() {
  if (!gConnected) return;
  Send("info ?");
  gInfoTimer.Start(OnInfoRefresh, INFO_MS);
}

function OnCommRx(data) {
  gLastRx = Now();
  gBuffer += data;
  var nl;
  while ((nl = gBuffer.search(/[\r\n]/)) >= 0) {
    var line = gBuffer.substring(0, nl);
    gBuffer = gBuffer.substring(nl + 1);
    if (line != "") HandleLine(line);
  }
  if (gBuffer.length > 4096) gBuffer = "";
}

function HandleLine(line) {
  Log("<- " + line);
  var m = line.match(/^(\S+)\s+(.*)$/);
  if (!m) return; // "pong"
  var key = m[1];
  var value = m[2];
  if (key == "error") {
    System.Print("Octavio: " + line + "\r\n");
    return;
  }
  if (key == "info") {
    var p = value.match(/^preset(\d) (.+)$/);
    if (p) {
      gPresetNames[parseInt(p[1], 10) - 1] = p[2];
      SystemVars.Write("Preset" + p[1] + "Name", p[2]);
      if (gPreset == parseInt(p[1], 10)) SystemVars.Write("PresetName", p[2]);
      for (var k in gPresetSettings) WritePresetSetting(k);
    }
    return;
  }
  if (value == "unknown") {
    if (MEDIA[key]) SystemVars.Write(MEDIA[key], ""); // no now-playing information
    return;
  }
  Apply(key, value);
}

function Apply(key, value) {
  var on = value == "on";
  if (key == "power") {
    SystemVars.Write("Power", on);
  } else if (key == "volume") {
    SystemVars.Write("Volume", parseInt(value, 10));
  } else if (key == "mute") {
    SystemVars.Write("Mute", on);
  } else if (key == "source") {
    SystemVars.Write("Input", SOURCES[value] || value);
    for (var s in SOURCES) SystemVars.Write("Input_" + s, s == value);
  } else if (key == "preset") {
    var n = parseInt(value, 10);
    gPreset = isNaN(n) ? 0 : n;
    SystemVars.Write("Preset", gPreset);
    SystemVars.Write("PresetName", isNaN(n) ? CUSTOM_PRESET_NAME : gPresetNames[n - 1]);
    for (var i = 1; i <= 3; i++) SystemVars.Write("Preset" + i + "Active", n == i);
    System.SignalEvent("PRESET_CHANGED");
  } else if (SWITCHES[key]) {
    SystemVars.Write(SWITCHES[key], on);
  } else if (key == "playback") {
    SystemVars.Write("Playing", value == "playing");
  } else if (MEDIA[key]) {
    SystemVars.Write(MEDIA[key], value);
  } else if (key == "health") {
    SystemVars.Write("HealthOK", value == "ok");
  } else if (key == "max_volume") {
    SystemVars.Write("MaxVolume", parseInt(value, 10));
  } else if (key == "power_on_volume") {
    SystemVars.Write("PowerOnVolumeLast", value == "last");
    SystemVars.Write("PowerOnVolume", value == "last" ? "Previous volume" : value == "limit" ? "Range set in the Octavio app" : value);
  } else if (PRESET_SETTINGS[key]) {
    gPresetSettings[key] = value;
    WritePresetSetting(key);
  } else if (key == "input_format") {
    SystemVars.Write("InputFormat", INPUT_FORMATS[value] || value);
  } else if (key == "spatial_algorithm") {
    SystemVars.Write("SpatialAlgorithm", ALGORITHMS[value] || value);
    SystemVars.Write("THXActive", value == "thx");
  } else if (key == "thx_available") {
    SystemVars.Write("THXAvailable", value == "yes");
  }
}

function WritePresetSetting(key) {
  var n = parseInt(gPresetSettings[key], 10);
  SystemVars.Write(PRESET_SETTINGS[key], isNaN(n) ? "None" : gPresetNames[n - 1]);
}

// Functions (SystemFunctions.xml). Parameters arrive as strings or numbers.

function SetPower(state) { Send("power " + state); }
function SetVolume(level) { SendLevel("volume", level); }
function VolumeUp() { Send("volume up"); }
function VolumeDown() { Send("volume down"); }
function SetMute(state) { Send("mute " + state); }
function SelectInput(source) { Send("source " + source); }
function SelectPreset(preset) { Send("preset " + preset); }
function SetNightMode(state) { Send("night " + state); }
function SetLoudness(state) { Send("loudness " + state); }
function SetSpatial(state) { Send("spatial " + state); }
function SetRoomCalibration(state) { Send("room_eq " + state); }
function Playback(action) { Send("playback " + action); }
function SetMaxVolume(level) { SendLevel("max_volume", level); }
function SetPowerOnVolume(level) { SendLevel("power_on_volume", level); }
function PowerOnVolumePrevious() { Send("power_on_volume last"); }
function SetBootPreset(preset) { Send("boot_preset " + preset); }
function SetAutoPreset(source, preset) { Send("auto_preset_" + source + " " + preset); }
// The product refuses THX where it is not enabled (variable THX Available).
function SetSpatialAlgorithm(algorithm) { Send("spatial_algorithm " + algorithm); }

function SendLevel(key, level) {
  var n = Math.max(0, Math.min(100, Math.round(Number(level))));
  if (!isNaN(n)) Send(key + " " + n);
}

SystemVars.Write("Connected", false);
Connect();
