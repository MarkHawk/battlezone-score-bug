-- nmi.lua: NMI-timing mode. Natural play (aimed bot, games run to game over and initials
-- entry), with coins and Start pressed at random emulated times (sub-frame, via read-time
-- input injection in bzlib) so that the NMI that sees them lands at every phase of the
-- main loop:
--   attract / high-score display: coin, then Start at a random time (25% within 1.5 s of
--     the end of a game, to hit the game-over -> attract -> CKSCOR window)
--   in play: coins and Start (with credits) at random (exponential gaps), plus triggered
--     a few ms after score adds, explosions, saucer hits and the player's death
-- No RAM is written. Detectors: the HITS watch, the HITS+1 watchpoint (bzlib), and
-- "HITS+1 non-zero on the first frame of a new game".
-- Env: BZ_SEED, BZ_INITIALS (default NMI), BZ_LIVES/BZ_BONUS/BZ_MISSILE_AT (DIPs),
--      BZ_COVER=1 (coverage, NMI-start histogram), BZ_STOP_AFTER_FLAG=secs (kits).
local L = dofile(os.getenv("BZ_HOME") .. "/lua/bzlib.lua")
local R = L.RAM
-- run 4: BZ_LL (lifelike POKEY, MODEL-INJECTED: every RANDOM read replaced, lua/pokeyll.lua)
-- and BZ_GAMESTATS=1 (games.csv for side-effect comparisons, lua/gamestats.lua)
local LL = nil
if os.getenv("BZ_LL") then
  LL = dofile(os.getenv("BZ_HOME") .. "/lua/pokeyll.lua")(L)
  LL.install_tap()
end
if os.getenv("BZ_GAMESTATS") == "1" then dofile(os.getenv("BZ_HOME") .. "/lua/gamestats.lua")(L) end

local seed = tonumber(os.getenv("BZ_SEED") or "1")
math.randomseed(seed)
local longplay = os.getenv("BZ_LONGPLAY") == "1"
local initials = os.getenv("BZ_INITIALS") or (longplay and "BOT" or "NMI")
-- replay kits: after BZ_FINISH_AT emulated seconds, stop playing and pressing anything, let
-- the game run out to game over, enter BZ_INITIALS, and stop once the table shows them
local finish_at = tonumber(os.getenv("BZ_FINISH_AT") or "")
local function finishing() return finish_at and L.t() >= finish_at end

L.apply_dips()
-- Detector/controller self-test only (BZ_SELFTEST=1): patch the in-memory ROM so SHRTCK's
-- "STA ZX,EXPCNT" after LDA #$70 becomes "STA $B9" (same as fuzz.lua): a robot kill then
-- writes $70 to HITS+1 from a non-score PC. Never used in a real run.
if os.getenv("BZ_SELFTEST") == "1" then
  local a = L.PC.AFTER_EXINIT + 2
  local rg = L.machine.memory.regions[":maincpu"]
  rg:write_u8(a, 0x85); rg:write_u8(a + 1, 0xB9)
  L.log("run.txt", string.format("SELFTEST: patched $%04X to STA $B9", a))
end
-- BZ_GAPS=1 (run-2 "gaps" mode): aim at what run 1 never reached. RAM POKED: at the start
-- of half the games the score is parked just below 100,000 / 1,000,000 / 10,000,000 (logged
-- to pokes.csv), so code that reads a non-zero HITS+1 runs; random stick combinations; and
-- random Language, Coinage and Bonus Coins settings (free play included).
local gaps = os.getenv("BZ_GAPS") == "1"
-- BZ_RANDOM_DIPS=1 (run 3): the same random Language/Coinage/Bonus Coins as gaps mode, in
-- nmi and longplay chunks (DIPs are inputs, nothing is poked)
if gaps or os.getenv("BZ_RANDOM_DIPS") == "1" then
  for _, spec in ipairs({ { ":DSW0", "Language" }, { ":DSW1", "Coinage" }, { ":DSW1", "Bonus Coins" } }) do
    local f = L.machine.ioport.ports[spec[1]].fields[spec[2]]
    local vals = {}
    for v in pairs(f.settings) do vals[#vals + 1] = v end
    table.sort(vals)
    f.user_value = vals[math.random(#vals)]
    L.log("run.txt", string.format("gaps dip %s=%s", spec[2], f.settings[f.user_value]))
  end
end
L.install_hits_watch()
L.install_overlap_watch()
L.install_frame_counter()
local have_dbg = L.install_debug_checks()
L.install_injector()
L.install_start_check()
L.install_recorder()
L.log("run.txt", "mode=" .. (gaps and "gaps" or longplay and "longplay" or "nmi") .. " seed=" .. seed .. " initials=" .. initials .. " debug=" .. tostring(have_dbg))

local function U(a, b) return a + (b - a) * math.random() end
local function expo(mean) return -mean * math.log(1 - math.random()) end
local function state()
  if (L.rd(R.ATRACT) & 0x80) ~= 0 then return "game" end
  if (L.rd(R.GOVER) & 0x80) ~= 0 then return "initials" end
  return "attract"
end

local function press(kind, t0, why)
  if #L.windows >= 12 then return end
  local dur = kind == "coin" and U(0.04, 0.16) or U(0.003, 0.2)
  L.inject(kind, t0, dur, why)
  L.count("inj_" .. kind .. "_" .. state())
end

-- triggered presses: a few ms after game events (taps run at CPU time, inside the event)
local function trigger(p, why)
  if longplay or finishing() or state() ~= "game" or math.random() >= p then return end
  local now = L.t()
  if L.rd(R.CRDT) > 0 and math.random() < 0.5 then press("start", now + U(0, 0.02), why)
  else press("coin", now + U(0, 0.02), why) end
end
L.nmi_taps = {
  L.mem:install_write_tap(0xB8, 0xB8, "nmi_hits", function(o, d) trigger(0.3, "score_add"); return d end),
  L.mem:install_write_tap(R.LIVES, R.LIVES, "nmi_lives", function(o, d)
    if d ~= L.rd(R.LIVES) then trigger(0.6, "lives") end; return d end),
  L.mem:install_write_tap(R.EXPCNT, R.EXPCNT + 2, "nmi_exp", function(o, d)
    if (o == R.EXPCNT or o == R.EXPCNT + 2) and (d == 0x70 or d == 0xFF) then trigger(0.2, "explosion") end; return d end),
  -- game over: WNSHLD writes ATRACT=0 and jumps to CKSCOR, which runs with GOVER=1 (Start
  -- accepted) until it sets GOVER bit 7. Press Start within one NMI period (~4.1 ms) of that
  -- write, half the time, so the NMI's start path can land inside CKSCOR.
  L.mem:install_write_tap(R.ATRACT, R.ATRACT, "nmi_end", function(o, d)
    if longplay or finishing() then return d end
    if (d & 0x80) == 0 and (L.rd(R.ATRACT) & 0x80) ~= 0 and math.random() < 0.5 then
      press("start", L.t() + U(0, 0.0045), "game_over_ckscor")
    end
    return d
  end),
  -- last life: make sure a credit is there for the game-over press
  L.mem:install_write_tap(R.LIVES, R.LIVES, "nmi_last", function(o, d)
    if not longplay and not finishing() and d == 1 and d ~= L.rd(R.LIVES) and L.rd(R.CRDT) == 0 then
      press("coin", L.t() + U(0.05, 0.5), "last_life")
    end
    return d
  end),
  L.mem:install_write_tap(R.SCOLFG, R.SCOLFG, "nmi_sc", function(o, d)
    if d == 0x40 then trigger(0.3, "saucer_hit") end; return d end),
}

-- scheduler state
local last_state, start_at, coin_at = nil, nil, nil
local next_coin, next_start = 0, 0
local games, max_score, last_attract = 0, 0, true

-- longplay attract length (run 3: up to minutes, so the attract cycle reaches the logo)
local att_min = tonumber(os.getenv("BZ_ATTRACT_MIN") or "2")
local att_max = tonumber(os.getenv("BZ_ATTRACT_MAX") or "15")
-- BZ_INITIALS_WRAP=1: before each letter, step down 1-30 times first (through blank and the
-- wrap from A to the end of the alphabet: LETCHK), then on to the wanted letter
local wrap = os.getenv("BZ_INITIALS_WRAP") == "1"
local detour, detour_letter = 0, -1
local function initials_entry()
  if wrap then
    local i = L.rd(L.LETR)
    if i ~= detour_letter then detour_letter = i; detour = math.random(1, 30) end
    if detour > 0 then
      if not (L.pending("inc") or L.pending("dec") or L.pending("fire")) then
        L.inject("dec", L.t(), 0.02); detour = detour - 1
      end
      return
    end
  end
  L.enter_initials(initials)
end

local function schedule_attract(now)
  if longplay then start_at = now + U(att_min, att_max)
  else start_at = now + (math.random() < 0.25 and U(0, 1.5) or U(0, 25)) end
  if L.rd(R.CRDT) == 0 then coin_at = now + U(0, math.max(0.2, start_at - now - 0.3)) else coin_at = nil end
end

L.frame_cbs[#L.frame_cbs + 1] = function()
  local now, st = L.t(), state()
  if st ~= last_state then
    if st == "attract" then schedule_attract(now) end
    if st == "game" then
      L.parked_game = false
      next_coin, next_start = now + expo(8), now + expo(10)
      if gaps and math.random() < tonumber(os.getenv("BZ_PARK_P") or "0.5") then
        local hi = ({ 0x00, 0x09, 0x99 })[math.random(3)]
        local lo = 0x90 + math.random(0, 9)
        L.wr(0xB8, lo); L.wr(0xB9, hi)
        L.parked_game = true
        L.count("gaps_park"); L.log("pokes.csv", string.format("%s,park,%02X%02X", L.now(), hi, lo))
      end
    end
    last_state = st
  end
  if finishing() then
    if st == "initials" then L.enter_initials(initials); L.finish_seen_initials = true
    elseif st == "attract" and not L.finish_seen_initials then
      L.finish_wait = (L.finish_wait or 0) + 1
      if L.finish_wait > 1200 then L.log("run.txt", "finish: game over without initials entry, stopping"); L.machine:exit() end
    elseif st == "attract" and L.finish_seen_initials then
      -- wait for the attract cycle to show the high-score table (DSPLAY $33C bit 7), keep it
      -- on screen for a few seconds, snapshot it, then stop
      L.finish_done = (L.finish_done or 0) + 1
      if (L.rd(0x33C) & 0x80) ~= 0 then L.finish_table = (L.finish_table or 0) + 1 end
      if L.finish_table == 60 then L.screen:snapshot("final_table.png") end
      if (L.finish_table or 0) > 200 or L.finish_done > 6000 then
        L.log("run.txt", "finish: initials entered, table shown " .. (L.finish_table or 0) .. " frames, stopping"); L.machine:exit()
      end
    end
  elseif st == "attract" then
    if coin_at and now >= coin_at then press("coin", now + U(0, 0.025), "attract"); coin_at = nil end
    if start_at and now >= start_at then
      if L.rd(R.CRDT) == 0 and not L.pending("coin") then
        coin_at = now; start_at = now + U(0.3, 3)        -- no credit yet: coin first, retry
      else
        press("start", now + U(0, 0.025), "attract"); start_at = now + 8 + U(0, 10)  -- retry if ignored
      end
    end
  elseif st == "initials" then
    initials_entry()
  elseif st == "game" and not longplay then
    if now >= next_coin then press("coin", now + U(0, 0.025), "random"); next_coin = now + expo(8) end
    if now >= next_start then
      if L.rd(R.CRDT) > 0 then press("start", now + U(0, 0.025), "random") end
      next_start = now + expo(10)
    end
  end
  local attract = st ~= "game"
  if last_attract and not attract then games = games + 1; L.count("games") end
  last_attract = attract
  local sc = L.score()
  if sc > max_score then max_score = sc end
  if (L.gframe % 20000) == 0 then
    L.log("progress.txt", string.format("%s games=%d score=%d max=%d flags=%d", L.now(), games, sc, max_score, L.flags))
    L.write_summary(string.format("games=%d max_score=%d\n", games, max_score))
    if LL then LL.write_sites() end
  end
end

-- aimed play (same policy as soak.lua), in game only; attract inputs come from injection
local fire_phase, wander = 0, 0
local function bot()
  L.release_all()
  if state() ~= "game" or finishing() then return end
  fire_phase = fire_phase + 1
  L.set("fire", (fire_phase % 4) < 2)
  if wander > 0 then wander = wander - 1; L.set("lup", true); L.set("rup", true); return end
  if math.random() < 0.002 then wander = math.random(20, 120) end
  if L.rd(R.OBJCOL) ~= 0 then L.set("ldn", true); L.set("rdn", true); return end
  if gaps and math.random() < 0.1 then
    for _, k in ipairs({ "lup", "ldn", "rup", "rdn" }) do L.set(k, math.random() < 0.4) end
    return
  end
  local px, py = L.rd16(R.TPOSX), L.rd16(R.TPOSY)
  local tx, ty
  if L.rd(R.SAUCER) ~= 0 and L.rd(R.SCOLFG) == 0 and (fire_phase // 300) % 2 == 0 then
    tx, ty = L.rd16(R.SAPOSX), L.rd16(R.SAPOSY)
  else
    tx, ty = L.rd16(R.TPOSX + 2), L.rd16(R.TPOSY + 2)
  end
  local dx, dy = L.s16((tx - px) & 0xFFFF), L.s16((ty - py) & 0xFFFF)
  local want = math.floor(math.atan(dy, dx) * 128 / math.pi + 0.5) & 0xFF
  local diff = ((want - L.rd(R.TANGLE) + 128) & 0xFF) - 128
  if diff < -2 then L.set("lup", true); L.set("rdn", true)
  elseif diff > 2 then L.set("ldn", true); L.set("rup", true)
  elseif math.random() < 0.2 then L.set("lup", true); L.set("rup", true) end
end

L.on_frame(function()
  bot()
  if have_dbg then L.handle_console() end
end)

L.on_stop(function()
  if LL then LL.write_sites() end
  L.write_summary(string.format("games=%d max_score=%d\n", games, max_score))
end)

-- Control for a script that loads this one with dofile (e.g. adcglitch.lua): start the
-- finish early, at emulated time t, if that is before BZ_FINISH_AT. (A global does not work:
-- MAME runs the autoboot script in its own environment.)
return {
  finish_at = function(t) if not finish_at or t < finish_at then finish_at = t end end,
}
