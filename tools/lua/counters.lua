-- counters.lua: census of RAM counters and timers (for the run-3 long session).
-- Plays as nmi.lua in longplay mode (bot games with attract in between, no RAM writes) and
-- watches every write to $0000-$03FF. For each byte it counts +1 steps, -1 steps and other
-- changes, wraps (FF->00 going up, 00->FF going down), and the time between wraps, split by
-- attract and game. Writes counters.csv on stop. Inputs only.
local NMI = dofile(os.getenv("BZ_HOME") .. "/lua/nmi.lua")
local mach = manager.machine
local mem = mach.devices[":maincpu"].spaces["program"]
local out = os.getenv("BZ_OUT") or "."
local st = {}
for a = 0, 0x3FF do st[a] = { v = mem:read_u8(a), up = 0, dn = 0, other = 0, same = 0, wrap_up = 0, wrap_dn = 0,
  first_wrap = nil, last_wrap = nil, att = 0, game = 0 } end
local function attract() return (mem:read_u8(0xCE) & 0x80) == 0 end
KEEP_COUNTERS_TAP = mem:install_write_tap(0x0000, 0x03FF, "counters", function(o, d)
  local s = st[o]
  local old = s.v
  if d == old then s.same = s.same + 1
  elseif d == ((old + 1) & 0xFF) then
    s.up = s.up + 1
    if old == 0xFF then
      s.wrap_up = s.wrap_up + 1
      local t = mach.time:as_double(); s.first_wrap = s.first_wrap or t; s.last_wrap = t
    end
  elseif d == ((old - 1) & 0xFF) then
    s.dn = s.dn + 1
    if old == 0x00 then
      s.wrap_dn = s.wrap_dn + 1
      local t = mach.time:as_double(); s.first_wrap = s.first_wrap or t; s.last_wrap = t
    end
  else s.other = s.other + 1 end
  if attract() then s.att = s.att + 1 else s.game = s.game + 1 end
  s.v = d
  return d
end)
local function dump()
  local f = assert(io.open(out .. "/counters.csv", "w"))
  f:write("addr,up,down,other,same,wrap_up,wrap_down,mean_wrap_s,writes_attract,writes_game\n")
  for a = 0, 0x3FF do
    local s = st[a]
    local steps = s.up + s.dn
    if steps >= 20 and steps >= 0.8 * (steps + s.other) then
      local w = s.wrap_up + s.wrap_dn
      local per = (w >= 2) and string.format("%.3f", (s.last_wrap - s.first_wrap) / (w - 1)) or ""
      f:write(string.format("%04X,%d,%d,%d,%d,%d,%d,%s,%d,%d\n", a, s.up, s.dn, s.other, s.same, s.wrap_up, s.wrap_dn, per, s.att, s.game))
    end
  end
  f:close()
end
KEEP_COUNTERS_SUB = emu.add_machine_stop_notifier(dump)   -- keep the subscription alive
