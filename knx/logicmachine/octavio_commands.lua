--[[
Octavio Bridge / StreamG2 — KNX commands (LogicMachine, Wiser for KNX).

Event script: attach it to the tag "octavio" and give that tag to every
command group address below. Each write on one of them sends the matching
command to the product over HTTP (port 8091).

Status group addresses are written by octavio_feedback.lua (resident
script); keep command and status addresses distinct.
]]

local IP = '192.168.1.50'   -- product address (use a DHCP reservation)
local PASSWORD = ''         -- only if a password is enabled on the product (Octavio app)

local VOLUME_STATUS_GA = '1/2/2' -- read when "keep previous volume" is switched off

-- Command group address → function(value) returning "key/value", or nil.
local onoff = function(on, off)
  return function(v) return (v == true or v == 1) and on or off end
end
local preset_or_none = function(key) -- 5.010: 0 none, 1-3 preset
  return function(v)
    local p = ({ [0] = 'none', '1', '2', '3' })[v]
    return p and (key .. '/' .. p)
  end
end
local COMMANDS = {
  ['1/1/1'] = function(v) return 'power/' .. onoff('on', 'standby')(v) end,   -- 1.001 power
  ['1/1/2'] = function(v) return 'volume/' .. math.floor(v + 0.5) end,        -- 5.001 volume 0-100 %
  ['1/1/3'] = 'relative_volume',                                              -- 3.007 volume +/-
  ['1/1/4'] = function(v) return 'mute/' .. onoff('on', 'off')(v) end,        -- 1.001 mute
  ['1/1/5'] = function(v)                                                     -- 5.010 input 1-4 (Bridge)
    local s = ({ 'spdif', 'aux1', 'aux2', 'usbc' })[v]
    return s and ('source/' .. s)
  end,
  ['1/1/6'] = function(v)                                                     -- 5.010 preset 1-3 (Bridge)
    return (v >= 1 and v <= 3) and ('preset/' .. v) or nil
  end,
  ['1/1/7'] = function(v) return 'night/' .. onoff('on', 'off')(v) end,       -- 1.001 night mode (Bridge)
  ['1/1/8'] = function(v) return 'loudness/' .. onoff('on', 'off')(v) end,    -- 1.001 loudness (Bridge)
  ['1/1/9'] = function(v) return 'spatial/' .. onoff('on', 'off')(v) end,     -- 1.001 spatial (Bridge)
  ['1/1/11'] = function(v) return 'room_eq/' .. onoff('on', 'off')(v) end,    -- 1.001 room calibration (Bridge)
  ['1/1/12'] = function(v) return 'playback/' .. onoff('play', 'pause')(v) end, -- 1.010 play / pause
  ['1/1/13'] = function() return 'playback/next' end,                         -- 1.017 next track
  ['1/1/14'] = function() return 'playback/previous' end,                     -- 1.017 previous track
  ['1/1/16'] = function(v) return 'max_volume/' .. math.floor(v + 0.5) end,   -- 5.001 maximum volume
  ['1/1/17'] = function(v) return 'power_on_volume/' .. math.floor(v + 0.5) end, -- 5.001 volume on startup
  ['1/1/18'] = function(v)                                                    -- 1.001 keep previous volume
    if v == true or v == 1 then return 'power_on_volume/last' end
    local volume = grp.getvalue(VOLUME_STATUS_GA) -- off: start at the current volume
    return volume and ('power_on_volume/' .. math.floor(volume + 0.5))
  end,
  ['1/1/19'] = preset_or_none('boot_preset'),                                 -- 5.010 preset at startup (Bridge)
  ['1/1/20'] = preset_or_none('auto_preset_spdif'),                           -- 5.010 preset for Optical (Bridge)
  ['1/1/21'] = preset_or_none('auto_preset_aux1'),                            -- 5.010 preset for RCA 1 (Bridge)
  ['1/1/22'] = preset_or_none('auto_preset_aux2'),                            -- 5.010 preset for RCA 2 (Bridge)
  ['1/1/23'] = preset_or_none('auto_preset_usbc'),                            -- 5.010 preset for USB-C (Bridge)
  ['1/1/24'] = preset_or_none('auto_preset_stream'),                          -- 5.010 preset for Streaming (Bridge)
  ['1/1/26'] = function(v)                                                    -- 5.010 1 IRCAM, 2 THX (Bridge)
    local a = ({ 'ircam', 'thx' })[v]
    return a and ('spatial_algorithm/' .. a)
  end,
}

local http = require('socket.http')
http.TIMEOUT = 15 -- waking up or changing the spatial algorithm takes a few seconds

local function send(path)
  local url = 'http://' .. IP .. ':8091/v1/cmd/' .. path .. '?client=knx'
  if PASSWORD ~= '' then url = url .. '&token=' .. PASSWORD end
  local body, code = http.request(url)
  if code ~= 200 then
    alert('[octavio] %s -> %s %s', path, tostring(code), tostring(body))
  end
end

local cmd = COMMANDS[event.dst]
if cmd == 'relative_volume' then
  -- 3.007: bit 3 = up, bits 0-2 = step (0 = stop). One step per telegram.
  local raw = tonumber(event.datahex, 16) or 0
  if raw % 8 ~= 0 then send(raw >= 8 and 'volume/up' or 'volume/down') end
elseif cmd then
  local path = cmd(event.getvalue())
  if path then send(path) end
end
