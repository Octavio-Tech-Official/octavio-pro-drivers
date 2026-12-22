--[[
Runs both LogicMachine scripts under Lua 5.1 with stand-ins for grp, event,
alert and os.sleep, against a real device.

  lua5.1 test_harness.lua <device-ip> [http-port tcp-port]   (ports: 8091 23)
]]

local socket = require('socket')
local IP = arg[1] or '192.168.1.50'
local HTTP_PORT, TCP_PORT = arg[2] or '8091', arg[3] or '23'
local bus = {}

local function load_script(name)
  local src = assert(io.open(name)):read('*a'):gsub("'192%.168%.1%.50'", "'" .. IP .. "'")
    :gsub(':8091/', ':' .. HTTP_PORT .. '/'):gsub('connect%(IP, 23%)', 'connect(IP, ' .. TCP_PORT .. ')')
  return assert(loadstring(src, name))
end
local commands, feedback = load_script('octavio_commands.lua'), load_script('octavio_feedback.lua')

function alert(fmt, ...) print('ALERT ' .. string.format(fmt, ...)) end
function log(...) print(...) end
os.sleep = socket.sleep
grp = {}
function grp.getvalue(ga) return bus[ga] end
function grp.checkwrite(ga, value)
  if bus[ga] ~= value then
    bus[ga] = value
    print(string.format('   bus %s = %s', ga, tostring(value)))
  end
end

-- Resident script: re-run until a pause in the traffic.
local function resident(seconds)
  local stop = socket.gettime() + seconds
  while socket.gettime() < stop do
    if sock then sock:settimeout(0.3) end
    feedback()
  end
end

local function write(ga, value, datahex, label)
  print('== ' .. label)
  event = { dst = ga, datahex = datahex or '', getvalue = function() return value end }
  commands()
  resident(1.5)
end

print('== connect: full state')
resident(2)
local volume0 = bus['1/2/2']
write('1/1/2', 30, nil, 'volume 30 % (5.001)')
write('1/1/3', nil, '09', 'volume + (3.007 up, step 1)')
write('1/1/3', nil, '01', 'volume - (3.007 down, step 1)')
write('1/1/3', nil, '00', 'volume stop (3.007, no command)')
write('1/1/4', true, nil, 'mute on')
write('1/1/4', false, nil, 'mute off')
write('1/1/6', 1, nil, 'preset 1')
write('1/1/6', 2, nil, 'preset 2')
write('1/1/7', true, nil, 'night on')
write('1/1/7', false, nil, 'night off')
write('1/1/11', false, nil, 'room calibration off')
write('1/1/11', true, nil, 'room calibration on')
write('1/1/12', false, nil, 'pause (1.010)')
write('1/1/12', true, nil, 'play (1.010)')
write('1/1/13', true, nil, 'next (1.017)')
write('1/1/14', true, nil, 'previous (1.017)')
write('1/1/16', 80, nil, 'maximum volume 80')
write('1/1/17', 25, nil, 'volume on startup 25')
write('1/1/18', true, nil, 'keep previous volume on')
write('1/1/18', false, nil, 'keep previous volume off (current volume)')
write('1/1/16', 100, nil, 'maximum volume 100')
write('1/1/18', true, nil, 'keep previous volume on')
write('1/1/19', 1, nil, 'preset at startup 1')
write('1/1/19', 0, nil, 'preset at startup none')
write('1/1/21', 2, nil, 'preset for RCA 1 = 2')
write('1/1/20', 2, nil, 'preset for Optical = 2 (clears RCA 1)')
write('1/1/20', 0, nil, 'preset for Optical none')
write('1/1/26', 2, nil, 'spatial algorithm THX (refused when thx_available is no)')
resident(5)
write('1/1/26', 1, nil, 'spatial algorithm IRCAM')
resident(5)
write('1/1/5', 2, nil, 'input 2 (RCA 1)')
write('1/1/5', 3, nil, 'input 3 (RCA 2)')
write('1/1/2', volume0, nil, 'restore volume ' .. tostring(volume0))
