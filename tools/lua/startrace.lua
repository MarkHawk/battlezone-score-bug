-- startrace.lua: the Start-in-attract TEMP1 race (REPORT 12). INPUTS ONLY: the only things
-- this script does to the machine are coin and Start presses (read-time injection, bzlib)
-- and save-state rewinds. No RAM or ROM is written.
--
-- The race: game start runs inside the NMI ($5643 bzone/bzonea, $5036 bzonec): it clears
-- HITS, then ROBCHK leaves TEMP1 ($08) = low byte of 3/4*sin(angle). If that NMI
-- interrupted M.SET ($6310 / $5D23) between STX TEMP1 and LDX TEMP1, the motion code then
-- runs with X = TEMP1 and stores TPOSX/TPOSY at $2D/$2E/$31/$32 + X. X=$88 puts the TPOSY
-- store on HITS+1 ($B9); X=$8D puts the TPOSX stores on HITS+2/+3 (run 2's notes).
--
-- The NMI reads Start ($1828 bit 5) on every tick in attract when there is a credit, with no
-- debounce, so the tick that starts the game is chosen by when Start is pressed. This script
-- walks the attract timeline one screen frame at a time: it saves the state, lets the frame
-- run with nothing pressed and logs every NMI (time, interrupted PC, INTCT). For each NMI that
-- interrupted the window (or every NMI with BZ_ST_ALL=1) it loads the state and presses Start
-- for half an NMI period either side of that tick only, so exactly that NMI starts the game,
-- then records TEMP1, the random bytes ROBCHK read, and any stray store. Then it loads the
-- state again and moves on without the press.
-- A trial that changes HITS+1 (bzlib flag: unknown writer of $B9, or HITS+1 non-zero at the
-- start of the game) is a hit: the script stops rewinding, plays that game out with the aim
-- bot, enters BZ_INITIALS (ZIG) and stops once the table shows it. hit.txt gives the Start
-- press time; BZ_ST_REPLAY=<t0>,<dur> replays it from power-on with that one press and no
-- rewinds (the replay kit).
-- Env: BZ_SEED, BZ_ST_ALL, BZ_ST_V6=1 (only ticks with INTCT bit 6 set: the only ones that
--      can give X=$88 or $8D), BZ_ST_REPLAY, BZ_INITIALS (ZIG), BZ_ST_WARM (max warm-up s),
--      DIPs as bzlib (BZ_LIVES, BZ_BONUS, BZ_MISSILE_AT), BZ_ST_DIPS=1 random Language/Coinage.
local L = dofile(os.getenv("BZ_HOME") .. "/lua/bzlib.lua")
local R = L.RAM
local seed = tonumber(os.getenv("BZ_SEED") or "1")
math.randomseed(seed)
local ALL = os.getenv("BZ_ST_ALL") == "1"
local V6 = os.getenv("BZ_ST_V6") == "1" or os.getenv("BZ_PV") == "1"
local initials = os.getenv("BZ_INITIALS") or "ZIG"
local replay = os.getenv("BZ_ST_REPLAY")
local rp_t0, rp_dur
if replay then rp_t0, rp_dur = replay:match("([%d.]+),([%d.]+)"); rp_t0, rp_dur = tonumber(rp_t0), tonumber(rp_dur) end

local A
if L.SET == "bzonec" then
  A = { INTCT_PC = 0x4EDE, START_PC = 0x503B, SPANS = { { 0x5D27, 0x5D61 }, { 0x62FC, 0x63B5 } },
        MOT0 = 0x5D23, MOT1 = 0x5DDE, ROB0 = 0x63E1, ROB1 = 0x650B, RD1 = 0x646A, RD2 = 0x64A0 }
else
  -- SPANS: code between STX TEMP1 and the LDX TEMP1 that restores X for later ,X stores:
  -- M.SET ($6312..$634E) and the math-box position routine ($68D7..$6992, BAKOUT follows)
  A = { INTCT_PC = 0x5595, START_PC = 0x5648, SPANS = { { 0x6314, 0x634E }, { 0x68D9, 0x6992 } },
        MOT0 = 0x6310, MOT1 = 0x63CA, ROB0 = 0x69BE, ROB1 = 0x6AE8, RD1 = 0x6A47, RD2 = 0x6A7D }
end
local NMI_P = 6048 / 1512000          -- 3 kHz / 12

L.hits_log_unknown_only = os.getenv("BZ_ST_LOGALL") ~= "1"
L.apply_dips()
if os.getenv("BZ_ST_DIPS") == "1" then
  for _, spec in ipairs({ { ":DSW0", "Language" }, { ":DSW1", "Coinage" }, { ":DSW1", "Bonus Coins" } }) do
    local f = L.machine.ioport.ports[spec[1]].fields[spec[2]]
    local vals = {}
    for v in pairs(f.settings) do vals[#vals + 1] = v end
    table.sort(vals)
    f.user_value = vals[math.random(#vals)]
    L.log("run.txt", string.format("dip %s=%s", spec[2], f.settings[f.user_value]))
  end
end
L.install_hits_watch()
L.install_frame_counter()
L.install_injector()
L.install_start_check()
L.install_recorder()
L.log("run.txt", string.format("mode=startrace set=%s seed=%d all=%s v6=%s replay=%s initials=%s INPUTS ONLY",
  L.SET, seed, tostring(ALL), tostring(V6), tostring(replay), initials))

local function U(a, b) return a + (b - a) * math.random() end
local function bcd_ok(b) return (b >> 4) < 10 and (b & 15) < 10 end
local function in_rng(v, a, b) return v >= a and v <= b end
local function ret_at(a) return ((L.rd(a + 1) << 8) | L.rd(a)) + 1 end

-- every NMI: INC INTCT runs once per tick, after PHA/TXA/TSX/PHA. Stack then holds
-- X, A, P, PCL, PCH at SP+1..SP+5 and, if the main line was in a subroutine, its return
-- address at SP+6/7 (one level deeper at SP+8/9).
local nmis, nmi_count = {}, 0
local function in_span(a)
  for _, sp in ipairs(A.SPANS) do if a >= sp[1] and a <= sp[2] then return true end end
  return false
end
-- in the window: the interrupted PC, or one of the two innermost return addresses on the
-- stack (the main line inside SIN/COS or another subroutine called from the span)
local function window_ctx(sp)
  local pc = (L.rd(0x100 + sp + 5) << 8) | L.rd(0x100 + sp + 4)
  if in_span(pc) then return pc, true end
  if in_span(ret_at(0x100 + ((sp + 6) & 0xFF))) or in_span(ret_at(0x100 + ((sp + 8) & 0xFF))) then return pc, true end
  return pc, false
end
L.st_taps = {}
L.st_taps[#L.st_taps + 1] = L.mem:install_write_tap(0x3A, 0x3A, "st_intct", function(o, d)
  if L.cpu.state["CURPC"].value ~= A.INTCT_PC or d == L.rd(0x3A) then return d end
  nmi_count = nmi_count + 1
  local sp = L.cpu.state["SP"].value & 0xFF
  local pc, win = window_ctx(sp)
  nmis[#nmis + 1] = { t = L.t(), pc = pc, win = win, intct = d }
  return d
end)

-- per trial: the start NMI, ROBCHK's random reads and TEMP1 writes, stray motion stores
local tr = nil        -- current trial record
local started_at = nil
L.st_taps[#L.st_taps + 1] = L.mem:install_write_tap(0xCE, 0xCE, "st_start", function(o, d)
  if L.cpu.state["CURPC"].value == A.START_PC then
    started_at = L.t()
    if tr then
      tr.started = true; tr.start_t = started_at
      local last = nmis[#nmis]
      if last then tr.apc, tr.awin = last.pc, last.win end
    end
  end
  return d
end)
L.st_taps[#L.st_taps + 1] = L.mem:install_write_tap(0x08, 0x08, "st_temp1", function(o, d)
  if tr and tr.started and not tr.done_rob then
    local pc = L.cpu.state["CURPC"].value
    if in_rng(pc, A.ROB0, A.ROB1) then tr.temp1 = d end
  end
  return d
end)
-- SKCTL write of 7 ends the POKEY reset at game start: RANDOM reads are logged with the
-- CPU cycles since then (1.512 MHz), to explain the reads that differ from the usual ones
local skctl_t = nil
L.st_taps[#L.st_taps + 1] = L.mem:install_write_tap(0x182F, 0x182F, "st_skctl", function(o, d)
  if tr and tr.started and d == 7 then skctl_t = L.t() end
  return d
end)
-- Fault model (g) "POKEY variance" (BZ_PV=1, FAULT-INJECTED): ROBCHK's angle read (A.RD1) and
-- halving read (A.RD2) return tr.pv1 / tr.pv2 instead of the emulated POKEY's value
local PV = os.getenv("BZ_PV") == "1"
-- run 4 lifelike POKEY (BZ_LL, MODEL-INJECTED, lua/pokeyll.lua): every RANDOM read replaced
local LL = os.getenv("BZ_LL") and dofile(os.getenv("BZ_HOME") .. "/lua/pokeyll.lua")(L) or nil
L.st_taps[#L.st_taps + 1] = L.mem:install_read_tap(0x182A, 0x182A, "st_rnd", function(o, d)
  local pc = L.cpu.state["CURPC"].value
  local md = d                                   -- MAME's value
  if LL then d = LL.value(pc, d) end             -- the model's value: what the game sees
  if tr and tr.started and not tr.done_rob then
    if in_rng(pc, A.ROB0, A.ROB1) then
      local nd = d
      if PV and pc == A.RD1 then nd = tr.pv1 elseif PV and pc == A.RD2 then nd = tr.pv2 end
      if LL and md ~= d then
        -- log MAME's value and the model's as a replacement
        tr.rnd[#tr.rnd + 1] = string.format("%04X:%02X>%02X/%d", pc, md, nd, skctl_t and math.floor((L.t() - skctl_t) * 1512000 + 0.5) or -1)
        return nd
      end
      local cyc = skctl_t and math.floor((L.t() - skctl_t) * 1512000 + 0.5) or -1
      tr.rnd[#tr.rnd + 1] = string.format("%04X:%02X%s/%d", pc, d, nd ~= d and string.format(">%02X", nd) or "", cyc)
      return nd
    end
  end
  return d
end)
local zp_tap = nil
local function zp_on()
  if zp_tap then return end
  zp_tap = L.mem:install_write_tap(0x00, 0xFF, "st_zp", function(o, d)
    if not (tr and tr.started) then return d end
    local s = L.cpu.state
    local pc = s["CURPC"].value
    if in_rng(pc, A.MOT0, A.MOT1) and o ~= 0x19 and o ~= 0x1A and o ~= 0x1D and o ~= 0x1E and o ~= 0x08 then
      local x = s["X"].value
      if x ~= 0 and x ~= 2 then
        tr.done_rob = true
        tr.x = x
        tr.stray[#tr.stray + 1] = string.format("%02X=%02X@%04X", o, d, pc)
      end
    end
    return d
  end)
end
local function zp_off() if zp_tap then zp_tap:remove(); zp_tap = nil end end

-- pairs: 60% from the X=$88 set (RD1 low nibble 3, RD2 bit 0 set), 20% the X=$8D set
-- (low nibble F, bit 0 clear), 20% any; BZ_PV_PAIR=r1,r2 fixes one pair (replays)
local pv_fixed = os.getenv("BZ_PV_PAIR")
local function pv_pair()
  if pv_fixed then local a, b = pv_fixed:match("(%x+),(%x+)"); return tonumber(a, 16), tonumber(b, 16) end
  local u, r1, r2 = math.random(), math.random(0, 255), math.random(0, 255)
  if u < 0.6 then r1 = (r1 & 0xF0) | 3; r2 = r2 | 1
  elseif u < 0.8 then r1 = r1 | 0x0F; r2 = r2 & 0xFE end
  return r1, r2
end
local hit = false
L.on_flag = function(kind, info)
  if tr then tr.flag = kind; hit = not PV end
  if replay and not PV then hit = true end
end

L.log("trials.csv", "base_t,nmi_t,intct,ctx_pc,win,started,temp1,x,rnd,stray,hits,flag")
local TEMP1_HIST = {}
local function finish_trial()
  local h = string.format("%02X %02X %02X %02X", L.rd(0xB8), L.rd(0xB9), L.rd(0xBA), L.rd(0xBB))
  L.count("trials")
  if tr.started then L.count("trials_started") end
  if tr.win then L.count("trials_in_window") end
  if tr.temp1 then TEMP1_HIST[tr.temp1] = (TEMP1_HIST[tr.temp1] or 0) + 1 end
  if tr.x then L.count("stray_x_" .. string.format("%02X", tr.x)) end
  if (PV or LL) and tr.started then
    -- model (g) census: TEMP1 left by ROBCHK, every store into HITS ($B8-$BB) from the motion
    -- code, and HITS+1 three frames into the game (FAULT-INJECTED)
    L.count("pv_trials")
    if tr.temp1 == 0x88 then L.count("pv_x88") elseif tr.temp1 == 0x8D then L.count("pv_x8d") end
    for _, e in ipairs(tr.stray) do
      local a, v, pc = e:match("(%x%x)=(%x%x)@(%x+)")
      a, v = tonumber(a, 16), tonumber(v, 16)
      if a >= 0xB8 and a <= 0xBB then
        L.log("pv_hits.csv", string.format("%02X,%02X,%02X,%02X,%02X,%s,%02X,%02X,%s", tr.pv1 or 0, tr.pv2 or 0, tr.intct,
          tr.temp1 or 0, a, pc, v, L.rd(a), bcd_ok(v) and "bcd" or "hex"))
        if a == 0xB9 then L.count("pv_b9_store"); L.count(bcd_ok(v) and "pv_b9_bcd" or "pv_b9_hex") end
      end
    end
    local b9 = L.rd(0xB9)
    if b9 ~= 0 then L.count("pv_b9_final"); L.count(bcd_ok(b9) and "pv_b9_final_bcd" or "pv_b9_final_hex") end
  end
  if tr.win or tr.x or tr.flag then
    L.log("trials.csv", string.format("%.6f,%.6f,%02X,%04X,%d,%d,%s,%s,%s,%s,%s,%s", tr.base_t, tr.nmi_t, tr.intct, tr.pc,
      tr.win and 1 or 0, tr.started and 1 or 0, tr.temp1 and string.format("%02X", tr.temp1) or "",
      tr.x and string.format("%02X", tr.x) or "", table.concat(tr.rnd, " "), table.concat(tr.stray, " "), h, tr.flag or ""))
  end
end

local function state()
  if (L.rd(R.ATRACT) & 0x80) ~= 0 then return "game" end
  if (L.rd(R.GOVER) & 0x80) ~= 0 then return "initials" end
  return "attract"
end

-- aimed bot after a hit (as nmi.lua), so the game ends naturally with a table entry
local fire_phase = 0
local function bot()
  L.release_all()
  if state() ~= "game" then return end
  fire_phase = fire_phase + 1
  L.set("fire", (fire_phase % 4) < 2)
  if L.rd(R.OBJCOL) ~= 0 then L.set("ldn", true); L.set("rdn", true); return end
  local px, py = L.rd16(R.TPOSX), L.rd16(R.TPOSY)
  local tx, ty = L.rd16(R.TPOSX + 2), L.rd16(R.TPOSY + 2)
  local dx, dy = L.s16((tx - px) & 0xFFFF), L.s16((ty - py) & 0xFFFF)
  local want = math.floor(math.atan(dy, dx) * 128 / math.pi + 0.5) & 0xFF
  local diff = ((want - L.rd(R.TANGLE) + 128) & 0xFF) - 128
  if diff < -2 then L.set("lup", true); L.set("rdn", true)
  elseif diff > 2 then L.set("ldn", true); L.set("rup", true)
  elseif math.random() < 0.2 then L.set("lup", true); L.set("rup", true) end
end

-- warm-up: coins at random times (they change the main loop's timing, so each seed walks a
-- different attract timeline), then the scan starts at a random point
local warm = U(5, tonumber(os.getenv("BZ_ST_WARM") or "600"))
local coins = {}
for i = 1, math.random(2, 4) do coins[i] = U(1, warm) end
table.sort(coins)
local ci = 1
local NAME = "st"
local phase = replay and "replay" or "warm"
local base_t, cand, ci_c, req_t = nil, nil, 0, nil
local games_after, finish_table, finish_seen, t_hit = 0, 0, false, nil
local stats_t = 0

local function request(fn, name)
  local ok, err = pcall(function() L.machine[fn](L.machine, name) end)
  if not ok then L.log("errors.txt", L.now() .. " " .. fn .. " " .. tostring(err)) end
  if ok and LL then if fn == "save" then LL.snap(name) else LL.restore(name) end end
  return ok
end

local function credits() return L.rd(R.CRDT) end

local function write_census()
  if LL then LL.write_sites() end
  if not (PV or LL) then return end
  local c = L.counters
  local f = io.open(L.outdir .. "/census.txt", "w")
  if not f then return end
  f:write(string.format("model=%s\nemu_seconds=%.1f\n", PV and "pokeyvar" or ("lifelike-" .. LL.model), L.t()))
  for _, k in ipairs({ "pv_trials", "pv_x88", "pv_x8d", "pv_b9_store", "pv_b9_bcd", "pv_b9_hex", "pv_b9_final",
                       "pv_b9_final_bcd", "pv_b9_final_hex", "pass_ticks", "pass_win", "frames_scanned" }) do f:write(string.format("%s=%d\n", k, c[k] or 0)) end
  -- the controller keeps a kit when a symptom matching the field reports appears
  f:write(string.format("topclean=%d\nhex=%d\n", c.pv_b9_final_bcd or 0, c.pv_b9_final_hex or 0))
  f:close()
end
if PV then L.log("run.txt", "FAULT-INJECTED: model (g) POKEY variance, ROBCHK RANDOM reads replaced") end
if PV or LL then L.on_stop(write_census) end
local function progress()
  write_census()
  local keys = {}
  for k in pairs(TEMP1_HIST) do keys[#keys + 1] = k end
  table.sort(keys)
  local hs = {}
  for _, k in ipairs(keys) do hs[#hs + 1] = string.format("%02X:%d", k, TEMP1_HIST[k]) end
  L.write_summary(string.format("nmis=%d trials=%d started=%d in_window=%d hit=%s\ntemp1_hist=%s\n", nmi_count,
    L.counters.trials, L.counters.trials_started, L.counters.trials_in_window, tostring(hit), table.concat(hs, " ")))
end

local rp_done = false
local BLOCK = tonumber(os.getenv("BZ_ST_BLOCK") or "16")   -- screen frames per saved base
local names, cur, nxt = { "stA", "stB" }, 1, 2
local pass_n, end_t = 0, nil

local function start_base(now)
  -- the state at this callback is saved as base `cur`; NMIs from here on are logged
  if state() ~= "attract" or credits() == 0 then
    if credits() == 0 and not L.pending("coin") then L.inject("coin", now, 0.08, "topup") end
    phase = "save"; return
  end
  L.windows = {}
  nmis = {}
  if not request("save", names[cur]) then phase = "save"; return end
  base_t = now; pass_n = 0
  phase = "pass"
end

-- one trial: load base `cur`, press Start around candidate NMI ci_c only
local function next_trial(now)
  ci_c = ci_c + 1
  L.windows = {}
  if ci_c > #cand then
    zp_off()
    -- resume from the end of the pass (saved as `nxt`): it becomes the next base
    if not request("load", names[nxt]) then phase = "save"; return end
    nmis = {}                    -- from here on only the resumed (no-press) timeline is logged
    req_t = now; phase = "resume"
    return
  end
  local n = cand[ci_c]
  tr = { base_t = base_t, nmi_t = n.t, intct = n.intct, pc = n.pc, win = n.win, started = false, rnd = {}, stray = {},
         frames = 0, press_t0 = n.t - NMI_P / 2, press_dur = NMI_P * 0.9, loaded = false }
  if PV then tr.pv1, tr.pv2 = pv_pair() end
  skctl_t = nil
  zp_on()
  if not request("load", names[cur]) then tr = nil; phase = "save"; return end
  L.inject("start", tr.press_t0, tr.press_dur)
  req_t = now
  L.hits_resync_pending = true
  phase = "trial"
end

L.on_frame(function()
  local now = L.t()
  if now - stats_t > 60 then stats_t = now; progress() end
  if phase == "warm" or phase == "replay" then
    if ci <= #coins and now >= coins[ci] then L.inject("coin", now, U(0.04, 0.12), "warm"); ci = ci + 1 end
    if phase == "replay" then
      if rp_t0 and not rp_done and now + 0.05 >= rp_t0 then
        L.inject("start", rp_t0, rp_dur, "replay"); rp_done = true
        L.log("run.txt", string.format("replay: Start at %.6f for %.6f s", rp_t0, rp_dur))
      end
      if rp_done and state() ~= "attract" then phase = "play"; t_hit = now end
      return
    end
    if now >= warm and ci > #coins and not L.pending("coin") and state() == "attract" then
      if credits() == 0 then coins[#coins + 1] = now + 0.1; return end
      start_base(now)
    end
    return
  end
  if phase == "save" then start_base(now); return end
  if phase == "pass" then
    pass_n = pass_n + 1
    L.count("frames_scanned")
    if pass_n < BLOCK and state() == "attract" then return end
    cand = {}
    for _, n in ipairs(nmis) do
      -- window rate of the no-press attract timeline: window ticks / all ticks
      if n.t > base_t and n.t <= now then L.count("pass_ticks"); if n.win then L.count("pass_win") end end
      if n.t > base_t and n.t <= now and (ALL or n.win) and (not V6 or (n.intct & 0x40) ~= 0) then cand[#cand + 1] = n end
    end
    -- save the end of the pass as the other slot: next base, or where trials resume
    cur, nxt = nxt, cur          -- `cur` now names the slot being written
    if #cand == 0 then
      start_base(now)            -- saves into `cur` (the new base)
      return
    end
    if not request("save", names[cur]) then phase = "save"; return end
    end_t = now
    cur, nxt = nxt, cur          -- trials load the old base; `nxt` holds the end of the pass
    phase = "endsaved"
    return
  end
  if phase == "endsaved" then
    ci_c = 0
    next_trial(now)
    return
  end
  if phase == "trial" then
    if not tr.loaded then
      -- loaded: machine time went back (the base is before the request); the screen frame
      -- number is not part of the saved state, so it cannot be used for this
      if now >= req_t then
        L.count("load_not_seen"); L.log("errors.txt", string.format("%s trial load not seen (req %.6f)", L.now(), req_t))
      end
      tr.loaded = true
    end
    if now < tr.nmi_t then return end           -- still before the candidate tick
    tr.frames = tr.frames + 1
    if tr.frames < 3 then return end
    finish_trial()
    if hit then
      zp_off()
      t_hit = now
      L.log("hit.txt", string.format("HIT seed=%d set=%s Start press t0=%.6f dur=%.6f (NMI at %.6f, start NMI interrupted %04X in_window=%s) temp1=%s x=%s stray=%s rnd=%s flag=%s",
        seed, L.SET, tr.press_t0, tr.press_dur, tr.nmi_t, tr.apc or 0, tostring(tr.awin),
        tostring(tr.temp1 and string.format("%02X", tr.temp1)), tostring(tr.x and string.format("%02X", tr.x)),
        table.concat(tr.stray, " "), table.concat(tr.rnd, " "), tostring(tr.flag)))
      L.log("hit.txt", string.format("replay: BZ_SEED=%d BZ_ST_REPLAY=%.6f,%.6f (same set and DIPs)", seed, tr.press_t0, tr.press_dur))
      if LL and not replay then
        -- lifelike (MODEL-INJECTED): log every glitch and keep scanning; the controller
        -- replays the first one from power-on and builds the videos from that replay
        L.count("ll_hits")
        hit = false; tr = nil
        next_trial(now)
        return
      end
      L.log("run.txt", "HIT: playing the game out, initials " .. initials)
      tr = nil
      phase = "play"
      return
    end
    tr = nil
    next_trial(now)
    return
  end
  if phase == "resume" then
    -- resumed: the no-press timeline is in attract; still in a game means the load failed
    if state() ~= "attract" then
      L.count("load_not_seen"); L.log("errors.txt", string.format("%s resume load not seen: state %s, retrying", L.now(), state()))
      zp_off(); nmis = {}
      if request("load", names[nxt]) then req_t = now; return end
      phase = "save"; return
    end
    L.hits_resync()
    -- back at the end of the pass (one frame on): that state is the new base
    cur, nxt = nxt, cur
    base_t = end_t; pass_n = 1   -- the frame just run (from the load) is already in nmis
    phase = "pass"
    return
  end
  if phase == "play" then
    if state() == "initials" then L.enter_initials(initials); finish_seen = true
    elseif state() == "attract" and finish_seen then
      if (L.rd(0x33C) & 0x80) ~= 0 then finish_table = finish_table + 1 end
      if finish_table == 60 then L.screen:snapshot("final_table.png") end
      if finish_table > 200 then L.log("run.txt", "finish: initials entered, table shown, stopping"); progress(); L.machine:exit() end
    elseif state() == "attract" and not finish_seen and t_hit and now - t_hit > 30 then
      L.log("run.txt", "finish: game over without initials entry, stopping"); progress(); L.machine:exit()
    end
  end
end)

-- after each load, take bzlib's HITS copy from RAM again (first frame callback of the trial)
L.frame_cbs[#L.frame_cbs + 1] = function()
  if L.hits_resync_pending then L.hits_resync(); L.hits_resync_pending = false end
end

L.on_frame(function() if phase == "play" then bot() end end)
L.on_stop(function() progress() end)
