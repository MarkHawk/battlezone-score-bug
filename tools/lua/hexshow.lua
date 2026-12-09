-- hexshow.lua (bzone/bzonea): how does a hex nibble in HITS+1 render? RAM POKED.
-- Natural play (lua/nmi.lua with BZ_LONGPLAY=1, inputs only) until 3 s into the first game,
-- then HITS+1 ($B9) is set to BZ_HEX_V (hex) once, logged to pokes.csv and run.txt.
-- 1 s later the screen is saved as snap/ingame.png (the in-game score); 2 s after the poke the
-- bot stops (nmi.lua's finish), the game runs out, BZ_INITIALS go into the table and nmi.lua
-- saves snap/final_table.png. HITS+1 is also saved to hexshow.csv each second until game over.
local NMI = dofile(os.getenv("BZ_HOME") .. "/lua/nmi.lua")
local M = dofile(os.getenv("BZ_HOME") .. "/lua/bzlib.lua")
local V = tonumber(os.getenv("BZ_HEX_V") or "A0", 16)
local t_game, t_poke, shot, last = nil, nil, false, 0
M.log("hexshow.csv", "time,hits,hits1,atract")
M.on_frame(function()
  local now = M.t()
  local game = (M.rd(M.RAM.ATRACT) & 0x80) ~= 0
  if not t_poke then
    if not game then t_game = nil; return end
    t_game = t_game or now
    if now - t_game >= 3 then
      M.wr(0xB9, V); t_poke = now
      M.log("pokes.csv", string.format("%.4f,hexshow,HITS+1=%02X,HITS=%02X", now, V, M.rd(0xB8)))
      M.log("run.txt", string.format("RAM POKED: HITS+1 ($B9) set to %02X at %.2f s", V, now))
      NMI.finish_at(now + 2)
    end
    return
  end
  if not shot and now - t_poke >= 1 then M.screen:snapshot("ingame.png"); shot = true end
  if now - last >= 1 then
    last = now
    M.log("hexshow.csv", string.format("%.2f,%02X,%02X,%02X", now, M.rd(0xB8), M.rd(0xB9), M.rd(M.RAM.ATRACT)))
  end
end)
