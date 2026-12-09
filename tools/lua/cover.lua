-- cover.lua: coverage and range instrumentation (BZ_COVER=1). Loaded by bzlib after the
-- debug checks. Nothing here writes emulated state, so a covered run replays a plain run
-- of the same seed exactly.
--
--   cover.txt    every decoded ROM instruction executed at least once (pc, first gframe)
--   ranges.txt   for each store that can reach HITS+1: min/max of its index (or effective
--                address for indirect modes), and whether the exact dangerous value occurred
--   states.txt   game-state counters (high-score entry, bonus life, super bonus, death and
--                kill on one frame, robot shell kills saucer, both shells exploding on one
--                frame, game start during explosion/sound, attract->game) and a histogram
--                of the main-loop PC interrupted by the NMI that starts a game
-- Inputs: out/maps/<set>.code and <set>.cand from tools/storescan.py --code-out/--cand-out.
return function(L)
  local set = L.SET
  local dbg = L.dbg
  local maps = os.getenv("BZ_HOME") .. "/../out/maps/" .. set
  local C = { seen = {}, ranges = {}, states = setmetatable({}, { __index = function() return 0 end }),
              nmi_ret = setmetatable({}, { __index = function() return 0 end }) }
  L.cover = C

  -- predicted breakpoint index so each bp can disable itself in its own action
  local next_id
  local function bpset_self(addr, cond, tagfmt, args)
    local guess = next_id or 0
    local id = dbg:bpset(addr, cond, string.format('printf "BZ|%s",%s;bpdisable %X;g', tagfmt, args, guess))
    if id ~= guess then
      -- first call (or a gap): reset with the real index
      dbg:bpclear(id)
      id = dbg:bpset(addr, cond, string.format('printf "BZ|%s",%s;bpdisable %X;g', tagfmt, args, id + 1))
    end
    next_id = id + 1
    return id
  end

  -- 1. execution coverage: one self-disabling breakpoint per decoded instruction
  -- (installed after the range and NMI-start breakpoints below: MAME triggers only one
  -- breakpoint per instruction, so addresses that already carry a reporting breakpoint get
  -- no coverage breakpoint and count as covered when their own report arrives)

  -- 2. index ranges at every store that can reach HITS+1
  -- expr: the value whose range we track; danger: the value that would hit $B9
  local function cand_expr(mode, v)
    if mode == "zpx" or mode == "absx" then return "x", (0xB9 - v) & 0xFF
    elseif mode == "zpy" or mode == "absy" then return "y", (0xB9 - v) & 0xFF
    elseif mode == "indy" then return string.format("((w@%X+y)&ffff)", v), 0xB9
    elseif mode == "indx" then return string.format("w@((%X+x)&ff)", v), 0xB9
    end
  end
  for line in io.lines(maps .. ".cand") do
    local pc, mn, mode, v = line:match("^(%x+),(%a+),(%a+),(%x+)")
    pc, v = tonumber(pc, 16), tonumber(v, 16)
    local expr, danger = cand_expr(mode, v)
    if expr then
      local r = { pc = pc, mn = mn, mode = mode, base = v, expr = expr, danger = danger, hits = 0 }
      C.ranges[pc] = r
      r.bp = dbg:bpset(pc, "1", string.format('printf "BZ|RNG|%04X %%X",%s;g', pc, expr))
      next_id = nil
      r.exact = bpset_self(pc, string.format("%s == %X", expr, danger), "EXACT|%04X a=%02X x=%02X y=%02X", "pc,a,x,y")
    end
  end

  -- tighten a range breakpoint to fire only outside [lo, hi]
  local function retighten(r)
    dbg:bpclear(r.bp)
    r.bp = dbg:bpset(r.pc, string.format("%s < %X || %s > %X", r.expr, r.lo, r.expr, r.hi),
      string.format('printf "BZ|RNG|%04X %%X",%s;g', r.pc, r.expr))
    next_id = nil
  end

  -- 3. NMI game start: which main-loop PC was interrupted (stack at $5643: Y,X,A,P,PCL,PCH)
  local start_pc = L.PC.NMI_START
  if start_pc then
    L.bp(start_pc, "", "NMISTART", "ret=%04X sp=%02X exp=%02X%02X sxp=%02X snd=%02X sc=%02X pt=%02X sup=%02X gover=%02X",
      "w@(sp+5),sp," ..
      string.format("b@%X,b@%X,b@%X,b@%X,b@%X,b@%X,b@%X,b@%X", L.RAM.EXPCNT, L.RAM.EXPCNT + 2, L.RAM.SXPCNT,
        L.RAM.SNDWRD, L.RAM.SCOLFG, L.RAM.POINT, L.RAM.SUPER, L.RAM.GOVER))
  end

  local taken = { [L.PC.SHR_ADD] = "SHR_ADD", [L.PC.SAU_HIT] = "SAU_HIT", [L.PC.SAU_ADD] = "SAU_ADD" }
  if start_pc then taken[start_pc] = "NMISTART" end
  for pc in pairs(C.ranges) do taken[pc] = "RNG" end
  C.tag_pc = {}
  for pc, tag in pairs(taken) do if tag ~= "RNG" then C.tag_pc[tag] = pc end end
  local ncode = 0
  for line in io.lines(maps .. ".code") do
    local a = tonumber(line:match("^(%x+)"), 16)
    if not taken[a] then bpset_self(a, "1", "COV|%04X", "pc") end
    ncode = ncode + 1
  end
  C.ncode = ncode

  -- 4. state detectors from RAM write taps (frame-scoped events)
  local R = L.RAM
  local ev = {}            -- events in the current gframe
  local function note(k) ev[k] = true; C.states[k] = C.states[k] + 1 end
  C.gover_tap = L.mem:install_write_tap(R.GOVER, R.GOVER, "cov_gover", function(o, d)
    if (d & 0x80) ~= 0 and (L.rd(R.GOVER) & 0x80) == 0 then note("highscore_entry") end
    return d
  end)
  C.super_tap = L.mem:install_write_tap(R.SUPER, R.SUPER, "cov_super", function(o, d)
    if (d & 0x80) ~= 0 and (L.rd(R.SUPER) & 0x80) == 0 then note("super_bonus") end
    return d
  end)
  C.lives_tap = L.mem:install_write_tap(R.LIVES, R.LIVES, "cov_lives", function(o, d)
    local old = L.rd(R.LIVES)
    if L.poking or d == old then return d end             -- RMW dummy write
    if (L.rd(R.ATRACT) & 0x80) ~= 0 then
      if d == ((old + 1) & 0xFF) then note("bonus_life")
      elseif d == ((old - 1) & 0xFF) then note("player_death") end
    end
    return d
  end)
  C.fire_tap = L.mem:install_write_tap(R.FIRECT, R.FIRECT + 2, "cov_fire", function(o, d)
    if (o == R.FIRECT or o == R.FIRECT + 2) and (d == 0x80 or d == 0xA0) and L.rd(o) ~= d then
      note(o == R.FIRECT and "shell_explode_player" or "shell_explode_robot")
    end
    return d
  end)
  C.sc_tap = L.mem:install_write_tap(R.SCOLFG, R.SCOLFG, "cov_scolfg", function(o, d)
    if d == 0x40 and L.rd(R.SCOLFG) ~= 0x40 then
      local x = L.cpu.state["X"].value
      note(x == 0 and "saucer_killed_by_player" or "saucer_killed_by_robot")
    end
    return d
  end)
  C.atr_tap = L.mem:install_write_tap(R.ATRACT, R.ATRACT, "cov_atract", function(o, d)
    local old = L.rd(R.ATRACT)
    if (d & 0x80) ~= 0 and (old & 0x80) == 0 then note("attract_to_game") end
    if (d & 0x80) == 0 and (old & 0x80) ~= 0 then note("game_to_attract") end
    return d
  end)
  L.on_score_cover = function(kind) if kind ~= "robot" then note("player_kill") end end

  L.frame_cbs[#L.frame_cbs + 1] = function()
    if ev.player_death and ev.player_kill then C.states.death_and_kill_same_frame = C.states.death_and_kill_same_frame + 1 end
    if ev.shell_explode_player and ev.shell_explode_robot then C.states.both_shells_explode_same_frame = C.states.both_shells_explode_same_frame + 1 end
    ev = {}
  end

  -- console output from the COV/RNG/EXACT/NMISTART breakpoints
  local function mark(pc) if not C.seen[pc] then C.seen[pc] = L.gframe end end
  C.handle = function(tag, rest)
    local tpc = C.tag_pc[tag]
    if tpc then mark(tpc) end
    if tag == "COV" then
      local pc = tonumber(rest, 16)
      if not C.seen[pc] then C.seen[pc] = L.gframe end
      return true
    elseif tag == "RNG" then
      local pc, val = rest:match("^(%x+) (%x+)")
      local r = C.ranges[tonumber(pc, 16)]
      val = tonumber(val, 16)
      mark(r.pc)
      if val == r.danger and not r.exact_seen then
        r.exact_seen = string.format("[g%d via range]", L.gframe)
        L.log("exact.txt", L.now() .. " " .. rest .. " (range bp)")
      end
      r.hits = r.hits + 1
      if not r.lo or val < r.lo then r.lo = val end
      if not r.hi or val > r.hi then r.hi = val end
      r.dirty = true
      return true
    elseif tag == "EXACT" then
      local pc = tonumber(rest:match("^(%x+)"), 16)
      local r = C.ranges[pc]
      mark(pc)
      if not r.lo or r.danger < r.lo then r.lo = r.danger; r.dirty = true end
      if not r.hi or r.danger > r.hi then r.hi = r.danger; r.dirty = true end
      r.exact_seen = (r.exact_seen or "") .. string.format("[g%d %s]", L.gframe, rest)
      L.log("exact.txt", L.now() .. " " .. rest)
      return true
    elseif tag == "NMISTART" then
      local ret = tonumber(rest:match("ret=(%x+)"), 16)
      C.nmi_ret[ret] = C.nmi_ret[ret] + 1
      local exp, sxp, snd, sc, pt = rest:match("exp=(%x+) sxp=(%x+) snd=(%x+) sc=(%x+) pt=(%x+)")
      if tonumber(exp, 16) ~= 0 then C.states.start_during_explosion = C.states.start_during_explosion + 1 end
      if tonumber(sxp, 16) ~= 0 then C.states.start_during_shell_explosion = C.states.start_during_shell_explosion + 1 end
      if tonumber(snd, 16) ~= 0 or tonumber(pt, 16) ~= 0 then C.states.start_during_sound = C.states.start_during_sound + 1 end
      if tonumber(sc, 16) ~= 0 then C.states.start_during_saucer_explosion = C.states.start_during_saucer_explosion + 1 end
      L.log("nmistart.txt", L.now() .. " " .. rest)
      return true
    end
    return false  -- other tags (SHR_ADD etc.) continue to bzlib's handler
  end

  C.after_console = function()
    for _, r in pairs(C.ranges) do
      if r.dirty then r.dirty = false; retighten(r) end
    end
  end

  C.write = function()
    local f = assert(io.open(L.outdir .. "/cover.txt", "w"))
    local n = 0
    for pc, g in pairs(C.seen) do f:write(string.format("%04X %d\n", pc, g)); n = n + 1 end
    f:close()
    f = assert(io.open(L.outdir .. "/ranges.txt", "w"))
    f:write("pc,mn,mode,base,expr,danger,hits,lo,hi,exact\n")
    local pcs = {}
    for pc in pairs(C.ranges) do pcs[#pcs + 1] = pc end
    table.sort(pcs)
    for _, pc in ipairs(pcs) do
      local r = C.ranges[pc]
      f:write(string.format("%04X,%s,%s,%X,%s,%X,%d,%s,%s,%s\n", pc, r.mn, r.mode, r.base, r.expr:gsub(",", ";"),
        r.danger, r.hits, r.lo and string.format("%X", r.lo) or "", r.hi and string.format("%X", r.hi) or "", r.exact_seen or ""))
    end
    f:close()
    f = assert(io.open(L.outdir .. "/states.txt", "w"))
    f:write(string.format("covered=%d of %d\n", n, C.ncode))
    local ks = {}
    for k in pairs(C.states) do ks[#ks + 1] = k end
    table.sort(ks)
    for _, k in ipairs(ks) do f:write(string.format("%s=%d\n", k, C.states[k])) end
    local rs = {}
    for k in pairs(C.nmi_ret) do rs[#rs + 1] = k end
    table.sort(rs)
    for _, k in ipairs(rs) do f:write(string.format("nmi_start_ret %04X=%d\n", k, C.nmi_ret[k])) end
    f:close()
  end
end
