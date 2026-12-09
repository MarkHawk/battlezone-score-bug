-- selftest.lua: FAULT-INJECTED. What the power-on self-test (BZSTST.MAC) reports for a RAM fault.
-- Sets the Service Mode switch, resets, and corrupts reads of one RAM byte:
--   BZ_STF_ADDR  hex address (default B9, HITS+1)
--   BZ_STF_BITS  hex mask of the bits that are faulty (default 01: D0, the low-nibble chip
--                under the two-2114 assumption; 80 = D7, the high-nibble chip)
--   BZ_STF_KIND  stuck1 | stuck0 | flip (flip: the faulty bits read inverted)
--   BZ_STF_P     probability that a read of the byte is faulty (1 = hard fault)
-- Logs every write to POKEY $1820-$182F (the zero-page test reports by tone: AUDF1 $82 = nibble
-- good, $12 = nibble bad), the faults injected, and screen snapshots at 2, 5, 10 and 20 s.
if package.loaded.bz_selftest_started then return end
package.loaded.bz_selftest_started = true
local mach = manager.machine
local cpu = mach.devices[":maincpu"]
local mem = cpu.spaces["program"]
local out = os.getenv("BZ_OUT") or "."
local ADDR = tonumber(os.getenv("BZ_STF_ADDR") or "B9", 16)
local BITS = tonumber(os.getenv("BZ_STF_BITS") or "01", 16)
local KIND = os.getenv("BZ_STF_KIND") or "stuck1"
local P = tonumber(os.getenv("BZ_STF_P") or "1")
local seed = tonumber(os.getenv("BZ_SEED") or "1")
math.randomseed(seed)
local function log(f, s) local h = io.open(out .. "/" .. f, "a"); h:write(s, "\n"); h:close() end
log("run.txt", string.format("FAULT-INJECTED self-test: addr=$%04X bits=%02X kind=%s p=%g", ADDR, BITS, KIND, P))

local sm = mach.ioport.ports[":IN0"].fields["Service Mode"]
sm.user_value = 0                                   -- On
local reads, faults = 0, 0
ST_TAP = mem:install_read_tap(ADDR, ADDR, "stfault", function(o, d)
  reads = reads + 1
  if P < 1 and math.random() >= P then return d end
  local v = d
  if KIND == "stuck1" then v = d | BITS elseif KIND == "stuck0" then v = d & ~BITS & 0xFF else v = d ~ BITS end
  if v ~= d then
    faults = faults + 1
    if faults <= 50 then log("faults.csv", string.format("%.6f,%04X,%02X,%02X", mach.time:as_double(), cpu.state["CURPC"].value, d, v)) end
  end
  return v
end)
ST_POKEY = mem:install_write_tap(0x1820, 0x182F, "stpokey", function(o, d)
  log("pokey.csv", string.format("%.6f,%04X,%04X,%02X", mach.time:as_double(), cpu.state["CURPC"].value, o, d))
  return d
end)
-- STEST2 stores the bad RAM number in $00 and the bad bits in $01: log the first writes
local nw = 0
ST_ZP = mem:install_write_tap(0x0000, 0x0002, "stzp", function(o, d)
  local pc = cpu.state["CURPC"].value
  if (pc == 0x7C85 or pc == 0x7C93 or pc == 0x7C95) and nw < 12 then nw = nw + 1; log("zp.csv", string.format("%.6f,%04X,%04X,%02X", mach.time:as_double(), pc, o, d)) end
  return d
end)
local snaps = { 2, 5, 10, 20 }
local si, reset_done = 1, false
ST_FRAME = emu.add_machine_frame_notifier(function()
  local t = mach.time:as_double()
  if not reset_done then reset_done = true; mach:soft_reset(); return end
  if si <= #snaps and t >= snaps[si] then
    manager.machine.screens[":screen"]:snapshot(string.format("t%02d.png", snaps[si])); si = si + 1
  end
end)
ST_STOP = emu.add_machine_stop_notifier(function()
  log("run.txt", string.format("reads of $%04X: %d, faulty reads: %d, final PC %04X, RAM $00 (bad RAM number)=%02X $01 (bad bits)=%02X",
    ADDR, reads, faults, cpu.state["CURPC"].value, mem:read_u8(0), mem:read_u8(1)))
end)
