-- adcglitch.lua (bzone/bzonea): fault injection for the "bad read of HITS+1 in the score
-- add" hypothesis. Natural play (lua/nmi.lua with BZ_LONGPLAY=1, inputs only). On the Nth
-- score add of the run (BZ_ADC_AFTER, default 3), the add's own read of HITS+1
-- (LDA $B9,X at $6016 or LDA $B9 at $612C) returns BZ_ADC_G instead of the RAM value.
-- Nothing else is changed: no RAM is written by this script, the low-byte add runs
-- normally, and ADC #0 / CLD / STA $B9 run on the corrupted value.
--   arm:     write to HITS ($B8) from $6014 or $612A (the low-byte store of the add)
--   corrupt: every read of $B9 while armed (LDA zp,X also does a dummy read of $B9 first)
--   disarm:  write to HITS+1 ($B9) from $601B or $6131
-- Without BZ_ADC_G it is a control run (same seed, no corruption).
-- 2 s after the injected add (control runs: the same add) the bot stops (nmi.lua's finish,
-- through the table nmi.lua returns), so that game runs out and BZ_INITIALS go into the table.
-- Crossing mode, BZ_ADC_CARRY=1: inject on the first add whose low-byte add carried (the add
-- that crosses a multiple of 100,000) instead of the Nth add. With BZ_ADC_PARK=hex, HITS ($B8
-- only) is set to that value 3 s into the first game so a crossing comes within a few kills:
-- RAM POKED (logged to pokes.csv and run.txt); HITS+1 is not touched. A control run in this
-- mode logs the natural crossing add instead.
-- Output: adc.csv (one line per add from arming on, plus the next 20 score adds).
local NMI = dofile(os.getenv("BZ_HOME") .. "/lua/nmi.lua")
local M = dofile(os.getenv("BZ_HOME") .. "/lua/bzlib.lua")
local G = os.getenv("BZ_ADC_G") and tonumber(os.getenv("BZ_ADC_G"), 16) or nil
local AFTER = tonumber(os.getenv("BZ_ADC_AFTER") or "3")
local CARRY = os.getenv("BZ_ADC_CARRY") == "1"
local PARK = os.getenv("BZ_ADC_PARK") and tonumber(os.getenv("BZ_ADC_PARK"), 16) or nil
local LO = { [0x6014] = true, [0x612A] = true }
local HI = { [0x601B] = true, [0x6131] = true }

local function adc0(g, c)   -- NMOS decimal ADC #0 (as tools/adcmodel.py)
  local al = (g & 15) + c
  if al > 9 then al = al + 6 end
  local ah = (g >> 4) + ((al > 15) and 1 or 0)
  if ah > 9 then ah = ah + 6 end
  return ((ah << 4) | (al & 15)) & 0xFF
end

local adds, armed, done, after_count = 0, false, false, 0
local parked, t_game = false, nil
local finish_req = false
local cur = nil
M.log("adc.csv", "time,event,pc,hits_old,hits_new,hi_old,read_ram,read_forced,carry_in,hi_written,expected,note")
local function line(ev, pc, extra) M.log("adc.csv", string.format("%.4f,%s,%04X,%s", M.t(), ev, pc, extra)) end

M.adc_w = M.mem:install_write_tap(0xB8, 0xB9, "adcw", function(off, data, mask)
  local pc, a, x, y, p = M.regs()
  if off == 0xB8 and LO[pc] then
    adds = adds + 1
    cur = { hits_old = M.rd(0xB8), hits_new = data, hi_old = M.rd(0xB9), c = p & 1, pc = pc }
    if not done and CARRY and cur.c == 1 then
      if G then armed = true; cur.forced = true else cur.ctrl = true end
    elseif G and not done and not CARRY and adds == AFTER then armed = true; cur.forced = true end
  elseif off == 0xB9 and HI[pc] and cur then
    local tag
    if cur.forced then
      tag = "INJECTED"; armed = false; done = true
    elseif cur.ctrl then
      tag = "control_crossing"; done = true
    elseif done then
      after_count = after_count + 1
      if after_count > 20 then cur = nil; return data end
      tag = "after"
    elseif CARRY then
      tag = PARK and parked and "before" or nil
    elseif adds >= AFTER - 1 then
      tag = G and "before" or "control"
    end
    -- finish on this game: stop playing 2 s after the injected (or control) add, so this
    -- game runs out and its score goes into the table with BZ_INITIALS
    if not finish_req and (cur.forced or cur.ctrl or (not G and not CARRY and adds == AFTER)) then
      finish_req = true; NMI.finish_at(M.t() + 2)
      M.log("run.txt", string.format("finish requested at %.2f s (2 s after the %s add)", M.t(), cur.forced and "injected" or "control"))
    end
    if tag then
      local src = cur.forced and G or cur.hi_old
      line(tag, pc, string.format("%02X,%02X,%02X,%02X,%s,%d,%02X,%02X,%s",
        cur.hits_old, cur.hits_new, cur.hi_old, cur.hi_old, cur.forced and string.format("%02X", G) or "",
        cur.c, data, adc0(src, cur.c), data == adc0(src, cur.c) and "matches model" or "DIFFERS FROM MODEL"))
    end
    cur = nil
  end
  return data
end)

M.adc_r = M.mem:install_read_tap(0xB9, 0xB9, "adcr", function(off, data, mask)
  if armed then
    local pc = M.regs()
    line("read", pc, string.format(",,,%02X,%02X,,,,", data, G))
    return G
  end
  return data
end)

-- BZ_ADC_PARK: RAM POKED, HITS only, once, 3 s into the first game
if PARK then
  M.on_frame(function()
    if parked then return end
    local game = (M.rd(M.RAM.ATRACT) & 0x80) ~= 0
    if not game then t_game = nil; return end
    t_game = t_game or M.t()
    if M.t() - t_game >= 3 then
      M.wr(0xB8, PARK); parked = true
      M.log("pokes.csv", string.format("%.4f,park,HITS=%02X,HITS+1=%02X (not touched)", M.t(), PARK, M.rd(0xB9)))
      M.log("run.txt", string.format("RAM POKED: HITS ($B8) set to %02X at %.2f s", PARK, M.t()))
    end
  end)
end
