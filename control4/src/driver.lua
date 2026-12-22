--[[
Octavio Bridge / StreamG2 for Control4 (receiver proxy).

The device speaks a line-based text protocol on TCP port 23 (PROTOCOL.md of
the device service): one "<key> <value>" line per state change, the full
state on connect, commands in the same form. This driver owns the TCP
connection: it connects, reconnects with backoff, and pings to detect a
dead link.

Written from the public DriverWorks API reference; no Snap One sample code.
]]

DRIVER_VERSION = "1.1.0"

PROXY = 5001
NET = 6001
PORT = 23
OUTPUTS = { "4000", "7000" } -- audio output and room binding

-- Audio input connection ids (driver.xml) <-> device source names.
INPUT_TO_SOURCE = { [3000] = "spdif", [3001] = "aux1", [3002] = "aux2", [3003] = "usbc" }
SOURCE_TO_INPUT = {}
for id, name in pairs(INPUT_TO_SOURCE) do SOURCE_TO_INPUT[name] = id end
SOURCE_NAMES = { spdif = "Optical", aux1 = "RCA 1", aux2 = "RCA 2", usbc = "USB-C", stream = "Streaming" }
CUSTOM_PRESET_NAME = "Modified settings"

-- Device settings shown as properties (driver.xml); hidden until the device
-- reports the key, so older device services show none of them.
PRESET_CHOICES = { none = "None", ["1"] = "Preset 1", ["2"] = "Preset 2", ["3"] = "Preset 3" }
PRESET_PROPERTIES = {
  boot_preset = "Preset at Startup",
  auto_preset_spdif = "Preset for Optical",
  auto_preset_aux1 = "Preset for RCA 1",
  auto_preset_aux2 = "Preset for RCA 2",
  auto_preset_usbc = "Preset for USB-C",
  auto_preset_stream = "Preset for Streaming",
}
STARTUP_LAST = "Previous volume"
STARTUP_FIXED = "Fixed level"
STARTUP_LIMIT = "Range set in the Octavio app" -- read-only state of the device
ALGORITHMS = { ircam = "StereoToSpatial by IRCAM", thx = "THX Spatial Audio" }
INPUT_FORMATS = { none = "No signal", pcm = "PCM", ac3 = "AC-3 multichannel", ac3_stereo = "AC-3 stereo" }
PLAYBACK_ACTIONS = { ["Play"] = "play", ["Pause"] = "pause", ["Play/Pause"] = "toggle", ["Next"] = "next", ["Previous"] = "previous" }
SETTING_KEYS = { "max_volume", "power_on_volume", "spatial_algorithm", "thx_available", "input_format",
  "boot_preset", "auto_preset_spdif", "auto_preset_aux1", "auto_preset_aux2", "auto_preset_usbc", "auto_preset_stream" }

RAMP_MS = 250       -- held volume key: one step every RAMP_MS
PING_MS = 20000     -- heartbeat
INFO_MS = 60000     -- preset names can be changed in the Octavio app at any time
RETRY_MIN_MS = 2000
RETRY_MAX_MS = 60000

gState = {}         -- last value per device key
gBuffer = ""
gOnline = false
gRetryMs = RETRY_MIN_MS
gRetryTimer = nil
gPingTimer = nil
gRampTimer = nil
gInfoTimer = nil
gPresetNames = {}   -- names from "info ?", by preset number
gLastRx = 0
gDebug = false

-- Helpers ---------------------------------------------------------------------

function dbg(msg)
  if gDebug then print("[Octavio] " .. msg) end
end

function now_ms()
  return C4:GetTime()
end

function cancel(timer)
  if timer then timer:Cancel() end
  return nil
end

function notify(command, params)
  for _, output in ipairs(OUTPUTS) do
    local p = { OUTPUT = output }
    for k, v in pairs(params or {}) do p[k] = v end
    C4:SendToProxy(PROXY, command, p, "NOTIFY")
  end
end

function send(line)
  if not gOnline then
    dbg("offline, dropped: " .. line)
    return
  end
  dbg("-> " .. line)
  C4:SendToNetwork(NET, PORT, line .. "\r")
end

function set_variable(name, value)
  if value ~= nil then C4:SetVariable(name, tostring(value)) end
end

function reverse(t)
  local r = {}
  for k, v in pairs(t) do r[v] = k end
  return r
end

function show_property(name, value)
  if Properties[name] == nil then return end -- not in this product's driver.xml
  C4:SetPropertyAttribs(name, value ~= nil and 0 or 1)
  if value ~= nil then C4:UpdateProperty(name, tostring(value)) end
end

-- Connection ------------------------------------------------------------------

function connect()
  gRetryTimer = cancel(gRetryTimer)
  local ip = C4:GetBindingAddress(NET)
  if ip == nil or ip == "" then
    C4:UpdateProperty("Connection Status", "Set the IP address in Connections > Network")
    return
  end
  C4:UpdateProperty("Connection Status", "Connecting to " .. ip)
  C4:NetConnect(NET, PORT)
  schedule_retry() -- cancelled when ONLINE arrives
end

function schedule_retry()
  gRetryTimer = cancel(gRetryTimer)
  gRetryTimer = C4:SetTimer(gRetryMs, function()
    gRetryTimer = nil
    if not gOnline then
      C4:NetDisconnect(NET, PORT)
      connect()
    end
  end)
  gRetryMs = math.min(gRetryMs * 2, RETRY_MAX_MS)
end

function OnConnectionStatusChanged(idBinding, nPort, strStatus)
  if idBinding ~= NET then return end
  if strStatus == "ONLINE" then
    gOnline = true
    gRetryMs = RETRY_MIN_MS
    gRetryTimer = cancel(gRetryTimer)
    gBuffer = ""
    gLastRx = now_ms()
    C4:UpdateProperty("Connection Status", "Connected")
    send("client control4") -- lets Octavio support know which system is used
    local password = Properties["Password"] or ""
    if password ~= "" then send("auth " .. password) end
    send("info ?") -- preset names; the device sends its full state by itself
    start_ping()
    start_info_refresh()
    C4:FireEvent("Connected")
  else
    local was = gOnline
    gOnline = false
    gPingTimer = cancel(gPingTimer)
    gRampTimer = cancel(gRampTimer)
    gInfoTimer = cancel(gInfoTimer)
    C4:UpdateProperty("Connection Status", "Disconnected")
    if was then C4:FireEvent("Disconnected") end
    schedule_retry()
  end
end

function start_ping()
  gPingTimer = cancel(gPingTimer)
  gPingTimer = C4:SetTimer(PING_MS, function()
    if not gOnline then return end
    if now_ms() - gLastRx > 2 * PING_MS then
      dbg("no answer, reconnecting")
      C4:NetDisconnect(NET, PORT)
      OnConnectionStatusChanged(NET, PORT, "OFFLINE")
      return
    end
    send("ping")
  end, true)
end

function start_info_refresh()
  gInfoTimer = cancel(gInfoTimer)
  gInfoTimer = C4:SetTimer(INFO_MS, function()
    if gOnline then send("info ?") end
  end, true)
end

function OnNetworkBindingChanged(idBinding, bIsBound)
  if idBinding == NET and bIsBound then connect() end
end

-- Receiving -------------------------------------------------------------------

function ReceivedFromNetwork(idBinding, nPort, strData)
  if idBinding ~= NET then return end
  gLastRx = now_ms()
  gBuffer = gBuffer .. strData
  while true do
    local nl = string.find(gBuffer, "[\r\n]")
    if nl == nil then break end
    local line = string.sub(gBuffer, 1, nl - 1)
    gBuffer = string.sub(gBuffer, nl + 1)
    if line ~= "" then handle_line(line) end
  end
  if string.len(gBuffer) > 4096 then gBuffer = "" end
end

function handle_line(line)
  dbg("<- " .. line)
  local key, value = string.match(line, "^(%S+)%s+(.*)$")
  if key == nil then return end -- "pong" and other bare words
  if key == "error" then
    print("[Octavio] " .. line)
    if string.find(value, "^unauthorized") then
      C4:UpdateProperty("Connection Status", "Wrong or missing password")
    end
    sync_settings() -- a refused setting (e.g. in standby) shows the device value again
    return
  end
  if key == "info" then
    local n, name = string.match(value, "^preset(%d) (.+)$")
    if n then
      n = tonumber(n)
      if gPresetNames[n] ~= name then
        gPresetNames[n] = name
        C4:UpdateProperty("Preset " .. n .. " Name", name)
        if gState.preset == tostring(n) then set_variable("PRESET_NAME", name) end
      end
    end
    local model = string.match(value, "^model (%S+)$")
    if model then C4:UpdateProperty("Model", model) end
    local version = string.match(value, "^version (%S+)$")
    if version then C4:UpdateProperty("Service Version", version) end
    return
  end
  local previous = gState[key]
  gState[key] = value
  apply_state(key, value, previous)
end

function preset_name(value)
  local n = tonumber(value)
  if n == nil then return CUSTOM_PRESET_NAME end
  return gPresetNames[n] or ("Preset " .. value)
end

function apply_state(key, value, previous)
  if value == "unknown" then
    -- No now-playing information: clear it; any other key keeps its last value.
    if key == "media_title" or key == "media_artist" then set_variable(string.upper(key), "") end
    return
  end
  if key == "power" then
    notify(value == "on" and "ON" or "OFF", {})
    set_variable("POWER", value == "on")
  elseif key == "volume" then
    notify("VOLUME_LEVEL_CHANGED", { LEVEL = value })
    set_variable("VOLUME", value)
  elseif key == "mute" then
    notify("MUTE_CHANGED", { MUTE = value == "on" and "true" or "false" })
    set_variable("MUTE", value == "on")
  elseif key == "source" then
    local input = SOURCE_TO_INPUT[value]
    notify("INPUT_OUTPUT_CHANGED", { INPUT = input and tostring(input) or "-1" })
    set_variable("SOURCE", value)
    set_variable("SOURCE_NAME", SOURCE_NAMES[value] or value)
  elseif key == "preset" then
    if value == "1" or value == "2" or value == "3" then
      notify("SURROUND_MODE_CHANGED", { SURROUND_MODE = value })
    end
    set_variable("PRESET", value)
    set_variable("PRESET_NAME", preset_name(value))
    if previous ~= nil and previous ~= value then C4:FireEvent("Preset Changed") end
  elseif key == "night" or key == "loudness" or key == "spatial" or key == "room_eq" then
    set_variable(string.upper(key), value == "on")
    if key == "night" and previous ~= nil and previous ~= value then
      C4:FireEvent("Night Mode Changed")
    end
  elseif key == "media_title" then
    set_variable("MEDIA_TITLE", value)
  elseif key == "media_artist" then
    set_variable("MEDIA_ARTIST", value)
  elseif key == "playback" then
    set_variable("PLAYBACK", value)
  elseif key == "input_format" then
    set_variable("INPUT_FORMAT", value)
    set_variable("INPUT_FORMAT_NAME", INPUT_FORMATS[value] or value)
    show_property("Optical Input Format", INPUT_FORMATS[value] or value)
  elseif key == "max_volume" then
    show_property("Maximum Volume", value)
  elseif key == "power_on_volume" then
    local fixed = tonumber(value) ~= nil
    local last = value == "last"
    show_property("Volume at Startup", fixed and STARTUP_FIXED or (last and STARTUP_LAST or STARTUP_LIMIT))
    show_property("Startup Volume Level", fixed and value or (last and Properties["Startup Volume Level"] or nil))
  elseif PRESET_PROPERTIES[key] then
    show_property(PRESET_PROPERTIES[key], PRESET_CHOICES[value] or value)
  elseif key == "spatial_algorithm" or key == "thx_available" then
    set_variable("SPATIAL_ALGORITHM", gState.spatial_algorithm)
    set_variable("THX_AVAILABLE", gState.thx_available == "yes")
    show_property("THX Available", gState.thx_available == "yes" and "Yes" or "No")
    -- THX is refused by the device where it is not enabled (thx_available "no").
    show_property("Spatial Algorithm", ALGORITHMS[gState.spatial_algorithm])
  end
end

function sync_settings()
  for _, key in ipairs(SETTING_KEYS) do
    if gState[key] then apply_state(key, gState[key], gState[key]) end
  end
end

-- Sends a setting only if it differs from the device, so property updates never loop.
function write_setting(key, value)
  if value == nil or value == "" or gState[key] == value then return end
  send(key .. " " .. value)
end


function announce_all()
  for key, value in pairs(gState) do apply_state(key, value, value) end
end

-- Proxy commands --------------------------------------------------------------

function ramp(direction)
  gRampTimer = cancel(gRampTimer)
  send("volume " .. direction)
  gRampTimer = C4:SetTimer(RAMP_MS, function() send("volume " .. direction) end, true)
end

function ReceivedFromProxy(idBinding, strCommand, tParams)
  if idBinding ~= PROXY then return end
  tParams = tParams or {}
  dbg("proxy " .. strCommand)
  if strCommand == "ON" then
    send("power on")
  elseif strCommand == "OFF" then
    send("power standby")
  elseif strCommand == "SET_VOLUME_LEVEL" then
    local level = tonumber(tParams.LEVEL)
    if level then send("volume " .. math.max(0, math.min(100, math.floor(level + 0.5)))) end
  elseif strCommand == "PULSE_VOL_UP" then
    send("volume up")
  elseif strCommand == "PULSE_VOL_DOWN" then
    send("volume down")
  elseif strCommand == "START_VOL_UP" then
    ramp("up")
  elseif strCommand == "START_VOL_DOWN" then
    ramp("down")
  elseif strCommand == "STOP_VOL_UP" or strCommand == "STOP_VOL_DOWN" then
    gRampTimer = cancel(gRampTimer)
  elseif strCommand == "MUTE_ON" then
    send("mute on")
  elseif strCommand == "MUTE_OFF" then
    send("mute off")
  elseif strCommand == "MUTE_TOGGLE" then
    send("mute toggle")
  elseif strCommand == "SET_INPUT" then
    local source = INPUT_TO_SOURCE[tonumber(tParams.INPUT)]
    if source then send("source " .. source) end
  elseif strCommand == "PLAY" or strCommand == "PAUSE" then
    send("playback " .. string.lower(strCommand))
  elseif strCommand == "PLAYPAUSE" then
    send("playback toggle")
  elseif strCommand == "SKIP_FWD" then
    send("playback next")
  elseif strCommand == "SKIP_REV" then
    send("playback previous")
  elseif strCommand == "SET_SURROUND_MODE" then
    local mode = tParams.SURROUND_MODE
    if mode == "1" or mode == "2" or mode == "3" then send("preset " .. mode) end
  elseif strCommand == "BINDING_CHANGE_ACTION" then
    announce_all()
  end
end

-- Programming commands and actions -------------------------------------------

SWITCH_COMMANDS = {
  ["Set Night Mode"] = "night",
  ["Set Loudness"] = "loudness",
  ["Set Spatial Mode"] = "spatial",
  ["Set Room Calibration"] = "room_eq",
}

function ExecuteCommand(strCommand, tParams)
  tParams = tParams or {}
  if strCommand == "LUA_ACTION" then
    if tParams.ACTION == "RECONNECT" then
      C4:NetDisconnect(NET, PORT)
      gOnline = false
      gRetryMs = RETRY_MIN_MS
      connect()
    end
    return
  end
  if strCommand == "Select Preset" then
    local preset = tParams["Preset"]
    if preset == "1" or preset == "2" or preset == "3" then send("preset " .. preset) end
    return
  end
  if strCommand == "Playback" then
    local action = PLAYBACK_ACTIONS[tParams["Action"] or ""]
    if action then send("playback " .. action) end
    return
  end
  if strCommand == "Set Spatial Algorithm" then
    write_setting("spatial_algorithm", reverse(ALGORITHMS)[tParams["Algorithm"] or ""])
    return
  end
  local key = SWITCH_COMMANDS[strCommand]
  if key then
    local state = string.lower(tParams["State"] or "")
    if state == "on" or state == "off" or state == "toggle" then send(key .. " " .. state) end
  end
end

-- Lifecycle -------------------------------------------------------------------

function OnDriverInit(strDIT)
  for _, name in ipairs({ "POWER", "MUTE", "NIGHT", "LOUDNESS", "SPATIAL", "ROOM_EQ", "THX_AVAILABLE" }) do
    C4:AddVariable(name, "0", "BOOL")
  end
  C4:AddVariable("VOLUME", "0", "INT")
  for _, name in ipairs({ "SOURCE", "SOURCE_NAME", "PRESET", "PRESET_NAME", "MEDIA_TITLE", "MEDIA_ARTIST",
    "PLAYBACK", "INPUT_FORMAT", "INPUT_FORMAT_NAME", "SPATIAL_ALGORITHM" }) do
    C4:AddVariable(name, "", "STRING")
  end
end

function OnDriverLateInit(strDIT)
  C4:UpdateProperty("Driver Version", DRIVER_VERSION)
  gDebug = Properties["Debug Mode"] == "On"
  for _, name in pairs(PRESET_PROPERTIES) do show_property(name, nil) end
  for _, name in ipairs({ "Maximum Volume", "Volume at Startup", "Startup Volume Level", "Spatial Algorithm",
    "THX Available", "Optical Input Format" }) do
    show_property(name, nil)
  end
  connect()
end

function OnDriverDestroyed(strDIT)
  gRetryTimer = cancel(gRetryTimer)
  gPingTimer = cancel(gPingTimer)
  gRampTimer = cancel(gRampTimer)
  gInfoTimer = cancel(gInfoTimer)
end

function OnPropertyChanged(strProperty)
  if strProperty == "Debug Mode" then
    gDebug = Properties["Debug Mode"] == "On"
  elseif strProperty == "Password" and gOnline then
    C4:NetDisconnect(NET, PORT)
    OnConnectionStatusChanged(NET, PORT, "OFFLINE")
  elseif strProperty == "Maximum Volume" then
    write_setting("max_volume", Properties[strProperty])
  elseif strProperty == "Volume at Startup" or strProperty == "Startup Volume Level" then
    local mode = Properties["Volume at Startup"]
    if mode == STARTUP_LAST then
      write_setting("power_on_volume", "last")
    elseif mode == STARTUP_FIXED then
      write_setting("power_on_volume", Properties["Startup Volume Level"])
    elseif gState.power_on_volume ~= "limit" then
      sync_settings() -- the range is set in the Octavio app only
    end
  elseif strProperty == "Spatial Algorithm" then
    write_setting("spatial_algorithm", reverse(ALGORITHMS)[Properties[strProperty]])
  else
    for key, name in pairs(PRESET_PROPERTIES) do
      if name == strProperty then write_setting(key, reverse(PRESET_CHOICES)[Properties[strProperty]]) end
    end
  end
end
