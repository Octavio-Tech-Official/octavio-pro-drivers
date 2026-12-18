--[[
Octavio Bridge / StreamG2 — KNX status feedback (LogicMachine, Wiser for KNX).

Resident script, sleep interval 0. Keeps one TCP connection to the product
(port 23); the product sends its full state on connect, then one line per
change ("volume 42", "power on"...). Each change is written to its status
group address, only when it differs (grp.checkwrite).
]]

local IP = '192.168.1.50'   -- product address (use a DHCP reservation)
local TOKEN = ''            -- only if the installer enabled a token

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

if not sock then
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
  if TOKEN ~= '' then sock:send('auth ' .. TOKEN .. '\r') end
  sock:settimeout(30) -- no line for 30 s: ping, the product answers "pong"
end

local line, err = sock:receive('*l') -- splits on LF, drops the CR
if line then
  local key, value = line:match('^(%S+)%s+(.+)$')
  local s = key and STATUS[key]
  if s and value ~= 'unknown' then
    local knx = s[2](value)
    if knx ~= nil then grp.checkwrite(s[1], knx) end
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
