-- exp_shadow.lua (bzonec only): test the NMI's HITS+1 shadow check at $4F19-$4F30.
-- Each NMI: X = $0372; if HITS+1 - $0383,X (binary) is not 0 or 1, HITS+1 := $0383,X,
-- else $0383,X := HITS+1. A BCD carry $09 -> $10 is binary +7, so the check should undo it.
-- RAM POKED: once in play, the score is parked at 999,000 (HITS=$99, HITS+1=$09) and both
-- shadow bytes ($0383, $038A) are set to $09. Then the aimed bot plays on; every HITS+1
-- write is logged with its PC (hits_writes.csv) and the result goes to shadow.txt.
-- Env: BZ_SHADOW_PARK=0 skips the poke (control run).
local L = dofile(os.getenv("BZ_HOME") .. "/lua/bzlib.lua")
local R = L.RAM
math.randomseed(tonumber(os.getenv("BZ_SEED") or "1"))
L.apply_dips()
L.install_hits_watch()
L.install_frame_counter()
local park = os.getenv("BZ_SHADOW_PARK") ~= "1" and os.getenv("BZ_SHADOW_PARK") ~= "0"
local parked, t_park = false, nil
local hold = 0
local function out(s) L.log("shadow.txt", L.now() .. " " .. s) end

L.frame_cbs[#L.frame_cbs + 1] = function()
  local game = (L.rd(R.ATRACT) & 0x80) ~= 0
  if game and park and not parked and L.t() > 20 then
    L.wr(0xB8, 0x99); L.wr(0xB9, 0x09); L.wr(0x383, 0x09); L.wr(0x38A, 0x09)
    parked, t_park = true, L.t()
    out(string.format("parked HITS=%02X%02X shadow=%02X/%02X player=%02X", L.rd(0xB9), L.rd(0xB8), L.rd(0x383), L.rd(0x38A), L.rd(0x372)))
  end
  if L.gframe % 200 == 0 then
    out(string.format("HITS+1=%02X HITS=%02X shadow0383=%02X shadow038A=%02X player(0372)=%02X game=%s",
      L.rd(0xB9), L.rd(0xB8), L.rd(0x383), L.rd(0x38A), L.rd(0x372), tostring(game)))
  end
end

local fire_phase = 0
L.on_frame(function()
  L.release_all()
  local attract = (L.rd(R.ATRACT) & 0x80) == 0
  if attract then
    hold = (hold + 1) % 12
    if L.rd(R.CRDT) == 0 then L.set("coin", hold < 4) else L.set("start", hold < 4) end
    return
  end
  fire_phase = fire_phase + 1
  L.set("fire", (fire_phase % 4) < 2)
  local px, py = L.rd16(R.TPOSX), L.rd16(R.TPOSY)
  local tx, ty = L.rd16(R.TPOSX + 2), L.rd16(R.TPOSY + 2)
  local dx, dy = L.s16((tx - px) & 0xFFFF), L.s16((ty - py) & 0xFFFF)
  local want = math.floor(math.atan(dy, dx) * 128 / math.pi + 0.5) & 0xFF
  local diff = ((want - L.rd(R.TANGLE) + 128) & 0xFF) - 128
  if diff < -2 then L.set("lup", true); L.set("rdn", true)
  elseif diff > 2 then L.set("ldn", true); L.set("rup", true) end
end)
L.on_stop(function() L.write_summary() end)
