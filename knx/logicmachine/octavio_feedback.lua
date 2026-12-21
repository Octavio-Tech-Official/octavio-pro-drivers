--[[
Octavio Bridge / StreamG2 — KNX status feedback (LogicMachine, Wiser for KNX).

Resident script, sleep interval 0. Keeps one TCP connection to the product
(port 23); the product sends its full state on connect, then one line per
change ("volume 42", "power on"...). Each change is written to its status
group address, only when it differs (grp.checkwrite). The preset names are
read again every minute: they can be changed in the Octavio app.
]]

local IP = '192.168.1.50'   -- product address (use a DHCP reservation)
local PASSWORD = ''         -- only if a password is enabled on the product (Octavio app)

-- Name of the active preset, DPT 16.001 (14 characters: longer names are cut).
-- Set to nil if not used.
local PRESET_NAME_GA = '1/2/10'
local CUSTOM_NAME = 'Modified'  -- "Modified settings" does not fit in 14 characters
local INFO_SECONDS = 60

-- Device key → { status group address, function(text) returning the KNX value }
local on = function(v) return v == 'on' end
local STATUS = {
  power    = { '1/2/1', function(v) return v == 'on' end },           -- 1.001
  volume   = { '1/2/2', tonumber },                                    -- 5.001 0-100 %
  mute     = { '1/2/4', on },                                          -- 1.001
  source   = { '1/2/5', function(v)                                    -- 5.010 1-4, 0 = streaming
    return ({ spdif = 1, aux1 = 2, aux2 = 3, usbc = 4, stream = 0 })[v]
  end },
  preset   = { '1/2/6', function(v) return tonumber(v) or 0 end },    -- 5.010 1-3, 0 = custom
  night    = { '1/2/7', on },                                          -- 1.001
  loudness = { '1/2/8', on },                                          -- 1.001
  spatial  = { '1/2/9', on },                                          -- 1.001
}

local function knx_text(s)
  local out, n = {}, 0
  for ch in s:gmatch('[%z\1-\127\194-\244][\128-\191]*') do -- UTF-8 characters
    n = n + 1
    if n > 14 then break end
    out[n] = ch
  end
  return table.concat(out)
end

local function write_preset_name()
  if not PRESET_NAME_GA or not active_preset then return end
  local n = tonumber(active_preset)
  local name = CUSTOM_NAME
  if n then name = preset_names[n] end -- nil until the "info ?" reply
  if name then grp.checkwrite(PRESET_NAME_GA, knx_text(name)) end
end

if not sock then
  preset_names = preset_names or {}
  sock = require('socket').tcp()
  sock:settimeout(5)
  local ok, err = sock:connect(IP, 23)
  if not ok then
    alert('[octavio] connection failed: %s', tostring(err))
    sock:close()
    sock = nil
    os.sleep(10)
    return
  end
  sock:send('client knx\r') -- lets Octavio support know which system is used
  if PASSWORD ~= '' then sock:send('auth ' .. PASSWORD .. '\r') end
  sock:send('info ?\r')
  info_at = os.time()
  sock:settimeout(30) -- no line for 30 s: ping, the product answers "pong"
end

if os.time() - info_at >= INFO_SECONDS then
  sock:send('info ?\r')
  info_at = os.time()
end

local line, err = sock:receive('*l') -- splits on LF, drops the CR
if line then
  local key, value = line:match('^(%S+)%s+(.+)$')
  local s = key and STATUS[key]
  if s and value ~= 'unknown' then
    local knx = s[2](value)
    if knx ~= nil then grp.checkwrite(s[1], knx) end
    if key == 'preset' then
      active_preset = value
      write_preset_name()
    end
  elseif key == 'info' then
    local n, name = value:match('^preset(%d) (.+)$')  -- not "preset1_icon movie"
    if n then
      preset_names[tonumber(n)] = name
      write_preset_name()
    end
  elseif key == 'error' then
    alert('[octavio] %s', line)
  end
elseif err == 'timeout' then
  sock:send('ping\r')
else
  alert('[octavio] connection lost: %s', tostring(err))
  sock:close()
  sock = nil
  os.sleep(5)
end
