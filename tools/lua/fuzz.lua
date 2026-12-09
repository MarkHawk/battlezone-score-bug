-- fuzz.lua: forced-collision brute force for the Battlezone score bug.
--
-- Plays a real game (coin, start, fire) but, every time a shell is in flight, teleports
-- targets into its path so that kills land at chosen COLCHK passes. Each placement is
-- a "trial" with a scenario:
--   seq       saucer at pass j1, robot (tank / super tank / missile) at pass j2 (j1 <= j2),
--             both on the player's shell line; the second target needs the next shell, so
--             the shell is re-armed right after the first kill ("refire") to land the second
--             kill 0..44 passes (0..11 frames) after the first, including the same frame.
--   same      saucer and robot at the same spot (one shell, both in range on one pass)
--   robsauc   robot shell flies into the saucer
--   death     robot shell hits the player on the same pass/frame window as a player kill
--   bonus     score parked just below a bonus threshold (15k, 25k, 50k, 100k) before a kill
-- The HITS write tap (bzlib) flags any write that is not a legal award; this script adds
-- timing statistics (gap between consecutive scoring events, in COLCHK passes).
--
-- Env: BZ_HOME, BZ_OUT, BZ_SEED, BZ_NOPOKE=1 (never poke the score: long natural accumulation).
local L = dofile(os.getenv("BZ_HOME") .. "/lua/bzlib.lua")
local R = L.RAM

local seed = tonumber(os.getenv("BZ_SEED") or "1")
math.randomseed(seed)
local nopoke = os.getenv("BZ_NOPOKE") == "1"
local trial = nil              -- current trial state
local pending_refire = false   -- seq trial: next SAUCHK shell explosion becomes a refire

local function pick(port, fname, want)
  local f = L.machine.ioport.ports[port].fields[fname]
  for v, label in pairs(f.settings) do
    if label == want then f.user_value = v; return true end
  end
  return false
end
pick(":DSW0", "Missile appears at", "5000")
pick(":DSW0", "Bonus Life", ({ "15k and 100k", "25k and 100k", "50k and 100k" })[seed % 3 + 1])

-- Detector self-test: patch the in-memory ROM so SHRTCK's "LDA #$70 / STA ZX,EXPCNT" ($603F)
-- becomes "STA $B9": every robot kill then writes $70 to HITS+1 from a non-score PC.
if os.getenv("BZ_SELFTEST") == "1" then
  local rg = L.machine.memory.regions[":maincpu"]
  rg:write_u8(0x603F, 0x85); rg:write_u8(0x6040, 0xB9)
  L.log("run.txt", "SELFTEST: patched $603F to STA $B9")
end
L.install_hits_watch()
L.install_frame_counter()
local have_dbg = L.install_debug_checks()
L.log("run.txt", string.format("fuzz seed=%d nopoke=%s debug=%s", seed, tostring(nopoke), tostring(have_dbg)))

---------------------------------------------------------------------------
-- Timing: absolute COLCHK pass index. SAVE3 counts 4..1 across the four
-- COLCHK/SHUPDT passes and is 0 afterwards (QWIKCK from main loop / ROBOT).
---------------------------------------------------------------------------
local function tick()
  local s3 = L.rd(0x18)
  local pass = (s3 >= 1 and s3 <= 4) and (5 - s3) or 5
  return L.gframe * 6 + pass, pass
end

local last_event = nil      -- {t=, kind=}
local gaps = {}             -- "prev>kind gap" -> count
local kinds = {}
local function note_gap(kind)
  local t, pass = tick()
  kinds[kind .. "@p" .. pass] = (kinds[kind .. "@p" .. pass] or 0) + 1
  if last_event then
    local g = t - last_event.t
    if g <= 66 then  -- within 11 frames
      local k = string.format("%s>%s passes=%02d", last_event.kind, kind, g)
      gaps[k] = (gaps[k] or 0) + 1
    end
  end
  last_event = { t = t, kind = kind }
end

L.on_score = function(kind, delta)
  note_gap(kind)
  L.count("award_" .. kind)
end

-- saucer collision flag: who hit it (X = shell index at SAUCHK)
L.sc_tap = L.mem:install_write_tap(R.SCOLFG, R.SCOLFG, "scolfg", function(off, data)
  if L.poking then return data end
  local pc, a, x = L.regs()
  if data == 0x40 and pc == 0x6104 then   -- SAUCHK STA SCOLFG (not SAUCMV's DEC dummy write)
    L.count(x == 0 and "saucer_hit_by_player" or "saucer_hit_by_robot")
    if x == 0 and trial and trial.sc == "seq" and trial.stage == 1 then pending_refire = true end
    if x ~= 0 then note_gap("robsauc"); L.count(string.format("robsauc_pc_%04X_x%02X", pc, x)) end
    L.saucer_score_before = L.score()
  end
  return data
end)

-- LIVES: deaths (SHRTCK DEC LIVES) and bonus lives (NEWLIF INC LIVES)
L.lives_tap = L.mem:install_write_tap(R.LIVES, R.LIVES, "lives", function(off, data)
  if L.poking then return data end
  if data == L.rd(R.LIVES) then return data end  -- RMW dummy write (old value)
  local pc = L.regs()
  if pc == 0x5FF2 or pc == 0x5FF0 or pc == 0x5FEE then  -- DEC LIVES area in SHRTCK
    L.count("death_by_shell"); note_gap("death")
  elseif pc >= 0x615F and pc < 0x6199 then
    L.count("bonus_life"); note_gap("bonus")
  else
    L.count(string.format("lives_write_pc_%04X", pc))
  end
  return data
end)

---------------------------------------------------------------------------
-- Placement helpers
---------------------------------------------------------------------------
local function shell(i)  -- i = 0 player, 2 robot
  return {
    x = L.rd16(R.SHELLX + i), y = L.rd16(R.SHELLY + i),
    dx = L.s16(L.rd16(R.SINCX + i)), dy = L.s16(L.rd16(R.SINCY + i)),
    ct = L.rd(R.FIRECT + i),
  }
end
local function along(s, j, jitter)
  jitter = jitter or 0
  return (s.x + s.dx * j + math.random(-jitter, jitter)) & 0xFFFF,
         (s.y + s.dy * j + math.random(-jitter, jitter)) & 0xFFFF
end

local function place_saucer(x, y)
  L.wr(R.SAUCER, 1); L.wr(R.SCOLFG, 0)
  L.wr16(R.SAPOSX, x); L.wr16(R.SAPOSY, y)
  L.wr16(0xDA, 0); L.wr16(0xDC, 0)        -- SAINCX/SAINCY: hold still
  L.wr(R.STIMER, 0x40)
end

local ROBOT_KINDS = { "tank", "super", "missile" }
local function place_robot(x, y, kind)
  if L.rd(0x14) ~= 0 then L.count("robot_revived"); L.wr(0x14, 0) end  -- COLFLG+2: was blowing up
  if kind == "missile" then
    L.wr(R.R2D3FL, 0x80)
  else
    L.wr(R.R2D3FL, 0)
    L.wr(R.NOR2D3, kind == "super" and math.random(5, 127) or (math.random(0, 1) == 0 and 0xFF or math.random(0, 4)))
  end
  L.wr16(R.TPOSX + 2, x); L.wr16(R.TPOSY + 2, y)
  L.wr16(R.EXPOSZ + 0x0C, 0)                -- missile on the ground (SHRTCK "too high" test)
  return true
end

local function park_score()
  if nopoke or math.random() < 0.5 then return "" end
  local targets = { 14, 24, 49, 99, 9, 95, 999, 9995, 4099 }
  local t = targets[math.random(#targets)]
  local hi, lo = t // 100, t % 100
  local function bcd(n) return ((n // 10) << 4) | (n % 10) end
  L.wr(0xB8, bcd(lo)); L.wr(0xB9, bcd(hi))
  return string.format(" park=%d", t)
end

---------------------------------------------------------------------------
-- Scenario driver
---------------------------------------------------------------------------
local trials = setmetatable({}, { __index = function() return 0 end })
local prev_fct = 0

local function new_trial()
  local r = math.random()
  local sc
  if r < 0.45 then sc = "seq" elseif r < 0.55 then sc = "same" elseif r < 0.70 then sc = "robsauc"
  elseif r < 0.85 then sc = "death" else sc = "bonus" end
  return { sc = sc, j1 = math.random(0, 6), gap = math.random(0, 44), kind = ROBOT_KINDS[math.random(3)], stage = 0 }
end

-- Called when the player's shell has just been fired (FIRECT went 0 -> >0).
local function on_player_shell()
  local s = shell(0)
  if not trial then trial = new_trial() end
  local t = trial
  trials[t.sc] = trials[t.sc] + 1
  L.count("trial_" .. t.sc)
  local extra = ""
  if t.sc == "seq" then
    if t.stage == 0 then
      -- first shell: saucer at j1, robot far away (will be moved in for the refire)
      place_saucer(along(s, t.j1, 8))
      t.stage = 1
    else
      L.count("seq_saucer_missed")   -- previous shell never hit the saucer; start over
      trial = nil
      return on_player_shell()
    end
  elseif t.sc == "same" then
    local x, y = along(s, t.j1, 4)
    place_saucer(x, y)
    place_robot(x, y, t.kind)
    trial = nil
  elseif t.sc == "death" then
    local rx, ry = along(s, t.j1, 8); place_robot(rx, ry, t.kind)
    -- robot shell aimed at the player, arriving within +-2 passes of the player's kill
    local px, py = L.rd16(R.TPOSX), L.rd16(R.TPOSY)
    local jr = math.max(1, t.j1 + math.random(-2, 2))
    local dx, dy = -s.dx, -s.dy
    L.wr16(R.SHELLX + 2, (px - dx * jr) & 0xFFFF); L.wr16(R.SHELLY + 2, (py - dy * jr) & 0xFFFF)
    L.wr16(R.SINCX + 2, dx & 0xFFFF); L.wr16(R.SINCY + 2, dy & 0xFFFF)
    L.wr(R.FIRECT + 2, 0x7F)
    if L.rd(R.LIVES) < 2 then L.wr(R.LIVES, 3) end
    trial = nil
  elseif t.sc == "bonus" then
    extra = park_score()
    if math.random() < 0.5 then place_saucer(along(s, t.j1, 8)) else local rx, ry = along(s, t.j1, 8); place_robot(rx, ry, t.kind) end
    trial = nil
  elseif t.sc == "robsauc" then
    -- leave the player's shell alone; put the saucer in the robot shell's path if live,
    -- else fake a robot shell next to the saucer.
    local r2 = shell(2)
    if r2.ct > 0 and r2.ct < 0x80 then
      place_saucer(along(r2, math.random(0, 4), 8))
    else
      local x, y = L.rd16(R.TPOSX + 2), L.rd16(R.TPOSY + 2)
      L.wr16(R.SHELLX + 2, x); L.wr16(R.SHELLY + 2, y)
      L.wr16(R.SINCX + 2, s.dx & 0xFFFF); L.wr16(R.SINCY + 2, s.dy & 0xFFFF)
      L.wr(R.FIRECT + 2, 0x7F)
      place_saucer(along({ x = x, y = y, dx = s.dx, dy = s.dy }, math.random(1, 6), 8))
    end
    trial = nil
  end
  L.log("trials.csv", string.format("%s,%s,j1=%d,gap=%d,kind=%s,stage=%d%s", L.now(), t.sc, t.j1, t.gap, t.kind, t.stage, extra))
end

-- "refire": in a seq trial, when SAUCHK explodes the player's shell (STA ZX,FIRECT #$A0)
-- the write is changed to $30 so the same shell stays live, and the robot is put `gap`
-- passes further along its line. The robot kill then lands 1..44 COLCHK passes after the
-- saucer kill (same frame for small gaps): the "shot still in the air" report.
L.fct_tap = L.mem:install_write_tap(R.FIRECT, R.FIRECT, "fct", function(off, data)
  if L.poking then return data end
  if data == 0xA0 and pending_refire then
    pending_refire = false
    local ok, err = pcall(function()
      local s = shell(0)
      local rx, ry = along(s, math.max(1, trial.gap), 4)
      place_robot(rx, ry, trial.kind)
      L.count("refire")
      L.log("trials.csv", string.format("%s,seq2,gap=%d,kind=%s", L.now(), trial.gap, trial.kind))
      trial = nil
    end)
    if not ok then L.count("lua_error"); L.log("errors.txt", tostring(err)) end
    return 0x30
  end
  return data
end)
local function refire_if_needed() end

---------------------------------------------------------------------------
-- Bot input + per-frame work
---------------------------------------------------------------------------
local hold = { coin = 0, start = 0 }
local fire_phase, games, last_attract, max_score = 0, 0, true, 0

L.frame_cbs[#L.frame_cbs + 1] = function()
  local attract = (L.rd(R.ATRACT) & 0x80) == 0
  if last_attract and not attract then games = games + 1; L.count("games") end
  last_attract = attract
  if attract then trial = nil; prev_fct = 0; return end
  local sc = L.score()
  if sc > max_score then max_score = sc end
  -- keep the game going, except in death trials (where we top up afterwards)
  if L.rd(R.LIVES) == 1 and math.random() < 0.5 then L.wr(R.LIVES, 3) end
  local fct = L.rd(R.FIRECT)
  if prev_fct == 0 and fct > 0 and fct < 0x80 then on_player_shell() end
  prev_fct = fct
  refire_if_needed()
  if (L.gframe % 20000) == 0 then
    L.log("progress.txt", string.format("%s games=%d score=%d max=%d flags=%d", L.now(), games, sc, max_score, L.flags))
    L.write_summary(string.format("games=%d max_score=%d\n", games, max_score))
  end
end

local function bot()
  local attract = (L.rd(R.ATRACT) & 0x80) == 0
  L.release_all()
  if attract then
    if L.rd(R.CRDT) == 0 then
      hold.coin = (hold.coin + 1) % 12; L.set("coin", hold.coin < 4)
    else
      hold.start = (hold.start + 1) % 12; L.set("start", hold.start < 4)
    end
    return
  end
  fire_phase = fire_phase + 1
  L.set("fire", (fire_phase % 4) < 2)
  if math.random() < 0.3 then L.set("lup", true); L.set("rdn", true) end  -- slow turn
end

L.on_frame(function()
  bot()
  if have_dbg then
    L.handle_console()
  end
end)

local function dump(t)
  local ks = {}
  for k in pairs(t) do ks[#ks + 1] = k end
  table.sort(ks)
  local out = {}
  for _, k in ipairs(ks) do out[#out + 1] = string.format("%s=%d", k, t[k]) end
  return table.concat(out, "\n")
end
L.on_stop(function()
  L.write_summary(string.format("games=%d max_score=%d\n[kind@pass]\n%s\n[gaps]\n%s\n",
    games, max_score, dump(kinds), dump(gaps)))
end)
