-- pokeyll.lua: "lifelike POKEY" (MODEL-INJECTED). Every RANDOM ($182A) read returns what
-- tools/pokeymodel.py predicts for a chosen real-chip behaviour, instead of MAME's value
-- (MAME returns the poly at the previous scheduler sync; REPORT 12.5).
--
-- usage: local LL = dofile(BZ_HOME .. "/lua/pokeyll.lua")(L)   -- L: a bzlib instance
--        LL.value(pc, d) -> value   (call from an existing $182A read tap), or
--        LL.install_tap()           (install its own read tap)
-- Env: BZ_LL = b | c | d | a | mame
--        b: index = clocks since the SKCTL release + BZ_LL_D (default -2)
--        c: index = clocks since the release + BZ_LL_Q (another start state)
--        d: index = clocks since the release + BZ_LL_D (default -3), +1 for a read when
--           hash(read clock) < BZ_LL_E (marginal sampling edge; deterministic in time)
--        a: free-running: index = clocks since power-on + BZ_LL_Q (the reset does nothing)
--        mame: no change (for checks)
--      BZ_LL_F = mask (hex, e.g. 04): FAULT-INJECTED read fault on top of b/c/d. The value of a
--        RANDOM read within 300 clocks of an SKCTL release (only ROBCHK's game-start reads) is
--        XORed with the mask, if the read clock after release is in BZ_LL_FW (default 80-110,
--        the angle read at 96), with probability BZ_LL_FP (default 1; hashed from the clock).
--        Score RAM is never written.
--      The poly is MAME's 17-bit poly (pokey.cpp poly_init_9_17); RANDOM = bits 8-15.
-- Rewinds: the reset history is a list of (time, held/released) events; when machine time
-- goes back (a save state was loaded) the events after it are dropped, so the model always
-- follows the timeline actually running.
return function(L)
  local LL = {}
  local MODEL = os.getenv("BZ_LL") or "mame"
  local D = tonumber(os.getenv("BZ_LL_D") or (MODEL == "d" and "-3" or "-2"))
  local Q = tonumber(os.getenv("BZ_LL_Q") or "0")
  local E = tonumber(os.getenv("BZ_LL_E") or "0")
  local SEED = tonumber(os.getenv("BZ_SEED") or "1")
  local CLK = 1512000
  local FM = tonumber(os.getenv("BZ_LL_F") or "0", 16)
  local FW_LO, FW_HI = (os.getenv("BZ_LL_FW") or "80-110"):match("(%d+)-(%d+)")
  FW_LO, FW_HI = tonumber(FW_LO), tonumber(FW_HI)
  local FP = tonumber(os.getenv("BZ_LL_FP") or "1")

  -- MAME's poly17 RANDOM bytes
  local N = 0x1FFFF
  local R17 = {}
  do
    local lfsr = 0x1FFFF
    for i = 0, N - 1 do
      local in8 = ((lfsr >> 8) ~ (lfsr >> 13)) & 1
      local in0 = lfsr & 1
      lfsr = lfsr >> 1
      lfsr = (lfsr & 0xFF7F) | (in8 << 7)
      lfsr = (in0 << 16) | lfsr
      R17[i] = (lfsr >> 8) & 0xFF
    end
  end
  local function rnd(p) return R17[p % N] end
  LL.rnd = rnd

  local function clocks(t) return math.floor(t * CLK + 0.5) end
  -- splitmix64-style hash of the read clock, in [0, 1)
  local function h01(x)
    local z = (x * 0x9E3779B97F4A7C15 + SEED * 0xBF58476D1CE4E5B9) & 0xFFFFFFFFFFFFFFFF
    z = ((z ~ (z >> 30)) * 0xBF58476D1CE4E5B9) & 0xFFFFFFFFFFFFFFFF
    z = ((z ~ (z >> 27)) * 0x94D049BB133111EB) & 0xFFFFFFFFFFFFFFFF
    z = z ~ (z >> 31)
    return ((z >> 11) & 0x1FFFFFFFFFFFFF) / 9007199254740992.0
  end

  local events = {}     -- { t, held }: SKCTL bits 0-1 cleared (held) or set (released)
  local last_t = -1
  local snaps, restored = {}, nil
  local function copy(ev) local c = {} for i, e in ipairs(ev) do c[i] = { t = e.t, held = e.held } end return c end
  local function prune(now)
    if restored and now >= restored.t then
      -- the load has happened (or the old branch is past the snapshot time, which a
      -- backward load then prunes below): drop events the old branch added after the
      -- restore request, which are all earlier than the snapshot time on a forward load
      local keep = {}
      for i, e in ipairs(events) do if i <= restored.n or e.t >= restored.t then keep[#keep + 1] = e end end
      events = keep; restored = nil
    end
    if now < last_t then
      while #events > 0 and events[#events].t > now do events[#events] = nil end
      L.count("ll_rewinds")
    end
    last_t = now
  end
  -- startrace calls these with every machine:save / machine:load request, so the reset
  -- history follows the saved states (a load can go forward in time as well as back)
  function LL.snap(name) snaps[name] = { t = L.t(), ev = copy(events) } end
  function LL.restore(name)
    local sn = snaps[name]
    if not sn then return end
    events = copy(sn.ev); restored = { t = sn.t, n = #events }
  end

  LL.sites = {}         -- pc -> { reads, changed }
  L.st_taps = L.st_taps or {}
  L.st_taps[#L.st_taps + 1] = L.mem:install_write_tap(0x182F, 0x182F, "ll_skctl", function(o, d)
    local now = L.t(); prune(now)
    local held = (d & 3) == 0
    local cur = events[#events]
    if not cur or cur.held ~= held then events[#events + 1] = { t = now, held = held } end
    return d
  end)

  function LL.value(pc, d)
    if MODEL == "mame" then return d end
    local now = L.t(); prune(now)
    local s = LL.sites[pc]; if not s then s = { 0, 0 }; LL.sites[pc] = s end
    s[1] = s[1] + 1
    local v
    if MODEL == "a" then
      v = rnd(clocks(now) + Q)
    else
      local ev = events[#events]
      if not ev then return d end                -- before the first reset (power-on): MAME's value
      local c = ev.held and 0 or (clocks(now) - clocks(ev.t))
      if MODEL == "b" then v = rnd(c + D)
      elseif MODEL == "c" then v = rnd(c + Q)
      elseif MODEL == "d" then v = rnd(c + D + ((h01(clocks(now)) < E) and 1 or 0))
      else v = d end
      if FM ~= 0 and not ev.held and c >= FW_LO and c <= FW_HI and h01(clocks(now) + 77) < FP then
        v = v ~ FM; L.count("ll_faults")
      end
    end
    if v ~= d then s[2] = s[2] + 1 end
    return v
  end

  function LL.install_tap()
    L.st_taps[#L.st_taps + 1] = L.mem:install_read_tap(0x182A, 0x182A, "ll_rnd", function(o, d)
      return LL.value(L.cpu.state["CURPC"].value, d)
    end)
  end

  function LL.write_sites()
    local f = io.open(L.outdir .. "/ll_sites.csv", "w")
    if not f then return end
    f:write("pc,reads,changed\n")
    local pcs = {}
    for pc in pairs(LL.sites) do pcs[#pcs + 1] = pc end
    table.sort(pcs)
    for _, pc in ipairs(pcs) do f:write(string.format("%04X,%d,%d\n", pc, LL.sites[pc][1], LL.sites[pc][2])) end
    f:close()
  end

  LL.model = MODEL
  LL.desc = string.format("BZ_LL=%s D=%d Q=%d E=%g", MODEL, D, Q, E)
  if FM ~= 0 then
    LL.desc = LL.desc .. string.format(" F=%02X FW=%d-%d FP=%g", FM, FW_LO, FW_HI, FP)
    L.log("run.txt", "FAULT-INJECTED: RANDOM reads only, " .. LL.desc)
  end
  if MODEL ~= "mame" then
    L.log("run.txt", "MODEL-INJECTED: lifelike POKEY, every RANDOM read replaced: " .. LL.desc)
  end
  return LL
end
