-- bzlib.lua: shared harness for the Battlezone score-bug hunt (MAME 0.285, set bzonea/bzone).
-- Loaded with dofile() from the run scripts; BZ_OUT names the output directory.
--
-- Addresses come from tools/zpmap.py (BZONE.MAC .BSECT/.ASECT layout, checked against
-- BZONE.MAP globals) and from the bzonea disassembly; see REPORT.md.

local L = {}

-- ROM set (MAME short name), exported by tools/run.sh. bzone (rev 2) and bzonea (rev 1)
-- share every address used here (they differ only at $5340 and $54A8-$553C, high-score
-- display). bzonec is a separate build: code moved, and the zero page from $BB up was
-- reshuffled; its tables come from tools/align.py (bzonea vs bzonec instruction streams,
-- each address checked by hand against the disassembly).
L.SET = os.getenv("BZ_SET") or "bzonea"

L.RAM = {
  TEMP1 = 0x08, CRDT = 0x0E, EXPCNT = 0x0F, SAVE0 = 0x10, COLFLG = 0x12, SAVE1 = 0x13, SNDWRD = 0x15,
  SAVE2 = 0x16, SAVE3 = 0x18, FIRECT = 0x24, DQUE = 0x25, TANGLE = 0x2A, TPOSX = 0x2D, TPOSY = 0x31,
  SYNC = 0x39, INTCT = 0x3A, SHELLX = 0xA8, SHELLY = 0xAC, SINCX = 0xB0, SINCY = 0xB4,
  HITS = 0xB8, RGOAL = 0xBC, SXPCNT = 0xBD, ACTION = 0xC4, STATE = 0xC5, FRAME = 0xC6, CRACK = 0xC7,
  OBJCOL = 0xC8, R2D3FL = 0xCB, LIVES = 0xCC,
  GOVER = 0xCD, ATRACT = 0xCE, PTURN = 0xD0, TIMOUT = 0xD2, STIMER = 0xD3, SCOLFG = 0xD4,
  SAPOSX = 0xD5, SAPOSY = 0xD7, SAUCER = 0xDE, POINT = 0xEF,
  EXPOSZ = 0x2D8, NOR2D3 = 0x2EC, SUPER = 0x345,
}

-- Code addresses in bzonea/bzone.
L.PC = {
  MAIN = 0x5000, INCFRAME = 0x5026, CALL_COLCHK = 0x519D, CALL_QWIK_MAIN = 0x51B0,
  CALL_QWIK_ROBOT = 0x670D, QWIKCK = 0x5F4E, SHRTCK = 0x5F5B, SHR_18 = 0x5FF6,
  SHR_ADD = 0x6010, SHR_STA_LO = 0x6014, SHR_STA_HI = 0x601B, COLCHK = 0x6045,
  C60 = 0x60BA, SAUCHK = 0x60C2, SAU_HIT = 0x6102, SAU_STA_SCOLFG = 0x6104, SAU_ADD = 0x6124, SAU_STA_LO = 0x612A,
  SAU_STA_HI = 0x6131, NEWLIF = 0x615F, EXINIT = 0x6199, TR7CHK = 0x69B5, SNDON = 0x7985,
  NMI = 0x558F, NMI_START = 0x5643, START_CLR = 0x565F, START_ATRACT = 0x5648, HISCRE_CLR = 0x53D3,
  RAM_ROBOT = 0x675E, PWRON_CLR = 0x7AD6,
  AFTER_SNDON = 0x610B, AFTER_NEWLIF = 0x6023, AFTER_EXINIT = 0x603D,
}

-- PCs allowed to write each HITS byte (anything else is flagged).
L.HITS_WRITERS = {
  [0xB8] = { [0x565F] = "NMI start clear", [0x6014] = "SHRTCK add", [0x612A] = "SAUCHK add", [0x7AD6] = "power-on clear" },
  [0xB9] = { [0x5661] = "NMI start clear", [0x601B] = "SHRTCK carry", [0x6131] = "SAUCHK carry", [0x7AD6] = "power-on clear" },
  [0xBA] = { [0x5665] = "NMI start clear", [0x6014] = "SHRTCK add(robot)", [0x53D3] = "HISCRE clear", [0x675E] = "missile ram", [0x7AD6] = "power-on clear" },
  [0xBB] = { [0x5663] = "NMI start clear", [0x601B] = "SHRTCK carry(robot)", [0x7AD6] = "power-on clear" },
}
-- Writes that are BCD stores right after ADC with D set.
L.BCD_STORES = { [0x6014] = true, [0x612A] = true }

if L.SET == "bzonec" then
  local moved = { RGOAL = 0xBE, SXPCNT = 0xBF, ACTION = 0xC6, STATE = 0xC7, FRAME = 0xC8, CRACK = 0xC9,
                  OBJCOL = 0xCA, R2D3FL = 0xBC, LIVES = 0xBD }
  for k, v in pairs(moved) do L.RAM[k] = v end
  L.PC = {
    MAIN = 0x4800, INCFRAME = 0x4826, CALL_COLCHK = 0x49E1, SHR_18 = 0x5A09,
    SHR_ADD = 0x5A23, SHR_STA_LO = 0x5A27, SHR_STA_HI = 0x5A2E, COLCHK = 0x5A58,
    C60 = 0x5ACD, SAU_HIT = 0x5B15, SAU_STA_SCOLFG = 0x5B17, SAU_ADD = 0x5B37, SAU_STA_LO = 0x5B3D,
    SAU_STA_HI = 0x5B44, NEWLIF = 0x5B72, EXINIT = 0x5BAC,
    NMI = 0x4ED8, NMI_START = 0x5036, START_CLR = 0x5052, START_ATRACT = 0x503B, HISCRE_CLR = 0x4CD8,
    RAM_ROBOT = 0x6171, PWRON_CLR = 0x75E3,
    AFTER_SNDON = 0x5B1E, AFTER_NEWLIF = 0x5A36, AFTER_EXINIT = 0x5A50,
  }
  -- bzonec saves and restores each player's score (two-player alternating): those copies
  -- are legal writers too. Their values are logged like every other HITS write.
  L.HITS_WRITERS = {
    [0xB8] = { [0x5052] = "NMI start clear", [0x5A27] = "SHRTCK add", [0x5B3D] = "SAUCHK add", [0x75E3] = "power-on clear",
               [0x4A95] = "player swap", [0x4AFD] = "player copy", [0x4CC2] = "player restore", [0x4D88] = "player restore 2" },
    [0xB9] = { [0x5054] = "NMI start clear", [0x5A2E] = "SHRTCK carry", [0x5B44] = "SAUCHK carry", [0x75E3] = "power-on clear",
               [0x4A9A] = "player swap", [0x4AFD] = "player copy", [0x4CC7] = "player restore", [0x4D8D] = "player restore 2",
               [0x4F30] = "player table" },
    [0xBA] = { [0x5058] = "NMI start clear", [0x5A27] = "SHRTCK add(robot)", [0x4CD8] = "HISCRE clear", [0x6171] = "missile ram",
               [0x75E3] = "power-on clear", [0x4AFD] = "player copy" },
    [0xBB] = { [0x5056] = "NMI start clear", [0x5A2E] = "SHRTCK carry(robot)", [0x75E3] = "power-on clear", [0x4AFD] = "player copy" },
  }
  L.BCD_STORES = { [0x5A27] = true, [0x5B3D] = true }
end

L.machine = manager.machine
L.cpu = L.machine.devices[":maincpu"]
L.mem = L.cpu.spaces["program"]
L.screen = L.machine.screens[":screen"]

function L.rd(a) return L.mem:read_u8(a) end
-- Lua-side pokes set L.poking so the write taps can tell them from game writes.
function L.wr(a, v)
  L.poking = true
  local wp = (a == 0xB9) and L.b9_wp
  if wp then L.dbg:wpdisable(wp) end
  L.mem:write_u8(a, v & 0xFF)
  if wp then L.dbg:wpenable(wp) end
  L.poking = false
end
function L.wr16(a, v) L.wr(a, v & 0xFF); L.wr(a + 1, (v >> 8) & 0xFF) end
function L.rd16(a) return L.mem:read_u8(a) | (L.mem:read_u8(a + 1) << 8) end
function L.s16(v) if v >= 0x8000 then return v - 0x10000 end return v end

-- BCD helpers. Returns integer thousands; invalid nibbles are kept as hex weight so they show up.
function L.bcd_byte(b) return ((b >> 4) * 10) + (b & 0xF) end
function L.bad_nibble(b) return (b & 0xF) > 9 or (b >> 4) > 9 end
function L.score() return L.bcd_byte(L.rd(0xB9)) * 100 + L.bcd_byte(L.rd(0xB8)) end
function L.robot_kills() return L.bcd_byte(L.rd(0xBB)) * 100 + L.bcd_byte(L.rd(0xBA)) end

function L.regs()
  local s = L.cpu.state
  return s["CURPC"].value, s["A"].value, s["X"].value, s["Y"].value, s["P"].value, s["SP"].value
end

---------------------------------------------------------------------------
-- Logging
---------------------------------------------------------------------------
L.outdir = os.getenv("BZ_OUT") or "out/run"
os.execute("mkdir -p '" .. L.outdir .. "'")
local files = {}
function L.log(name, line)
  local f = files[name]
  if not f then
    f = assert(io.open(L.outdir .. "/" .. name, "a"))
    files[name] = f
  end
  f:write(line, "\n")
  f:flush()
end

L.counters = setmetatable({}, { __index = function() return 0 end })
function L.count(k, n) L.counters[k] = L.counters[k] + (n or 1) end

L.gframe = 0      -- main-loop passes (INC FRAME at $5026)
L.colpass = 0     -- COLCHK pass within the frame (1..4), from writes to SAVE3? tracked via debugger bp
function L.now()
  return string.format("%d,%d,%.4f", L.gframe, L.screen:frame_number(), L.machine.time:as_double())
end

---------------------------------------------------------------------------
-- HITS watchpoint (write tap): logs every write and flags anomalies.
---------------------------------------------------------------------------
L.flags = 0
L.on_flag = nil   -- optional callback(kind, info)
local shadow = {}
local baseline = nil  -- score (thousands) before the current add sequence

-- Two classes (run 2 onwards):
--   stop flags (flags.csv, the controllers act on these): a HITS+1 value that no legal award
--     or restore explains: an unknown writer of HITS+1, a bad BCD nibble in HITS+1, a score
--     change that is not a legal award, a HITS+1 write outside the score adds, HITS+1 non-zero
--     at the start of a game, and the debugger's HITS+1 watchpoint (B9W_unknown_pc).
--   notes (notes.csv, counted, never stop a run): everything else, e.g. odd X with no
--     HITS+1 effect, decimal flag clear, anomalies in the other HITS bytes, and bzonec's
--     shadow restore (legal at every HITS+1 carry from x9 to (x+1)0, and in gaps mode).
local STOP = { score_jump = true, hitsplus1_outside_add = true, hitsplus1_nonzero_at_start = true,
               B9W_unknown_pc = true, nonbcd_hits = true, nonbcd_table = true }
local STOP_IF_B9 = { unknown_writer = true, bad_nibble = true }
L.notes = 0
local function flag(kind, info, addr)
  if STOP[kind] or (STOP_IF_B9[kind] and addr == 0xB9) then
    L.flags = L.flags + 1
    L.count("flag_" .. kind)
    L.log("flags.csv", L.now() .. "," .. kind .. "," .. info)
    if L.on_flag then L.on_flag(kind, info) end
  else
    L.notes = L.notes + 1
    L.count("note_" .. kind)
    L.log("notes.csv", L.now() .. "," .. kind .. "," .. info)
  end
end
L.flag = flag

function L.install_hits_watch()
  local P = L.PC
  for a = 0xB8, 0xBB do shadow[a] = L.rd(a) end
  L.log("hits_writes.csv", "gframe,sframe,time,addr,old,new,pc,a,x,y,p,d,score_after,robot_after,writer")
  L.hits_tap = L.mem:install_write_tap(0xB8, 0xBB, "hits", function(off, data, mask)
    if L.poking then shadow[off] = data; baseline = nil; return data end  -- our own Lua pokes
    local pc, a, x, y, p = L.regs()
    local old = shadow[off]
    shadow[off] = data
    local d = (p & 0x08) ~= 0 and 1 or 0
    local known = L.HITS_WRITERS[off] and L.HITS_WRITERS[off][pc]
    local sc = L.bcd_byte(shadow[0xB9]) * 100 + L.bcd_byte(shadow[0xB8])
    local rk = L.bcd_byte(shadow[0xBB]) * 100 + L.bcd_byte(shadow[0xBA])
    L.count("hits_write")
    if not (known and L.hits_log_unknown_only) then L.log("hits_writes.csv", string.format("%s,%02X,%02X,%02X,%04X,%02X,%02X,%02X,%02X,%d,%d,%d,%s",
      L.now(), off, old, data, pc, a, x, y, p, d, sc, rk, known or "UNKNOWN")) end
    local ctx = string.format("addr=%02X old=%02X new=%02X pc=%04X a=%02X x=%02X y=%02X p=%02X", off, old, data, pc, a, x, y, p)
    if not known then flag("unknown_writer", ctx, off) end
    if L.bad_nibble(data) then flag("bad_nibble", ctx, off) end
    if L.BCD_STORES[pc] and d == 0 then flag("bcd_add_D_clear", ctx) end
    -- bzonec: the NMI's shadow check ($4F19-$4F30) restores HITS+1 when it moved by other
    -- than 0 or +1 (binary). In play below 1,000,000 that should never change the value.
    if L.SET == "bzonec" and pc == 0x4F30 and data ~= old then flag("bzonec_shadow_restore", ctx) end
    if (pc == P.SHR_STA_LO or pc == P.SHR_STA_HI) and x ~= 0 and x ~= 2 then flag("odd_X_in_SHRTCK", ctx) end
    if pc == P.SAU_STA_LO or pc == P.SAU_STA_HI then
      if x ~= 0 then flag("SAUCHK_X_nonzero", ctx) end
    end
    -- run 3: every 100,000 crossing (HITS+1 changed by a score add), kept for all chunks;
    -- parked = the game's score was poked (gaps), natural otherwise
    if off == 0xB9 and (pc == P.SHR_STA_HI or pc == P.SAU_STA_HI) and data ~= old then
      L.count("crossing")
      L.log("crossings.csv", string.format("%s,%s,%02X,%02X,%02X,%02X,%04X,%s", L.now(), L.SET, old, data, shadow[0xB8],
        shadow[0xBB], pc, L.parked_game and "parked" or "natural"))
    end
    -- score delta per add sequence (player bytes only)
    if off == 0xB8 and (pc == P.SHR_STA_LO or pc == P.SAU_STA_LO) then
      baseline = L.bcd_byte(old) + L.bcd_byte(shadow[0xB9]) * 100
    elseif off == 0xB9 and (pc == P.SHR_STA_HI or pc == P.SAU_STA_HI) and baseline then
      local delta = sc - baseline
      L.count("score_event")
      -- legal player awards: tank 1, missile 2, super tank 3, saucer 5 (thousands)
      local legal = (pc == P.SHR_STA_HI and (delta == 1 or delta == 2 or delta == 3)) or (pc == P.SAU_STA_HI and delta == 5)
      if not legal and not (delta < 0 and baseline >= 9995) then
        flag("score_jump", ctx .. string.format(" delta=%d", delta))
      end
      -- "wrap": a legal award that carried 9999k -> 0 (delta < 0, exempted from score_jump above)
      if L.on_score then L.on_score(pc == P.SAU_STA_HI and "saucer" or delta < 0 and "wrap" or ({ "tank", "missile", "super" })[delta] or "odd", delta) end
      if L.on_score_cover then L.on_score_cover("player") end
      baseline = nil
    elseif off == 0xB9 and not (L.HITS_WRITERS[0xB9][pc] and pc ~= P.SHR_STA_HI and pc ~= P.SAU_STA_HI) then
      flag("hitsplus1_outside_add", ctx)
    elseif off == 0xBB and pc == P.SHR_STA_HI then
      if L.on_score then L.on_score("robot", 1) end
    end
    return data
  end)
end

-- After a save-state load (startrace rewinds): take the watch's copy of HITS from RAM again
-- and forget any add in progress, so the rewound timeline is judged on its own.
function L.hits_resync()
  for a = 0xB8, 0xBB do shadow[a] = L.rd(a) end
  baseline = nil
end

---------------------------------------------------------------------------
-- Watch the scratch/array overlap bytes: EXPCNT+2/SAVE0+1, COLFLG+2/SAVE1+1,
-- SNDWRD+2/SAVE2+1, FIRECT+2/DQUE+1. Histogram of writer PCs.
---------------------------------------------------------------------------
L.overlap_pcs = {}
function L.install_overlap_watch()
  local names = { [0x11] = "EXPCNT+2/SAVE0+1", [0x14] = "COLFLG+2/SAVE1+1", [0x17] = "SNDWRD+2/SAVE2+1", [0x26] = "FIRECT+2/DQUE+1" }
  L.overlap_taps = {}
  for addr, nm in pairs(names) do
    L.overlap_taps[#L.overlap_taps + 1] = L.mem:install_write_tap(addr, addr, "ovl" .. addr, function(off, data, mask)
      local pc, a, x, y = L.regs()
      local k = string.format("%02X %s pc=%04X x=%02X y=%02X", off, nm, pc, x, y)
      L.overlap_pcs[k] = (L.overlap_pcs[k] or 0) + 1
      return data
    end)
  end
end

---------------------------------------------------------------------------
-- Frame counter: count INC FRAME by watching writes to FRAME from $5026.
---------------------------------------------------------------------------
L.frame_cbs = {}
function L.install_frame_counter()
  L.frame_tap = L.mem:install_write_tap(L.RAM.FRAME, L.RAM.FRAME, "frame", function(off, data, mask)
    if L.cpu.state["CURPC"].value == L.PC.INCFRAME then
      L.gframe = L.gframe + 1
      for _, cb in ipairs(L.frame_cbs) do
        local ok, err = pcall(cb)
        if not ok then L.count("lua_error"); L.log("errors.txt", L.now() .. " " .. tostring(err)) end
      end
    end
    return data
  end)
end

---------------------------------------------------------------------------
-- Debugger breakpoints with native conditions; output via printf -> consolelog.
-- Each bp prints a tagged line and continues.
---------------------------------------------------------------------------
L.dbg = L.cpu.debug
L.bp_tags = {}
function L.bp(addr, cond, tag, fmt, args)
  if not L.dbg then return end
  local action = string.format('printf "BZ|%s|%s",%s;g', tag, fmt, args)
  local id = L.dbg:bpset(addr, cond or "", action)
  L.bp_tags[id] = tag
  return id
end
local consumed = 0
function L.poll_console(cb)
  local dm = L.machine.debugger
  if not dm then return end
  local log = dm.consolelog
  local n = #log
  local tag, rest, extra = nil, nil, {}
  for i = consumed + 1, n do
    local line = log[i]
    local t, r = line:match("^BZ|([^|]+)|(.*)$")
    if t then
      if tag then cb(tag, rest, extra) end
      tag, rest, extra = t, r, {}
    elseif tag then
      extra[#extra + 1] = line
    end
  end
  if tag then cb(tag, rest, extra) end
  consumed = n
end

-- Legal writers of HITS+1 ($B9): the two score adds, game-start clear, power-on clear.
L.B9_KNOWN = L.HITS_WRITERS[0xB9]

-- Shared handler for all debugger output. Any HITS+1 write from another PC is a flag,
-- logged with registers, the six bytes above the stack pointer and the last 64 instructions.
function L.handle_console()
  L.poll_console(function(tag, rest, extra)
    if L.cover and L.cover.handle(tag, rest) then return end
    L.count("bp_" .. tag)
    if tag == "B9W" then
      local pc = tonumber(rest:match("pc=(%x+)"), 16)
      local who = L.B9_KNOWN[pc]
      L.count("b9_write_" .. (who and string.format("%04X", pc) or "UNKNOWN"))
      if not who then
        flag("B9W_unknown_pc", rest)
        L.log("b9_unknown.txt", "=== " .. L.now() .. " " .. rest)
        for _, l in ipairs(extra) do L.log("b9_unknown.txt", l) end
      end
    elseif tag:match("^ODDX") then
      flag(tag, rest)          -- a note: odd X alone changes no HITS+1 value
    end
  end)
  if L.cover then L.cover.after_console() end
end

function L.install_debug_checks()
  if not L.dbg then return false end
  -- X parity at the indexed BCD add (SHRTCK 18$) and in COLCHK's C.60$ loop tail.
  L.bp(L.PC.SHR_18, "(x & 1) != 0 || x > 2", "ODDX_SHR18", "pc=%04X x=%02X y=%02X", "pc,x,y")
  L.bp(L.PC.C60, "x != 0 && x != 2", "ODDX_C60", "pc=%04X x=%02X y=%02X", "pc,x,y")
  L.bp(L.PC.SHR_ADD, "", "SHR_ADD", "a=%02X x=%02X y=%02X p=%02X hits=%02X%02X r=%02X%02X fct=%02X%02X%02X r2=%02X sc=%02X",
    "a,x,y,p,b@b9,b@b8,b@bb,b@ba,b@24,b@25,b@26,b@cb,b@d4")
  L.bp(L.PC.SAU_HIT, "", "SAU_HIT", "x=%02X y=%02X hits=%02X%02X fct=%02X%02X%02X",
    "x,y,b@b9,b@b8,b@24,b@25,b@26")
  L.bp(L.PC.SAU_ADD, "", "SAU_ADD", "x=%02X p=%02X hits=%02X%02X", "x,p,b@b9,b@b8")
  -- Interrupt sanity: SNDON/NEWLIF/EXINIT return with X intact; checked at the
  -- instruction after each JSR inside the scoring paths.
  L.bp(L.PC.AFTER_SNDON, "x != 0 && x != 2", "ODDX_AFTER_SNDON", "x=%02X", "x")
  L.bp(L.PC.AFTER_NEWLIF, "x != 0 && x != 2", "ODDX_AFTER_NEWLIF", "x=%02X", "x")
  L.bp(L.PC.AFTER_EXINIT, "x != 0 && x != 2", "ODDX_AFTER_EXINIT", "x=%02X", "x")
  -- Main detector: every write to HITS+1 except the two score adds (pc is the writing
  -- instruction). Records registers, value, stack bytes and the last 64 instructions.
  L.b9_wp = L.dbg:wpset(L.mem, "w", 0xB9, 1, string.format("pc != %X && pc != %X", L.PC.SHR_STA_HI, L.PC.SAU_STA_HI),
    'printf "BZ|B9W|pc=%04X a=%02X x=%02X y=%02X p=%02X sp=%03X data=%02X stk=%02X %02X %02X %02X %02X %02X",' ..
    'pc,a,x,y,p,sp,wpdata,b@(sp+1),b@(sp+2),b@(sp+3),b@(sp+4),b@(sp+5),b@(sp+6);history 0,64;g')
  -- BZ_COVER=1: execution coverage, index ranges and game-state counters (lua/cover.lua)
  if os.getenv("BZ_COVER") == "1" then
    dofile(os.getenv("BZ_HOME") .. "/lua/cover.lua")(L)
    L.on_stop(function() L.cover.write() end)
  end
  return true
end

---------------------------------------------------------------------------
-- Inputs
---------------------------------------------------------------------------
local in3 = L.machine.ioport.ports[":IN3"]
local in0 = L.machine.ioport.ports[":IN0"]
L.F = {
  fire = in3.fields["P1 Button 1"], start = in3.fields["1 Player Start"],
  lup = in3.fields["P1 Left Stick/Up"], ldn = in3.fields["P1 Left Stick/Down"],
  rup = in3.fields["P1 Right Stick/Up"], rdn = in3.fields["P1 Right Stick/Down"],
  coin = in0.fields["Coin 1"],
}
function L.set(field, v) L.F[field]:set_value(v and 1 or 0) end
function L.release_all() for k, _ in pairs(L.F) do L.set(k, false) end end

-- DIP: "Missile appears at" lowest setting so missiles come early.
function L.set_dip(port, name, value)
  local f = L.machine.ioport.ports[port].fields[name]
  if f then f.user_value = value end
end

---------------------------------------------------------------------------
-- Sub-frame input injection. MAME applies ioport changes once per video frame; to press
-- Start or a coin at an arbitrary CPU cycle we modify the value the CPU reads instead:
-- ALLPOT ($1828, POKEY pots: Start $20, fire $10, right stick up $02 / down $01, active
-- high) and IN0 ($0800: Coin 1 is bit 0, active low). A window {kind, t0, t1} is active
-- while emulated time is in [t0, t1). Deterministic: windows come from the seeded RNG.
---------------------------------------------------------------------------
L.INJ = { start = { 0x1828, 0x20, false }, fire = { 0x1828, 0x10, false }, inc = { 0x1828, 0x02, false },
          dec = { 0x1828, 0x01, false }, coin = { 0x0800, 0x01, true } }
L.windows = {}
function L.t() return L.machine.time:as_double() end
function L.inject(kind, t0, dur, why)
  L.windows[#L.windows + 1] = { kind = kind, t0 = t0, t1 = t0 + dur }
  L.count("inject_" .. kind)
  if why then L.log("inject.csv", string.format("%s,%s,%.6f,%.6f,%s", L.now(), kind, t0, dur, why)) end
end
function L.pending(kind)
  local t = L.t()
  for _, w in ipairs(L.windows) do if w.kind == kind and w.t1 > t then return true end end
  return false
end
function L.install_injector()
  local function tap(addr)
    return L.mem:install_read_tap(addr, addr, string.format("inj%04X", addr), function(off, data, mask)
      if #L.windows == 0 then return data end
      local t = L.machine.time:as_double()
      for _, w in ipairs(L.windows) do
        local b = L.INJ[w.kind]
        if b[1] == off and t >= w.t0 and t < w.t1 then
          if b[3] then data = data & ~b[2] else data = data | b[2] end
        end
      end
      return data
    end)
  end
  L.inj_taps = { tap(0x1828), tap(0x0800) }
  L.frame_cbs[#L.frame_cbs + 1] = function()   -- drop expired windows
    local t, keep = L.t(), {}
    for _, w in ipairs(L.windows) do if w.t1 > t then keep[#keep + 1] = w end end
    L.windows = keep
  end
end

-- High-score initials entry through the controls (no RAM writes). Call each frame while
-- GOVER bit 7 is set. Codes: $16 'A' .. $48 'Z', $4A blank (from the default table: EDR is
-- $1E $1C $38); right stick up/down steps the letter, fire moves on. Same addresses in
-- bzone, bzonea and bzonec.
L.STINTL, L.LETR = 0x33D, 0x342
function L.letter_code(ch) return 0x16 + 2 * (ch:byte() - 65) end
function L.enter_initials(word)
  local i = L.rd(L.LETR)
  if i > 2 then return end
  local want, cur = L.letter_code(word:sub(i + 1, i + 1)), L.rd(L.STINTL + i)
  local now = L.t()
  if L.pending("inc") or L.pending("dec") or L.pending("fire") then return end
  if cur == want then
    if L.last_fire_letter ~= i or now - (L.last_fire_t or 0) > 0.5 then
      L.inject("fire", now, 0.05); L.last_fire_letter, L.last_fire_t = i, now
    end
  else
    local up = ((want - cur) // 2) % 27
    L.inject(up <= 13 and "inc" or "dec", now, 0.02)
  end
end

-- DIP switches from the environment (labels as MAME shows them); defaults keep run 1's.
function L.pick_dip(fname, want)
  local f = L.machine.ioport.ports[":DSW0"].fields[fname]
  if not f then return false end
  for v, label in pairs(f.settings) do
    if label == want then f.user_value = v; return true end
  end
  return false
end
function L.apply_dips()
  local got = {
    lives = os.getenv("BZ_LIVES") or "3", bonus = (os.getenv("BZ_BONUS") or "15k and 100k"):gsub("_", " "),
    missile = os.getenv("BZ_MISSILE_AT") or "5000",
  }
  local ok1 = L.pick_dip("Lives", got.lives)
  local ok2 = L.pick_dip("Bonus Life", got.bonus)
  local ok3 = L.pick_dip("Missile appears at", got.missile)
  L.log("run.txt", string.format("set=%s lives=%s(%s) bonus=%s(%s) missile=%s(%s)", L.SET, got.lives, tostring(ok1),
    got.bonus, tostring(ok2), got.missile, tostring(ok3)))
end

-- Detector: HITS+1 must be zero on the first main-loop frame of a new game.
function L.install_start_check()
  local pending = false
  L.start_tap = L.mem:install_write_tap(L.RAM.ATRACT, L.RAM.ATRACT, "startchk", function(o, d)
    if (d & 0x80) ~= 0 and (L.rd(L.RAM.ATRACT) & 0x80) == 0 then pending = true end
    return d
  end)
  L.frame_cbs[#L.frame_cbs + 1] = function()
    if not pending then return end
    pending = false
    L.count("new_game_checked")
    local b = { L.rd(0xB8), L.rd(0xB9), L.rd(0xBA), L.rd(0xBB) }
    if b[2] ~= 0 then
      flag("hitsplus1_nonzero_at_start", string.format("hits=%02X %02X %02X %02X", b[1], b[2], b[3], b[4]))
    elseif b[1] ~= 0 or b[3] ~= 0 or b[4] ~= 0 then
      L.count("other_hits_nonzero_at_start")
      L.log("start_nonzero.txt", L.now() .. string.format(" hits=%02X %02X %02X %02X", b[1], b[2], b[3], b[4]))
    end
  end
end

-- Replay-kit video: BZ_RECORD=path.avi starts recording at BZ_RECORD_FROM emulated seconds;
-- BZ_OVERLAY=1 draws HITS bytes, score and state on screen each frame.
-- BZ_RECORD_MAX caps the recording (emulated seconds, default 600). MNG only: MAME's AVI is
-- uncompressed (about 3 GB per emulated minute here). BZ_SNAP_FROM/BZ_SNAP_TO save a PNG of
-- every screen frame in that window to OUTDIR/snap/fNNNNNN.png and log HITS for captions.
function L.install_recorder()
  local path, from = os.getenv("BZ_RECORD"), tonumber(os.getenv("BZ_RECORD_FROM") or "0")
  local maxlen = tonumber(os.getenv("BZ_RECORD_MAX") or "600")
  local s0, s1 = tonumber(os.getenv("BZ_SNAP_FROM") or ""), tonumber(os.getenv("BZ_SNAP_TO") or "")
  local overlay = os.getenv("BZ_OVERLAY") == "1"
  local started, stopped = false, false
  L.on_frame(function()
    local t = L.t()
    if path and not started and t >= from then
      L.machine.video:begin_recording(path, "mng"); started = true
    end
    if started and not stopped and t >= from + maxlen then L.machine.video:end_recording(); stopped = true end
    if s0 and t >= s0 and t <= s1 then
      local n = L.screen:frame_number()
      L.screen:snapshot(string.format("f%06d.png", n))
      L.log("snaps.csv", string.format("%d,%.4f,%02X,%02X,%02X,%02X,%d,%02X,%02X,%d", n, t, L.rd(0xB8), L.rd(0xB9),
        L.rd(0xBA), L.rd(0xBB), L.score(), L.rd(L.RAM.ATRACT), L.rd(L.RAM.GOVER), L.rd(L.RAM.LIVES)))
    end
    if overlay then
      local h = string.format("HITS %02X %02X %02X %02X  score %d,000  atract %02X gover %02X lives %d  g%d t%.2f",
        L.rd(0xB8), L.rd(0xB9), L.rd(0xBA), L.rd(0xBB), L.score(), L.rd(L.RAM.ATRACT), L.rd(L.RAM.GOVER),
        L.rd(L.RAM.LIVES), L.gframe, L.t())
      L.screen:draw_text(0, 0, h, 0xffffff00, 0xc0000000)
    end
  end)
  L.on_stop(function() if started and not stopped then L.machine.video:end_recording() end end)
end

---------------------------------------------------------------------------
-- Frame-done notifier helper (keeps the subscription alive).
---------------------------------------------------------------------------
L.subs = {}
function L.on_frame(cb)
  if emu.add_machine_frame_notifier then
    L.subs[#L.subs + 1] = emu.add_machine_frame_notifier(cb)
  else
    emu.register_frame_done(cb)
  end
end
function L.on_stop(cb)
  if emu.add_machine_stop_notifier then
    L.subs[#L.subs + 1] = emu.add_machine_stop_notifier(cb)
  else
    emu.register_stop(cb)
  end
end

function L.write_summary(extra)
  local f = assert(io.open(L.outdir .. "/summary.txt", "w"))
  f:write(string.format("game_frames=%d screen_frames=%d emu_seconds=%.1f flags=%d\n",
    L.gframe, L.screen:frame_number(), L.machine.time:as_double(), L.flags))
  local keys = {}
  for k, _ in pairs(L.counters) do keys[#keys + 1] = k end
  table.sort(keys)
  for _, k in ipairs(keys) do f:write(string.format("%s=%d\n", k, L.counters[k])) end
  local ok = {}
  for k, _ in pairs(L.overlap_pcs) do ok[#ok + 1] = k end
  table.sort(ok)
  for _, k in ipairs(ok) do f:write(string.format("overlap %s count=%d\n", k, L.overlap_pcs[k])) end
  if extra then f:write(extra) end
  f:close()
  if L.cover then L.cover.write() end
end

return L
