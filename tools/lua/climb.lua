-- climb.lua: natural play past 100,000, many times (run 1 and run 2 never got there: the
-- bots' best natural game was 26,000).
--
-- Inputs only: this script writes no RAM. The aimed bot (same policy as nmi.lua) plays one
-- game. Every BZ_CK_EVERY emulated seconds of play (default 3) it saves a MAME state (a ring
-- of BZ_CK_N, default 8). When the player is hit (LIVES goes down) it loads a checkpoint at
-- least BZ_REWIND seconds (default 9) older and plays on; its random inputs differ from then
-- on (for 2-6 s after each load it drives with random stick combinations), so the hit
-- usually does not happen again. After 4 failed tries from one checkpoint it
-- goes one further back; with none left the hit stands. Every frame is reachable from
-- power-on with the controls alone: the run is one input sequence found by search
-- (rewinding), not one bot's unbroken game. Label: "natural (inputs only), rewound".
--
-- Logs (OUTDIR):
--   crossings.csv  every player score add whose low-byte add carried, i.e. a crossing of a
--                  multiple of 100,000, with HITS before and after
--   rewinds.csv    every rewind (time of the hit, checkpoint loaded)
--   progress.txt   score, lives, crossings, rewinds every 20,000 frames
--
-- Optional fault injection (as lua/adcglitch.lua): BZ_ADC_G=hex and BZ_ADC_CROSS=N. On the
-- Nth crossing add, the add's own reads of HITS+1 return G (read tap; no RAM written; the
-- low-byte add runs normally). From then on there is no rewinding: the game plays out, HITS is
-- logged every 5 s to adc.csv, snapshots at +2 s and at game over, then MAME exits.
-- The bot dodges the robot's shell: when the predicted closest approach is within BZ_DODGE_R
-- (default 1500 position units) it drives forward or back, whichever widens the miss.
-- Loop guard: at most BZ_MAX_PER_SPOT (12) rewinds for hits within the same 5 s of play.
-- Env: BZ_SEED, BZ_LIVES/BZ_BONUS/BZ_MISSILE_AT (DIPs).
local L = dofile(os.getenv("BZ_HOME") .. "/lua/bzlib.lua")
local R, P = L.RAM, L.PC

local seed = tonumber(os.getenv("BZ_SEED") or "1")
math.randomseed(seed)
local CK_EVERY = tonumber(os.getenv("BZ_CK_EVERY") or "3")
local CK_N = tonumber(os.getenv("BZ_CK_N") or "8")
local REWIND = tonumber(os.getenv("BZ_REWIND") or "9")
local DODGE_R = tonumber(os.getenv("BZ_DODGE_R") or "1500")
local MAX_PER_SPOT = tonumber(os.getenv("BZ_MAX_PER_SPOT") or "12")
local G = os.getenv("BZ_ADC_G") and tonumber(os.getenv("BZ_ADC_G"), 16) or nil
local CROSS_N = tonumber(os.getenv("BZ_ADC_CROSS") or "1")

L.apply_dips()
L.install_frame_counter()
L.log("run.txt", string.format("mode=climb seed=%d ck_every=%s ck_n=%d rewind=%s inject=%s cross=%d",
  seed, CK_EVERY, CK_N, REWIND, G and string.format("%02X", G) or "none", CROSS_N))

local function adc0(g, c)   -- NMOS decimal ADC #0 (as tools/adcmodel.py)
  local al = (g & 15) + c
  if al > 9 then al = al + 6 end
  local ah = (g >> 4) + ((al > 15) and 1 or 0)
  if ah > 9 then ah = ah + 6 end
  return ((ah << 4) | (al & 15)) & 0xFF
end

local function state()
  if (L.rd(R.ATRACT) & 0x80) ~= 0 then return "game" end
  if (L.rd(R.GOVER) & 0x80) ~= 0 then return "initials" end
  return "attract"
end

---------------------------------------------------------------------------
-- Crossings and injection
---------------------------------------------------------------------------
local LO = { [P.SHR_STA_LO] = true, [P.SAU_STA_LO] = true }
local HI = { [P.SHR_STA_HI] = true, [P.SAU_STA_HI] = true }
local crossings, rewinds, armed, injected, t_inj = 0, 0, false, false, nil
local cur = nil
L.log("crossings.csv", "time,n,pc,hits_old,hits_new,hi_old,carry_in,hi_written,expected,read_forced,lives,rewinds,note")
L.log("adc.csv", "time,event,hits_hi,hits_lo,score,lives,state")

L.cross_tap = L.mem:install_write_tap(0xB8, 0xB9, "climbw", function(off, data, mask)
  local pc, a, x, y, p = L.regs()
  if off == 0xB8 and LO[pc] then
    cur = { old = L.rd(0xB8), new = data, hi = L.rd(0xB9), c = p & 1, pc = pc }
    if cur.c == 1 then
      crossings = crossings + 1
      cur.n = crossings
      if G and not injected and crossings == CROSS_N then armed = true; cur.forced = true end
    end
  elseif off == 0xB9 and HI[pc] and cur then
    if cur.c == 1 or cur.forced then
      local src = cur.forced and G or cur.hi
      local exp = adc0(src, cur.c)
      L.log("crossings.csv", string.format("%s,%d,%04X,%02X,%02X,%02X,%d,%02X,%02X,%s,%d,%d,%s", L.now(), cur.n or 0, pc,
        cur.old, cur.new, cur.hi, cur.c, data, exp, cur.forced and string.format("%02X", G) or "",
        L.rd(R.LIVES), rewinds, (cur.forced and "INJECTED; " or "") .. (data == exp and "matches model" or "DIFFERS FROM MODEL")))
      L.count("crossing")
    end
    if cur.forced then armed = false; injected = true; t_inj = L.t() end
    cur = nil
  end
  return data
end)

L.cross_rd = L.mem:install_read_tap(0xB9, 0xB9, "climbr", function(off, data, mask)
  if armed then
    L.log("crossings.csv", string.format("%s,,%04X,,,%02X,,,,%02X,,,read of HITS+1 forced", L.now(), L.regs(), data, G))
    return G
  end
  return data
end)

---------------------------------------------------------------------------
-- Checkpoints and rewinding (no RAM written: MAME save states only)
---------------------------------------------------------------------------
local ring, ck_id, next_ck = {}, 0, nil
local loading, load_at, load_frame, fails = false, nil, nil, {}
local evade_until = 0
local spot_n = {}
-- MAME writes NAME.sta under the state directory, in a folder named after the set
local STA = (os.getenv("BZ_OUT") or ".") .. "/sta/" .. L.SET .. "/"
local function exists(name)
  local f = io.open(STA .. name .. ".sta", "rb")
  if f then f:close(); return true end
  return false
end
local function checkpoint(now)
  ck_id = ck_id + 1
  local name = string.format("ck%d", ck_id)   -- unique: a lost save can't leave a stale file
  local ok, err = pcall(function() L.machine:save(name) end)
  if not ok then L.count("save_error"); L.log("errors.txt", L.now() .. " save " .. tostring(err)); return end
  ring[#ring + 1] = { name = name, t = now, id = ck_id }
  while #ring > CK_N do os.remove(STA .. table.remove(ring, 1).name .. ".sta") end
end

L.lives_tap = L.mem:install_write_tap(R.LIVES, R.LIVES, "climbl", function(off, data, mask)
  local old = L.rd(R.LIVES)
  if data >= old or injected or loading or state() ~= "game" then return data end
  -- the NMI start path sets LIVES to 2 + option ($5689 in bzone/bzonea), often lower than
  -- the last game's count: a game start, not a hit
  local pc = L.regs()
  if pc >= P.NMI_START and pc < P.NMI_START + 0x80 then L.count("lives_set_at_start"); return data end
  local now = L.t()
  -- loop guard: at most MAX_PER_SPOT rewinds for hits within the same 5 s of play
  local spot = math.floor(now / 5)
  spot_n[spot] = (spot_n[spot] or 0) + 1
  if spot_n[spot] > MAX_PER_SPOT then
    L.count("hit_kept"); L.log("rewinds.csv", string.format("%s,hit kept (loop guard),lives=%d", L.now(), data))
    return data
  end
  -- newest checkpoint at least REWIND s old, stepping one further back per 4 failures
  local pick
  for i = #ring, 1, -1 do
    if now - ring[i].t >= REWIND and exists(ring[i].name) then pick = i; break end
  end
  while pick and ((fails[ring[pick].id] or 0) >= 4 or not exists(ring[pick].name)) do pick = pick > 1 and pick - 1 or nil end
  if not pick then
    L.count("hit_kept"); L.log("rewinds.csv", string.format("%s,hit kept (no checkpoint left),lives=%d", L.now(), data))
    return data
  end
  local ck = ring[pick]
  fails[ck.id] = (fails[ck.id] or 0) + 1
  rewinds = rewinds + 1; L.count("rewind")
  L.log("rewinds.csv", string.format("%s,load %s (t=%.2f id=%d try %d),score=%d", L.now(), ck.name, ck.t, ck.id, fails[ck.id], L.score()))
  for i = #ring, pick + 1, -1 do os.remove(STA .. table.remove(ring, i).name .. ".sta") end   -- now in the future
  local ok, err = pcall(function() L.machine:load(ck.name) end)
  if not ok then L.count("load_error"); L.log("errors.txt", L.now() .. " load " .. tostring(err)); return data end
  loading, load_at, load_frame = ck.t, now, L.screen:frame_number()
  return data
end)

---------------------------------------------------------------------------
-- Per-frame: attract inputs, checkpoints, progress, post-injection logging
---------------------------------------------------------------------------
local hold, max_score, last_log, snapped, last_state = 0, 0, 0, false, nil
L.frame_cbs[#L.frame_cbs + 1] = function()
  local now, st = L.t(), state()
  -- a load is confirmed when the screen frame number goes back
  if loading and L.screen:frame_number() < load_frame then
    loading = false; cur = nil; next_ck = now + CK_EVERY; L.count("load_ok")
    evade_until = now + 2 + 4 * math.random()   -- play differently from here on
  elseif loading and now > load_at + 2 then   -- the load never happened: the hit stands
    L.count("load_lost"); L.log("errors.txt", L.now() .. " load not seen"); loading = false
  end
  if st == "game" and not injected and not loading then
    if not next_ck then next_ck = now + CK_EVERY end
    if now >= next_ck then checkpoint(now); next_ck = now + CK_EVERY end
  end
  local sc = L.score()
  if sc > max_score then max_score = sc end
  if injected then
    if now - last_log >= 5 or st ~= last_state then
      last_log = now
      L.log("adc.csv", string.format("%.2f,after,%02X,%02X,%d,%d,%s", now, L.rd(0xB9), L.rd(0xB8), sc, L.rd(R.LIVES), st))
    end
    if not snapped and now - t_inj >= 2 then L.screen:snapshot("after_inject.png"); snapped = true end
    if st ~= "game" and last_state == "game" then
      L.screen:snapshot("game_over.png")
      L.log("run.txt", string.format("game over after injection: HITS+1=%02X HITS=%02X", L.rd(0xB9), L.rd(0xB8)))
      L.write_summary(string.format("crossings=%d rewinds=%d max_score=%d injected=1\n", crossings, rewinds, max_score))
      L.machine:exit()
    end
  end
  last_state = st
  if (L.gframe % 20000) == 0 then
    L.log("progress.txt", string.format("%s score=%d max=%d lives=%d crossings=%d rewinds=%d", L.now(), sc, max_score,
      L.rd(R.LIVES), crossings, rewinds))
    L.write_summary(string.format("crossings=%d rewinds=%d max_score=%d\n", crossings, rewinds, max_score))
  end
end

---------------------------------------------------------------------------
-- Inputs: coin and start in attract; aimed play in game (policy of nmi.lua)
---------------------------------------------------------------------------
local fire_phase, wander = 0, 0
local evade_hold, evade_keys = nil, {}
L.on_frame(function()
  L.release_all()
  local st = state()
  if st ~= "game" then
    hold = (hold + 1) % 12
    if st == "attract" and not injected then
      if L.rd(R.CRDT) == 0 then L.set("coin", hold < 4) else L.set("start", hold < 4) end
    end
    return
  end
  fire_phase = fire_phase + 1
  L.set("fire", (fire_phase % 4) < 2)
  if wander > 0 then wander = wander - 1; L.set("lup", true); L.set("rup", true); return end
  if math.random() < 0.002 then wander = math.random(20, 120) end
  if L.rd(R.OBJCOL) ~= 0 then L.set("ldn", true); L.set("rdn", true); return end
  -- after a rewind: random stick combinations, each held 0.2-1 s, so the replay diverges
  if L.t() < evade_until then
    if not evade_hold or L.t() >= evade_hold then
      evade_keys = {}
      for _, k in ipairs({ "lup", "ldn", "rup", "rdn" }) do evade_keys[k] = math.random() < 0.5 end
      evade_hold = L.t() + 0.2 + 0.8 * math.random()
    end
    for k, v in pairs(evade_keys) do L.set(k, v) end
    return
  end
  local px, py = L.rd16(R.TPOSX), L.rd16(R.TPOSY)
  -- dodge: the robot's shell (FIRECT+2 in flight) passing within DODGE_R of the player
  local fc = L.rd(R.FIRECT + 2)
  if fc > 0 and fc < 0x80 then
    local dx = L.s16((L.rd16(R.SHELLX + 2) - px) & 0xFFFF)
    local dy = L.s16((L.rd16(R.SHELLY + 2) - py) & 0xFFFF)
    local vx, vy = L.s16(L.rd16(R.SINCX + 2)), L.s16(L.rd16(R.SINCY + 2))
    local vv = vx * vx + vy * vy
    if vv > 0 then
      local k = -(dx * vx + dy * vy) / vv           -- passes to the closest approach
      local cx, cy = dx + vx * k, dy + vy * k
      if k > 0 and k < 120 and cx * cx + cy * cy < DODGE_R * DODGE_R then
        local a = L.rd(R.TANGLE) * math.pi / 128
        -- driving forward moves the player along the heading, i.e. the miss vector by -h
        local fwd = -(cx * math.cos(a) + cy * math.sin(a)) >= 0
        L.set(fwd and "lup" or "ldn", true); L.set(fwd and "rup" or "rdn", true)
        L.count("dodge_frames")
        return
      end
    end
  end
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
end)

L.on_stop(function()
  L.write_summary(string.format("crossings=%d rewinds=%d max_score=%d injected=%d\n", crossings, rewinds, max_score,
    injected and 1 or 0))
end)
