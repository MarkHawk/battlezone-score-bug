-- longsession.lua: run-3 job 0, Rotberg's "left on a long time" case. ONE MAME process for
-- the whole run, never restarted. INPUTS ONLY: nmi.lua in longplay mode (bot games played to
-- game over, initials entered with letter changes that wrap) alternating with long attract
-- periods (BZ_ATTRACT_MIN..BZ_ATTRACT_MAX seconds, set by soak3.sh to 30-90 minutes).
--   wraps.csv   HITS bytes and game state at the wraps of the RAM counters listed in
--               BZ_WRAP_ADDRS (hex, comma separated; from the counter census). Wraps more
--               than 10 s apart are all logged; faster counters are logged only when HITS
--               changed since that counter's last logged wrap (all are counted).
--   flags       any non-BCD digit in HITS/HITS+1 ($B8/$B9) or in a high-score table score
--               ($0300-$031D), checked once a second: flags.csv, plus a save state
--               (sta/<set>/flagN.sta) and a snapshot for the kit. The session carries on.
local NMI = dofile(os.getenv("BZ_HOME") .. "/lua/nmi.lua")
local M = dofile(os.getenv("BZ_HOME") .. "/lua/bzlib.lua")
local R = M.RAM

local function bcd(b) return (b >> 4) <= 9 and (b & 15) <= 9 end
local function hits() return string.format("%02X %02X %02X %02X", M.rd(0xB8), M.rd(0xB9), M.rd(0xBA), M.rd(0xBB)) end
local function st()
  if (M.rd(R.ATRACT) & 0x80) ~= 0 then return "game" end
  if (M.rd(R.GOVER) & 0x80) ~= 0 then return "initials" end
  return "attract"
end

M.log("wraps.csv", "time,addr,dir,hits,state")
M.log("run.txt", "longsession: wrap addrs " .. (os.getenv("BZ_WRAP_ADDRS") or "none") .. " INPUTS ONLY")
M.wrap_taps = {}
local last_t, last_h = {}, {}
for a in (os.getenv("BZ_WRAP_ADDRS") or ""):gmatch("[%x]+") do
  local addr = tonumber(a, 16)
  local prev = M.rd(addr)
  M.wrap_taps[#M.wrap_taps + 1] = M.mem:install_write_tap(addr, addr, "wrap" .. a, function(o, d)
    local dir = nil
    if prev == 0xFF and d == 0x00 then dir = "up" elseif prev == 0x00 and d == 0xFF then dir = "down" end
    prev = d
    if dir then
      M.count("wrap_" .. a)
      local t, h = M.t(), hits()
      if t - (last_t[o] or -1e9) > 10 or h ~= last_h[o] then
        M.log("wraps.csv", string.format("%.4f,%04X,%s,%s,%s", t, o, dir, h, st()))
        last_h[o] = h
      end
      last_t[o] = t
    end
    return d
  end)
end

-- wrap counts go to their own file (this bzlib copy's counters are not in summary.txt)
local function write_wraps()
  local f = io.open(M.outdir .. "/wrap_counts.txt", "w")
  if not f then return end
  f:write(string.format("emu_seconds=%.1f\n", M.t()))
  local keys = {}
  for k in pairs(M.counters) do if k:match("^wrap_") then keys[#keys + 1] = k end end
  table.sort(keys)
  for _, k in ipairs(keys) do f:write(string.format("%s=%d\n", k, M.counters[k])) end
  f:close()
end
M.on_stop(write_wraps)
-- BZ_WALL_END (Unix time): stop cleanly then, so the final summary is written
local wall_end = tonumber(os.getenv("BZ_WALL_END") or "")
local nflag, seen, n = 0, {}, 0
M.on_frame(function()
  n = n + 1
  if n % 24000 == 0 then write_wraps() end      -- about every 10 emulated minutes
  if wall_end and n % 400 == 0 and os.time() >= wall_end then
    M.log("run.txt", "wall-clock end reached: stopping"); M.machine:exit()
  end
  if n % 40 ~= 0 then return end
  local bad = {}
  for _, a in ipairs({ 0xB8, 0xB9 }) do
    if not bcd(M.rd(a)) then bad[#bad + 1] = string.format("HITS $%02X=%02X", a, M.rd(a)) end
  end
  for a = 0x300, 0x31D do
    if not bcd(M.rd(a)) then bad[#bad + 1] = string.format("table $%04X=%02X", a, M.rd(a)) end
  end
  if #bad == 0 then return end
  local key = table.concat(bad, " ")
  if seen[key] then return end
  seen[key] = true
  nflag = nflag + 1
  M.flag(key:find("HITS") and "nonbcd_hits" or "nonbcd_table", key .. " state=" .. st() .. " hits=" .. hits())
  M.screen:snapshot(string.format("flag%d.png", nflag))
  pcall(function() M.machine:save("flag" .. nflag) end)
end)
