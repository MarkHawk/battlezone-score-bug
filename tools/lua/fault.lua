-- fault.lua: FAULT-INJECTED mode. Simulates marginal work RAM and counts the symptoms.
-- Nothing from this mode is a software reproduction: it corrupts what the CPU reads.
--
-- Play: lua/nmi.lua (set BZ_LONGPLAY=1 for natural play to game over and initials entry).
-- Fault: a read tap on BZ_FAULT_LO..BZ_FAULT_HI (default $0000-$03FF, all work RAM) corrupts
-- an eligible read with probability BZ_FAULT_P. The RAM itself is never written by this
-- script; only the value the CPU sees on that one read is wrong. Own RNG (xorshift32,
-- BZ_FAULT_SEED, default BZ_SEED), so a chunk replays exactly from its environment.
-- Models (BZ_FAULT_MODEL):
--   random  the read returns a random byte
--   bit     one random bit of the read is flipped
--   chiplo  "weak chip" holding D0-D3: those four bits are random, D4-D7 are right
--   chiphi  "weak chip" holding D4-D7
--           (assumption, not checked against the schematics: 1K of RAM built from two
--           2114 1Kx4 chips, one per nibble, so each chip holds the same 4 bits of every
--           address)
--   slow    slow RAM: half the time the read returns the previous bus value, otherwise a
--           random mix of previous and correct bits. The previous bus value is taken as
--           the low byte of the address, which is the operand byte just fetched for a
--           zero-page read (approximation for indexed and indirect reads)
--   nmiwin  bit flip, but only for reads within BZ_FAULT_WIN CPU cycles (default 200) after
--           the NMI starts (detected by the NMI's first PHA writing the stack)
--   vgwin   bit flip, only within BZ_FAULT_WIN cycles after the CPU starts the vector
--           generator (write to GOADD $1200), i.e. while it has just begun drawing.
--           (The math box is instantaneous in MAME, so "math box busy" cannot be gated.)
--   warmup  bit flip with a rate that rises with uptime (a part that gets worse as the board
--           warms): p(t) = BZ_FAULT_P * 10^(t / BZ_FAULT_RISE), BZ_FAULT_RISE emulated seconds
--           per factor of 10 (default 3600), capped at 1e-4
--   stored  stored-cell corruption, not a read fault: one bit of a RAM cell flips in place
--           (written through the debugger-free memory API, logged in faults.csv with pc ----).
--           Rate: BZ_FAULT_P * 1e7 flips per emulated hour (1e-7 -> 1 per hour). Half the
--           flips hit HITS ($B8-$BB) or the high-score table ($0300-$031D), so a long attract
--           period with the last score on screen is tested; the rest anywhere in the range.
-- Census (census.txt, events.csv), per symptom:
--   reset    PWRON runs again (watchdog or crash reset)
--   stall    no main-loop frame for more than 0.25 s of emulated time (hang or display stall)
--   logic    LIVES changes by other than -1/+1 outside the start path; detector notes/flags
--   lowbyte  a score add leaves HITS (low byte) with a delta that is not a legal award
--   topbyte  a score add writes HITS+1 other than the old value or old + 1 (BCD)
--   topclean topbyte with a legal low-byte delta, valid BCD, and the game carried on (no
--            reset and at least 20 s more play or a normal game over)
--   hex      HITS or HITS+1 holds a nibble above 9 after a write
--   table    the high-score table ($0300-$033B) has a bad BCD score byte or initial code
-- MAME reruns the autoboot script after every machine reset (watchdog or crash) while the
-- taps of the first run stay installed: install everything once per MAME process.
if package.loaded.bz_fault_started then return end
package.loaded.bz_fault_started = true
local NMI = dofile(os.getenv("BZ_HOME") .. "/lua/nmi.lua")
local M = dofile(os.getenv("BZ_HOME") .. "/lua/bzlib.lua")
local R, P = M.RAM, M.PC

local MODEL = os.getenv("BZ_FAULT_MODEL") or "bit"
local PR = tonumber(os.getenv("BZ_FAULT_P") or "1e-7")
local LO = tonumber(os.getenv("BZ_FAULT_LO") or "0x0000")
local HI = tonumber(os.getenv("BZ_FAULT_HI") or "0x03FF")
local WIN = (tonumber(os.getenv("BZ_FAULT_WIN") or "200")) / 1512000   -- cycles -> seconds
local seed = tonumber(os.getenv("BZ_FAULT_SEED") or os.getenv("BZ_SEED") or "1")
M.log("run.txt", string.format("FAULT-INJECTED: model=%s p=%g range=%04X-%04X win=%s seed=%d", MODEL, PR, LO, HI,
  os.getenv("BZ_FAULT_WIN") or "200", seed))

-- xorshift32
local st = (seed * 2654435761) & 0xFFFFFFFF
if st == 0 then st = 1 end
local function rnd32()
  st = st ~ ((st << 13) & 0xFFFFFFFF); st = st ~ (st >> 17); st = st ~ ((st << 5) & 0xFFFFFFFF)
  return st
end
local function rnd() return (rnd32() + 0.5) / 4294967296 end
local RISE = tonumber(os.getenv("BZ_FAULT_RISE") or "3600")
local function p_now()
  if MODEL ~= "warmup" then return PR end
  return math.min(1e-4, PR * 10 ^ (M.t() / RISE))
end
local function skip() local p = p_now(); return math.floor(math.log(rnd()) / math.log(1 - p)) end
local left = (MODEL == "stored") and math.huge or skip()

local c = setmetatable({}, { __index = function() return 0 end })
local function ev(kind, info)
  c[kind] = c[kind] + 1
  M.log("events.csv", string.format("%.4f,%s,%s", M.t(), kind, info or ""))
end
M.log("events.csv", "time,kind,info")
M.log("faults.csv", "time,pc,addr,true,returned")

local t_nmi, t_vg = -1, -1
local gated = (MODEL == "nmiwin" or MODEL == "vgwin")
M.fault_tap = M.mem:install_read_tap(LO, HI, "fault", function(off, data, mask)
  if gated then
    local t = M.t()
    if MODEL == "nmiwin" and t - t_nmi > WIN then return data end
    if MODEL == "vgwin" and t - t_vg > WIN then return data end
  end
  if left > 0 then left = left - 1; return data end
  left = skip()
  local r = rnd32()
  local v
  if MODEL == "random" then v = r & 0xFF
  elseif MODEL == "bit" or MODEL == "warmup" or gated then v = data ~ (1 << (r % 8))
  elseif MODEL == "chiplo" then v = (data & 0xF0) | (r & 0x0F)
  elseif MODEL == "chiphi" then v = (data & 0x0F) | (r & 0xF0)
  elseif MODEL == "slow" then
    local old = off & 0xFF
    if (r & 0x100) ~= 0 then v = old else local m = r & 0xFF; v = (old & m) | (data & ~m & 0xFF) end
  else v = data end
  c.faults = c.faults + 1
  if v ~= data then c.faults_changed = c.faults_changed + 1 end
  M.log("faults.csv", string.format("%.6f,%04X,%04X,%02X,%02X", M.t(), M.regs(), off, data, v))
  return v
end)

-- NMI start: its first instruction (PHA at P.NMI) writes the stack
M.nmi_tap = M.mem:install_write_tap(0x0100, 0x01FF, "fault_nmi", function(off, data, mask)
  if MODEL == "nmiwin" and M.cpu.state["CURPC"].value == P.NMI then t_nmi = M.t() end
  return data
end)
M.vg_tap = M.mem:install_write_tap(0x1200, 0x1200, "fault_vg", function(off, data, mask)
  t_vg = M.t(); return data
end)

---------------------------------------------------------------------------
-- Census monitors (own taps; these only read)
---------------------------------------------------------------------------
local LOST = { [P.SHR_STA_LO] = true, [P.SAU_STA_LO] = true }
local HIST = { [P.SHR_STA_HI] = true, [P.SAU_STA_HI] = true }
local function bcd(b) return (b >> 4) <= 9 and (b & 15) <= 9 end
local function dec(b) return (b >> 4) * 10 + (b & 15) end
local cur, pending_top = nil, nil
local resets_seen = 0
M.census_hits = M.mem:install_write_tap(0xB8, 0xB9, "census_hits", function(off, data, mask)
  local pc, a, x, y, p = M.regs()
  local old = M.rd(off)
  if off == 0xB9 and pc == P.PWRON_CLR then
    resets_seen = resets_seen + 1
    if resets_seen > 1 then ev("reset", string.format("pc=%04X", pc)) end
    return data
  end
  if not bcd(data) then ev("hex", string.format("addr=%02X old=%02X new=%02X pc=%04X", off, old, data, pc)) end
  if off == 0xB8 and LOST[pc] and x == 0 then
    local delta = (dec(data) - dec(old)) % 100
    local legal = (pc == P.SAU_STA_LO and delta == 5) or (pc == P.SHR_STA_LO and delta >= 1 and delta <= 3)
    if not legal then ev("lowbyte", string.format("old=%02X new=%02X pc=%04X delta=%d", old, data, pc, delta)) end
    cur = { legal = legal, hi = M.rd(0xB9), c = p & 1 }
  elseif off == 0xB9 and HIST[pc] and x == 0 and cur then
    local inc = ((cur.hi & 15) == 9) and ((cur.hi + 7) & 0xFF) or cur.hi + 1   -- BCD +1
    if cur.hi == 0x99 then inc = 0x00 end
    if data ~= cur.hi and data ~= inc then
      local info = string.format("old=%02X new=%02X hits=%02X legal_low=%s bcd=%s pc=%04X carry=%d", cur.hi, data,
        M.rd(0xB8), tostring(cur.legal), tostring(bcd(data)), pc, cur.c)
      ev("topbyte", info)
      if cur.legal and bcd(data) then pending_top = { t = M.t(), info = info, resets = resets_seen } end
    end
    cur = nil
  end
  return data
end)

local last_lives = nil
M.census_lives = M.mem:install_write_tap(R.LIVES, R.LIVES, "census_lives", function(off, data, mask)
  local pc = M.regs()
  local old = M.rd(R.LIVES)
  if not (pc >= P.NMI_START and pc < P.NMI_START + 0x80) and data ~= old
     and data ~= ((old - 1) & 0xFF) and data ~= ((old + 1) & 0xFF) then
    ev("logic", string.format("lives old=%d new=%d pc=%04X", old, data, pc))
  end
  return data
end)

-- stalls, table check, topclean resolution: on every screen frame
local last_frame_t, last_gframe, table_bad_seen = 0, -1, {}
local function table_bad()
  for a = 0x300, 0x31D do if not bcd(M.rd(a)) then return string.format("score byte $%04X=%02X", a, M.rd(a)) end end
  for a = 0x31E, 0x33B do
    local v = M.rd(a)
    if (v & 1) == 1 or v > 0x4A then return string.format("initial $%04X=%02X", a, v) end
  end
  return nil
end
local nframes = 0
-- stored: next flip time (exponential gaps); warmup: redraw the gap as p rises (memoryless)
local RATE = PR * 1e7 / 3600          -- stored flips per emulated second
local next_flip = (MODEL == "stored") and (-math.log(rnd()) / RATE) or math.huge
local redraw_t = 0
local function bcd8(b) return (b >> 4) <= 9 and (b & 15) <= 9 end
M.on_frame(function()
  local t = M.t()
  nframes = nframes + 1
  if MODEL == "warmup" and t - redraw_t >= 10 then redraw_t = t; left = skip() end
  while t >= next_flip do
    local r = rnd32()
    local a
    if (r & 1) == 0 then
      local k = (r >> 1) % 34                     -- HITS (4 bytes) or table scores (30)
      a = k < 4 and (0xB8 + k) or (0x300 + (k - 4))
    else
      a = LO + (r >> 8) % (HI - LO + 1)
    end
    local old = M.rd(a)
    local new = old ~ (1 << ((r >> 4) % 8))
    M.poking = true; M.mem:write_u8(a, new); M.poking = false
    c.faults = c.faults + 1; c.faults_changed = c.faults_changed + 1
    local game = (M.rd(R.ATRACT) & 0x80) ~= 0
    M.log("faults.csv", string.format("%.6f,----,%04X,%02X,%02X", t, a, old, new))
    if a >= 0xB8 and a <= 0xBB then
      ev(bcd8(new) and "stored_hits" or "stored_hits_hex", string.format("addr=%02X %02X->%02X %s", a, old, new, game and "game" or "attract"))
    elseif a >= 0x300 and a <= 0x31D then
      ev(bcd8(new) and "stored_table" or "stored_table_hex", string.format("addr=%04X %02X->%02X", a, old, new))
    end
    next_flip = next_flip - math.log(rnd()) / RATE
  end
  local g = M.rd(R.FRAME)
  if g ~= last_gframe then
    if last_gframe >= 0 and t - last_frame_t > 0.25 then ev("stall", string.format("%.2f s without a frame", t - last_frame_t)) end
    last_gframe, last_frame_t = g, t
  end
  if nframes % 60 == 0 then
    local b = table_bad()
    if b and not table_bad_seen[b] then table_bad_seen[b] = true; ev("table", b) end
  end
  if pending_top then
    local game = (M.rd(R.ATRACT) & 0x80) ~= 0
    if resets_seen > pending_top.resets then pending_top = nil
    elseif t - pending_top.t >= 20 or not game then
      ev("topclean", pending_top.info .. string.format(" carried_on=%.1fs", t - pending_top.t)); pending_top = nil
    end
  end
end)

M.on_stop(function()
  local f = assert(io.open(M.outdir .. "/census.txt", "w"))
  f:write(string.format("model=%s p=%g range=%04X-%04X emu_seconds=%.1f\n", MODEL, PR, LO, HI, M.t()))
  for _, k in ipairs({ "faults", "faults_changed", "reset", "stall", "logic", "lowbyte", "topbyte", "topclean", "hex", "table",
                       "stored_hits", "stored_hits_hex", "stored_table", "stored_table_hex" }) do
    f:write(string.format("%s=%d\n", k, c[k]))
  end
  f:close()
end)
