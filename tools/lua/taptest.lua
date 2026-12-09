-- taptest.lua: speed cost of a read tap on work RAM (BZ_TAP_HI = top address, 0 = no tap).
-- Natural play (nmi.lua longplay); counts tapped reads.
dofile(os.getenv("BZ_HOME") .. "/lua/nmi.lua")
local M = dofile(os.getenv("BZ_HOME") .. "/lua/bzlib.lua")
local hi = tonumber(os.getenv("BZ_TAP_HI") or "0")
local n = 0
if hi > 0 then
  M.tt = M.mem:install_read_tap(0x0000, hi, "taptest", function(off, data, mask) n = n + 1; return data end)
end
M.on_stop(function() M.log("taptest.txt", string.format("hi=%04X reads=%d emu=%.1f", hi, n, M.t())) end)
