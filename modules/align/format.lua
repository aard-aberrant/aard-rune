-- Align formatters (require("modules.align.format")): ALN with the lock.
--   M.aln(v)   v packed by display.lua (alignment * 2, + 1 locked): "ALN ", a
--              2-column lock slot (🔒, or blank while unlocked), then the
--              number colored as the layout's (modules/core/game/format.lua)
local FG = require("modules.core.game.format")
local floor = math.floor

local M = {}

function M.aln(v)
  if v == nil then return nil end
  return "ALN " .. (v % 2 == 1 and "🔒" or "  ") .. FG.aln_num(floor(v / 2))
end

return M
