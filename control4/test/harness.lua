--[[
Test harness: runs src/driver.lua under Lua 5.1 with a stand-in for the
Control4 API, connected to a real device over TCP.

  lua5.1 test/harness.lua <device-ip>     (OCTAVIO_PASSWORD=... if a password is set)

Prints what the driver sends to the proxy, so a run against a Bridge shows
the full command → device → feedback loop. Not part of the .c4z.
]]

local socket = require("socket")
local HOST = arg[1] or "192.168.1.50"

local timers = {}
local sock
local proxyLog = {}
Properties = { ["Password"] = os.getenv("OCTAVIO_PASSWORD") or "", ["Debug Mode"] = "Off" }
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
  local ok, err = sock:connect(HOST, port)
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
