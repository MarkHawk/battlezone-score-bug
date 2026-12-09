-- gamestats.lua: per-game statistics for comparing lifelike-POKEY and stock chunks (run 4).
-- usage: dofile(BZ_HOME .. "/lua/gamestats.lua")(L)   (reads RAM only; writes games.csv)
-- games.csv: t_start, seconds, final score (thousands), kills by score step (tank +1000,
-- missile +2000, super tank +3000, saucer +5000, other steps), deaths, saucers seen
-- (SAUCER flag rising edges), HITS+1 three frames into the game (non-zero = score glitch).
return function(L)
  local R = L.RAM
  local function state()
    if (L.rd(R.ATRACT) & 0x80) ~= 0 then return "game" end
    if (L.rd(R.GOVER) & 0x80) ~= 0 then return "initials" end
    return "attract"
  end
  L.log("games.csv", "t_start,seconds,score_k,tank,missile,super,saucer,other,deaths,saucers_seen,hits1_at_start")
  local g = nil
  local function close(now)
    L.log("games.csv", string.format("%.3f,%.3f,%d,%d,%d,%d,%d,%d,%d,%d,%02X", g.t0, now - g.t0, L.score(), g.k[1], g.k[2],
      g.k[3], g.k[5], g.other, g.deaths, g.saucers, g.h1 or 0))
    if g.h1 and g.h1 ~= 0 then L.count("gs_glitch") end
    L.count("gs_games")
    g = nil
  end
  L.on_frame(function()
    local now = L.t()
    local st = state()
    if st == "game" then
      if not g then
        g = { t0 = now, f = 0, last = L.score(), lives = L.rd(R.LIVES), k = { 0, 0, 0, 0, 0 }, other = 0, deaths = 0,
              saucers = 0, sauc = L.rd(R.SAUCER) ~= 0 }
      end
      g.f = g.f + 1
      if g.f == 3 then g.h1 = L.rd(0xB9) end
      local sc = L.score()
      local d = sc - g.last
      if d > 0 then
        if g.k[d] and d ~= 4 then g.k[d] = g.k[d] + 1 else g.other = g.other + 1 end
      end
      g.last = sc
      local lv = L.rd(R.LIVES)
      if lv < g.lives then g.deaths = g.deaths + (g.lives - lv) end
      g.lives = lv
      local s = L.rd(R.SAUCER) ~= 0
      if s and not g.sauc then g.saucers = g.saucers + 1 end
      g.sauc = s
    elseif g then
      close(now)
    end
  end)
end
