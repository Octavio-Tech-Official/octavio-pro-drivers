--[[
Test harness: loads Octavio.qplug under Lua 5.3 with a stand-in for the Q-SYS
runtime (TcpSocket, Timer, Controls, Properties), connected to a real device.

  lua5.3 test/harness.lua <device-ip>     (OCTAVIO_PASSWORD=... if a password is set,
                                           OCTAVIO_PORT=... if the text port is not 23)
]]

local socket = require("socket")
local HOST = arg[1] or "192.168.1.50"
local now = socket.gettime

-- Design time, for both models.
local function props(model)
  return { Model = { Value = model }, Password = { Value = os.getenv("OCTAVIO_PASSWORD") or "" }, ["Debug Print"] = { Value = "None" } }
end
local src = assert(io.open("Octavio.qplug")):read("a")
assert(load(src, "Octavio.qplug"))() -- defines the design-time functions (Controls is nil)
for _, model in ipairs({ "Bridge", "StreamG2" }) do
  local p = props(model)
  local ctrls = GetControls(p)
  local layout, graphics = GetControlLayout(p)
  local missing = {}
  for _, c in ipairs(ctrls) do
    local names = { c.Name }
    if c.Count then names = {} for i = 1, c.Count do names[i] = c.Name .. " " .. i end end
    for _, n in ipairs(names) do if not layout[n] then table.insert(missing, n) end end
  end
  print(string.format("design %-8s %d controls, %d graphics, %s, name %q", model, #ctrls, #graphics,
    #missing == 0 and "every control laid out" or ("not laid out: " .. table.concat(missing, ",")), GetPrettyName(p)))
end

-- Runtime stand-ins.
local timers = {}
Timer = {}
function Timer.New()
  local t = { running = false }
  function t:Start(s) self.period = s; self.at = now() + s; self.running = true end
  function t:Stop() self.running = false end
  function t:IsRunning() return self.running end
  table.insert(timers, t)
  return t
end
function Timer.CallAfter(fn, s) local t = Timer.New(); t.once = fn; t:Start(s) end

TcpSocket = { Events = { Connected = "Connected", Reconnect = "Reconnect", Data = "Data", Closed = "Closed", Error = "Error", Timeout = "Timeout" },
  EOL = { CrLf = "CrLf" } }
local sockets = {}
function TcpSocket.New()
  local s = { IsConnected = false, buf = "" }
  function s:Connect(ip, port)
    port = tonumber(os.getenv("OCTAVIO_PORT")) or port
    self.raw = assert(socket.tcp())
    self.raw:settimeout(2)
    assert(self.raw:connect(ip, port))
    self.raw:settimeout(0.02)
    self.IsConnected = true
    self.EventHandler(self, TcpSocket.Events.Connected)
  end
  function s:Disconnect() if self.raw then self.raw:close() end self.IsConnected = false end
  function s:Write(data) assert(self.IsConnected, "write while disconnected"); self.raw:send(data) end
  function s:ReadLine(eol)
    local i = self.buf:find("\r?\n")
    if not i then return nil end
    local line = self.buf:sub(1, i - 1)
    self.buf = self.buf:sub(self.buf:find("\n", i) + 1)
    return line
  end
  table.insert(sockets, s)
  return s
end

local function newControl(name)
  local c = { Value = 0, String = "", Choices = {} }
  return setmetatable({}, {
    __index = function(_, k)
      if k == "Boolean" then return c.Value ~= 0 end
      if k == "Value" and c.String ~= "" and tonumber(c.String) then return tonumber(c.String) end
      return c[k]
    end,
    __newindex = function(_, k, v)
      if k == "Boolean" then c.Value = v and 1 or 0
      elseif k == "Value" then c.Value = v; c.String = tostring(v)
      else c[k] = v end
    end,
  })
end
Controls = setmetatable({}, { __index = function(t, k) local c = newControl(k); rawset(t, k, c); return c end })
Properties = props("Bridge")
Controls.IPAddress.String = HOST

local function pump(seconds)
  local stop = now() + seconds
  while now() < stop do
    for _, s in ipairs(sockets) do
      if s.IsConnected then
        local data, err, partial = s.raw:receive(4096)
        local chunk = data or partial
        if chunk and #chunk > 0 then s.buf = s.buf .. chunk; s.EventHandler(s, TcpSocket.Events.Data) end
      end
    end
    for _, t in ipairs(timers) do
      if t.running and now() >= t.at then
        if t.once then t.running = false; t.once() else t.at = now() + t.period; t.EventHandler(t) end
      end
    end
    socket.sleep(0.01)
  end
end

local function show(label)
  print(string.format("%-28s status=%d power=%s volume=%d mute=%s source=%s preset=%s night=%s",
    label, Controls.Status.Value, tostring(Controls.Power.Boolean), math.floor(Controls.Volume.Value),
    tostring(Controls.Mute.Boolean), Controls.Source.String, Controls.Preset.String, tostring(Controls.NightMode.Boolean)))
end

local function showSettings(label)
  print(string.format("%-28s playing=%s title=%q roomeq=%s max=%d onvol=%d keep=%s boot=%s optical=%s rca1=%s"
    .. " format=%s algo=%s thx=%s", label, tostring(Controls.Playing.Boolean), Controls.Title.String,
    tostring(Controls.RoomCalibration.Boolean), math.floor(Controls.MaxVolume.Value),
    math.floor(Controls.PowerOnVolume.Value), tostring(Controls.KeepVolume.Boolean), Controls.BootPreset.String,
    Controls.PresetForOptical.String, Controls.PresetForRCA1.String, Controls.InputFormat.String,
    Controls.SpatialAlgorithm.String, tostring(Controls.THXAvailable.Boolean)))
end

-- User actions: set the control as the UI would, then raise its event.
local function user(name, field, value)
  Controls[name][field] = value
  Controls[name].EventHandler(Controls[name])
  pump(1.2)
end

assert(load(src, "Octavio.qplug"))() -- runtime section (Controls present)
pump(2)
show("connected")
print("   preset choices: " .. table.concat(Controls.Preset.Choices, ", "))
print("   preset buttons: " .. tostring(Controls["PresetSelect 1"].Legend) .. ", "
  .. tostring(Controls["PresetSelect 2"].Legend) .. ", " .. tostring(Controls["PresetSelect 3"].Legend))
local volume0 = Controls.Volume.Value
user("Volume", "Value", 30); show("Volume 30")
user("VolumeUp", "Value", 1); Controls.VolumeUp.Value = 0; Controls.VolumeUp.EventHandler(Controls.VolumeUp); pump(1); show("VolumeUp press/release")
user("VolumeDown", "Value", 1); pump(0.8); Controls.VolumeDown.Value = 0; Controls.VolumeDown.EventHandler(Controls.VolumeDown); pump(1); show("VolumeDown held ~2 s")
user("Mute", "Boolean", true); show("Mute on")
user("Mute", "Boolean", false); show("Mute off")
user("PresetSelect 1", "Value", 1); show("PresetSelect 1")
user("Preset", "String", Controls.Preset.Choices[2]); show("Preset combo: " .. Controls.Preset.Choices[2])
user("NightMode", "Boolean", true); show("Night on")
user("NightMode", "Boolean", false); show("Night off")
showSettings("settings")
print("   boot preset choices: " .. table.concat(Controls.BootPreset.Choices, ", "))
user("PlayPause", "Value", 1); showSettings("PlayPause")
user("PlayPause", "Value", 1); showSettings("PlayPause")
user("RoomCalibration", "Boolean", false); showSettings("Room calibration off")
user("RoomCalibration", "Boolean", true); showSettings("Room calibration on")
user("MaxVolume", "Value", 80); showSettings("MaxVolume 80")
user("PowerOnVolume", "Value", 25); showSettings("PowerOnVolume 25")
user("KeepVolume", "Boolean", true); showSettings("KeepVolume on")
user("KeepVolume", "Boolean", false); showSettings("KeepVolume off (current volume)")
user("KeepVolume", "Boolean", true); showSettings("KeepVolume on")
user("MaxVolume", "Value", 100); showSettings("MaxVolume 100")
user("BootPreset", "String", Controls.BootPreset.Choices[2]); showSettings("BootPreset " .. Controls.BootPreset.Choices[2])
user("BootPreset", "String", "None"); showSettings("BootPreset None")
user("PresetForRCA1", "String", Controls.Preset.Choices[2]); showSettings("PresetForRCA1 " .. Controls.Preset.Choices[2])
user("PresetForOptical", "String", Controls.Preset.Choices[2]); showSettings("PresetForOptical (clears RCA 1)")
user("PresetForOptical", "String", "None"); showSettings("PresetForOptical None")
user("SpatialAlgorithm", "String", "THX Spatial Audio"); pump(4); showSettings("Algorithm THX")
user("SpatialAlgorithm", "String", "StereoToSpatial by IRCAM"); pump(4); showSettings("Algorithm IRCAM")
user("Source", "String", "RCA 1"); pump(1); show("Source RCA 1")
user("Source", "String", "RCA 2"); pump(1); show("Source RCA 2")
user("Volume", "Value", volume0); show("restore volume")
