--[[
Test harness: runs src/driver.lua under Lua 5.1 with a stand-in for the
Control4 API, connected to a real device over TCP.

  lua5.1 test/harness.lua <device-ip> [port]     (OCTAVIO_PASSWORD=... if a password is set)

Prints what the driver sends to the proxy, so a run against a Bridge shows
the full command → device → feedback loop. Not part of the .c4z.
]]

local socket = require("socket")
local HOST = arg[1] or "192.168.1.50"
local TCP_PORT = tonumber(arg[2]) -- default: the driver's port (23)

local timers = {}
local sock
local proxyLog = {}
Properties = { ["Password"] = os.getenv("OCTAVIO_PASSWORD") or "", ["Debug Mode"] = "Off",
  -- Bridge settings with their driver.xml defaults
  ["Maximum Volume"] = "100", ["Volume at Startup"] = "Previous volume", ["Startup Volume Level"] = "30",
  ["Preset at Startup"] = "None", ["Preset for Optical"] = "None", ["Preset for RCA 1"] = "None",
  ["Preset for RCA 2"] = "None", ["Preset for USB-C"] = "None", ["Preset for Streaming"] = "None",
  ["Spatial Algorithm"] = "StereoToSpatial by IRCAM", ["THX Available"] = "", ["Optical Input Format"] = "" }
local hidden = {}
local variables = {}

local function now() return math.floor(socket.gettime() * 1000) end

C4 = {}
function C4:GetTime() return now() end
function C4:SetTimer(ms, fn, repeating)
  local t = { at = now() + ms, ms = ms, fn = fn, rep = repeating, live = true }
  function t:Cancel() self.live = false end
  table.insert(timers, t)
  return t
end
function C4:SendToProxy(id, cmd, params, kind)
  local parts = {}
  for k, v in pairs(params) do table.insert(parts, k .. "=" .. v) end
  table.sort(parts)
  local line = cmd .. " " .. table.concat(parts, " ")
  table.insert(proxyLog, line)
end
function C4:SendToNetwork(id, port, data)
  assert(sock, "send while offline")
  sock:send(data)
end
function C4:GetBindingAddress(id) return HOST end
function C4:NetConnect(id, port)
  sock = assert(socket.tcp())
  sock:settimeout(2)
  local ok, err = sock:connect(HOST, TCP_PORT or port)
  if not ok then
    sock = nil
    OnConnectionStatusChanged(id, port, "OFFLINE")
    return
  end
  sock:settimeout(0.02)
  OnConnectionStatusChanged(id, port, "ONLINE")
end
function C4:NetDisconnect(id, port)
  if sock then sock:close() sock = nil end
end
function C4:UpdateProperty(name, value) Properties[name] = value end
function C4:SetPropertyAttribs(name, attrib) hidden[name] = attrib == 1 end
function C4:FireEvent(name) print("EVENT " .. name) end
function C4:AddVariable(name, value, kind) variables[name] = value end
function C4:SetVariable(name, value) variables[name] = value end

dofile("src/driver.lua")

local function pump(ms)
  local stop = now() + ms
  while now() < stop do
    if sock then
      local data, err, partial = sock:receive(4096)
      local chunk = data or partial
      if chunk and #chunk > 0 then ReceivedFromNetwork(6001, 23, chunk) end
      if err == "closed" then
        sock = nil
        OnConnectionStatusChanged(6001, 23, "OFFLINE")
      end
    else
      socket.sleep(0.02)
    end
    for _, t in ipairs(timers) do
      if t.live and now() >= t.at then
        if t.rep then t.at = now() + t.ms else t.live = false end
        t.fn(t, 0)
      end
    end
  end
end

local function step(label, fn, ms)
  proxyLog = {}
  fn()
  pump(ms or 1500)
  print("== " .. label)
  for _, l in ipairs(proxyLog) do
    if not string.find(l, "OUTPUT=7000") then print("   " .. l) end -- 4000 and 7000 are duplicates
  end
end

OnDriverInit("DIT_STARTUP")
step("connect: full state", function() OnDriverLateInit("DIT_STARTUP") end, 2500)
print("   properties: " .. tostring(Properties["Connection Status"]) .. " | presets: "
  .. tostring(Properties["Preset 1 Name"]) .. ", " .. tostring(Properties["Preset 2 Name"]) .. ", "
  .. tostring(Properties["Preset 3 Name"]) .. " | model " .. tostring(Properties["Model"]))
local volume0 = variables["VOLUME"]
step("SET_VOLUME_LEVEL 30", function() ReceivedFromProxy(5001, "SET_VOLUME_LEVEL", { LEVEL = "30", OUTPUT = "4000" }) end)
step("PULSE_VOL_UP", function() ReceivedFromProxy(5001, "PULSE_VOL_UP", {}) end)
step("START_VOL_DOWN, 1 s, STOP", function()
  ReceivedFromProxy(5001, "START_VOL_DOWN", {})
  pump(1000)
  ReceivedFromProxy(5001, "STOP_VOL_DOWN", {})
end)
step("MUTE_TOGGLE", function() ReceivedFromProxy(5001, "MUTE_TOGGLE", {}) end)
step("MUTE_OFF", function() ReceivedFromProxy(5001, "MUTE_OFF", {}) end)
step("SET_SURROUND_MODE 1", function() ReceivedFromProxy(5001, "SET_SURROUND_MODE", { SURROUND_MODE = "1" }) end)
step("Select Preset 2", function() ExecuteCommand("Select Preset", { Preset = "2" }) end)
step("Set Night Mode Toggle", function() ExecuteCommand("Set Night Mode", { State = "Toggle" }) end)
step("Set Night Mode Off", function() ExecuteCommand("Set Night Mode", { State = "Off" }) end)
local function setting(name)
  return name .. "=" .. tostring(Properties[name]) .. (hidden[name] and " (hidden)" or "")
end
local function show_settings()
  print("   " .. table.concat({ setting("Maximum Volume"), setting("Volume at Startup"),
    setting("Startup Volume Level"), setting("Preset at Startup"), setting("Preset for Optical"),
    setting("Preset for Streaming"), setting("Spatial Algorithm"), setting("THX Available"), setting("Optical Input Format") }, " | "))
  print("   vars: PLAYBACK=" .. tostring(variables["PLAYBACK"]) .. " MEDIA_TITLE=" .. tostring(variables["MEDIA_TITLE"])
    .. " MEDIA_ARTIST=" .. tostring(variables["MEDIA_ARTIST"]) .. " INPUT_FORMAT=" .. tostring(variables["INPUT_FORMAT"])
    .. " INPUT_FORMAT_NAME=" .. tostring(variables["INPUT_FORMAT_NAME"]) .. " SPATIAL_ALGORITHM="
    .. tostring(variables["SPATIAL_ALGORITHM"]) .. " THX_AVAILABLE=" .. tostring(variables["THX_AVAILABLE"]))
end
-- Composer edits a property: Properties holds the new value, then OnPropertyChanged.
local function set_property(name, value)
  Properties[name] = value
  OnPropertyChanged(name)
end
show_settings()
step("Playback Pause", function() ExecuteCommand("Playback", { Action = "Pause" }) end)
print("   PLAYBACK=" .. tostring(variables["PLAYBACK"]))
step("Playback Play/Pause", function() ExecuteCommand("Playback", { Action = "Play/Pause" }) end)
print("   PLAYBACK=" .. tostring(variables["PLAYBACK"]))
step("proxy SKIP_FWD", function() ReceivedFromProxy(5001, "SKIP_FWD", {}) end)
step("Maximum Volume 80", function() set_property("Maximum Volume", "80") end)
show_settings()
step("Startup: Fixed level 25", function()
  Properties["Startup Volume Level"] = "25"
  set_property("Volume at Startup", "Fixed level")
end)
show_settings()
step("Startup: Previous volume", function() set_property("Volume at Startup", "Previous volume") end)
step("Preset at Startup: Preset 1", function() set_property("Preset at Startup", "Preset 1") end)
step("Preset for Optical: Preset 2", function() set_property("Preset for Optical", "Preset 2") end)
show_settings()
step("Set Spatial Algorithm THX", function()
  ExecuteCommand("Set Spatial Algorithm", { Algorithm = "THX Spatial Audio" })
end, 8000)
show_settings()
step("Spatial Algorithm property: IRCAM", function() set_property("Spatial Algorithm", "StereoToSpatial by IRCAM") end, 8000)
step("restore settings", function()
  set_property("Maximum Volume", "100")
  set_property("Preset at Startup", "None")
  set_property("Preset for Optical", "None")
end)
show_settings()
step("SET_INPUT 3001 (RCA 1)", function() ReceivedFromProxy(5001, "SET_INPUT", { INPUT = "3001", OUTPUT = "4000" }) end, 2500)
step("SET_INPUT 3002 (RCA 2)", function() ReceivedFromProxy(5001, "SET_INPUT", { INPUT = "3002", OUTPUT = "4000" }) end, 2500)
step("restore volume " .. tostring(volume0), function()
  ReceivedFromProxy(5001, "SET_VOLUME_LEVEL", { LEVEL = volume0 })
end)
step("BINDING_CHANGE_ACTION (re-announce)", function() ReceivedFromProxy(5001, "BINDING_CHANGE_ACTION", {}) end, 300)
step("LUA_ACTION RECONNECT", function() ExecuteCommand("LUA_ACTION", { ACTION = "RECONNECT" }) end, 2000)
print("variables: VOLUME=" .. tostring(variables["VOLUME"]) .. " PRESET=" .. tostring(variables["PRESET"])
  .. " PRESET_NAME=" .. tostring(variables["PRESET_NAME"]) .. " SOURCE=" .. tostring(variables["SOURCE"])
  .. " SOURCE_NAME=" .. tostring(variables["SOURCE_NAME"]) .. " NIGHT=" .. tostring(variables["NIGHT"]))
OnDriverDestroyed("DIT_UPDATING")
