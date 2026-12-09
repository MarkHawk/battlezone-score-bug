-- probe_trap.lua: read-only probe of the protection variables (bzone/bzonea addresses).
-- Runs lua/nmi.lua (longplay, inputs only) and once a second logs TRAP1 ($0370), TRAP2
-- ($02ED/$02EE), the first vector RAM bytes ($2000/$2001), credits, NOR2D3, ATRACT, SUPER.
-- Writes nothing to emulated memory.
dofile(os.getenv("BZ_HOME") .. "/lua/nmi.lua")
local sp = manager.machine.devices[":maincpu"].spaces["program"]
local out = io.open(os.getenv("BZ_OUT") .. "/trap.csv", "w")
out:write("t,trap1,trap2lo,trap2hi,vec2000,vec2001,crdt,nor2d3,atract,super,logo\n")
local last = -1
emu.register_frame_done(function()
  local t = manager.machine.time:as_double()
  if math.floor(t) == last then return end
  last = math.floor(t)
  local r = function(a) return sp:read_u8(a) end
  out:write(string.format("%d,%02X,%02X,%02X,%02X,%02X,%d,%02X,%02X,%02X,%02X\n", last, r(0x370), r(0x2ED), r(0x2EE),
    r(0x2000), r(0x2001), r(0x0E), r(0x2EC), r(0xCE), r(0x345), r(0x34B)))
  out:flush()
end)
