-- The Partroxis maze room of a mob (require("lib.maze")), for the info
-- pane's (MAZE 23) on the quest and campaign views:
--   maze.room(mob, zone)   -- 1-40, or nil: not a maze mob (or not partroxis)
-- data/partroxismaze.lua, read at the first Partroxis mob asked about and
-- kept after. Names matched with case ignored (a cp check's or quest's
-- spelling may differ).
local util = require("lib.util")

local M = {}
local ZONE = "partroxis"
local rooms

function M.room(mob, zone)
  if zone ~= ZONE or not mob then return nil end
  if not rooms then
    rooms = {}
    for n, name in ipairs(util.load_data(rune.config_dir .. "/data/partroxismaze.lua") or {}) do
      rooms[name:lower()] = n
    end
  end
  return rooms[mob:lower()]
end

return M
