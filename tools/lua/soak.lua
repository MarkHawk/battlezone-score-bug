-- soak.lua: headless scripted play with the HITS watchpoint and debugger checks.
-- Env: BZ_HOME (repo), BZ_OUT (output dir), BZ_SEED (bot RNG seed),
--      BZ_MISSILE=1 to force missiles in (poke R2D3 state at robot reset),
--      BZ_SUPERTANK=1 to force the super-tank counter range (NOR2D3=5..127).
local L = dofile(os.getenv("BZ_HOME") .. "/lua/bzlib.lua")
local R = L.RAM

local seed = tonumber(os.getenv("BZ_SEED") or "1")
math.randomseed(seed)
local force_missile = os.getenv("BZ_MISSILE") == "1"
local force_super = os.getenv("BZ_SUPERTANK") == "1"

-- earliest missile + max bonus life checks the NEWLIF path often
for name, f in pairs(L.machine.ioport.ports[":DSW0"].fields) do
  local s = {}
  for v, label in pairs(f.settings) do s[#s + 1] = string.format("%d=%s", v, label) end
  table.sort(s)
  L.log("dips.txt", name .. ": default=" .. f.defvalue .. " " .. table.concat(s, ", "))
end
local function pick(port, fname, want)
  local f = L.machine.ioport.ports[port].fields[fname]
  for v, label in pairs(f.settings) do
    if label == want then f.user_value = v; return true end
  end
  return false
end
pick(":DSW0", "Missile appears at", "5000")
pick(":DSW0", "Bonus Life", "15k and 100k")

L.install_hits_watch()
L.install_overlap_watch()
L.install_frame_counter()
local have_dbg = L.install_debug_checks()
L.log("run.txt", "seed=" .. seed .. " missile=" .. tostring(force_missile) .. " super=" .. tostring(force_super) .. " debug=" .. tostring(have_dbg))

local games, last_attract = 0, true
local hold = { coin = 0, start = 0 }
local fire_phase = 0
local wander = 0
local max_score = 0

-- Missile forcing: whenever a fresh robot tank is placed (R2D3FL becomes 0 while in game)
-- we let it be; ROBCHK already picks R2D3 at 50% once HITS >= MISLVL (5000 via DIP).
-- With BZ_MISSILE we additionally bump the odds by forcing the random gate: on the frame
-- after TANKCK resets R2D3FL to 0 we set TIMOUT so ROBCHK re-runs soon. Simpler and
-- closer to real play than poking R2D3FL directly.
local last_r2 = 0

L.frame_cbs[#L.frame_cbs + 1] = function()
  local attract = (L.rd(R.ATRACT) & 0x80) == 0
  if last_attract and not attract then games = games + 1; L.count("games") end
  last_attract = attract
  local sc = L.score()
  if sc > max_score then max_score = sc end
  if force_super and not attract then
    local n = L.rd(R.NOR2D3)
    if n >= 0x80 or n < 5 then L.wr(R.NOR2D3, 5) end
  end
  if force_missile and not attract then
    local r2 = L.rd(R.R2D3FL)
    if r2 == 0 and last_r2 ~= 0 then L.wr(R.TIMOUT, 3) end
    last_r2 = r2
  end
  if (L.gframe % 20000) == 0 then
    L.log("progress.txt", string.format("%s games=%d score=%d max=%d flags=%d", L.now(), games, sc, max_score, L.flags))
    L.write_summary(string.format("games=%d max_score=%d\n", games, max_score))
  end
end

local function bot()
  local attract = (L.rd(R.ATRACT) & 0x80) == 0
  L.release_all()
  if attract then
    -- coin up and start
    if L.rd(R.CRDT) == 0 then
      hold.coin = (hold.coin + 1) % 12
      L.set("coin", hold.coin < 4)
    else
      hold.start = (hold.start + 1) % 12
      L.set("start", hold.start < 4)
    end
    return
  end
  fire_phase = fire_phase + 1
  L.set("fire", (fire_phase % 4) < 2)
  if wander > 0 then
    wander = wander - 1
    L.set("lup", true); L.set("rup", true)
    return
  end
  if math.random() < 0.002 then wander = math.random(20, 120) end
  if L.rd(0xC8) ~= 0 then -- OBJCOL: blocked, back off
    L.set("ldn", true); L.set("rdn", true)
    return
  end
  -- Aim: heading TANGLE*360/256 is counter-clockwise from +X; lup+rdn turns clockwise.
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
  if diff < -2 then
    L.set("lup", true); L.set("rdn", true)
  elseif diff > 2 then
    L.set("ldn", true); L.set("rup", true)
  elseif math.random() < 0.2 then
    L.set("lup", true); L.set("rup", true)
  end
end

L.on_frame(function()
  bot()
  if have_dbg then
    L.handle_console()
  end
end)

L.on_stop(function()
  L.write_summary(string.format("games=%d max_score=%d\n", games, max_score))
end)
