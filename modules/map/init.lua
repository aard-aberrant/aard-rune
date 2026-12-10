-- The map (require("modules.map")): the room map, its labels, the commands
-- that change it, and map plan - one module, in parts:
--   store.lua   the rooms and exits (private/moduledata/map/aard.map), kept from
--               GMCP as you walk; saving; map.note for the minimap pane
--   labels.lua  room labels (private/moduledata/map/labels.lua), map labels
--   edit.lua    map info / edit / exit / link / renames, me
--   plan.lua    map plan: record a way past rooms, then write its exits
-- It returns the map's table (store.lua's): rooms, here, labels, save ...
-- travel, the target modules and area scripts use it.
--
-- map <word> [rest]: the part that registered that word (M.sub) - travel
-- adds route. Anything else is minimap's when it's loaded (a bare map shows
-- the game's map in the main output too), else it goes to the game.

local util = require("client.util")
local M = require("modules.map.store")
require("modules.map.labels")
require("modules.map.edit")
require("modules.map.plan")

M.sub("save", function(rest)
  if rest ~= "" then util.warn("[map] map save"); return end
  M.save_now()
end)

-- What a map the parts don't know does: minimap sets it (M.otherwise)
local otherwise = function(args) rune.send_raw(args ~= "" and ("map " .. args) or "map") end
function M.otherwise(fn) otherwise = fn end

rune.alias.exact("map", function(args)
  args = util.trim(args)
  local sub, rest = args:match("^(%S+)%s*(.-)$")
  local fn = sub and M.subs[sub:lower()]
  if fn then fn(rest) else otherwise(args) end
end)

-- Help (client/help.lua): /help
local help = require("client.help")
help.add("map", "map", "the game's map (in the main output too, with the minimap); map info / edit / exit / link / plan / route / labels / renames / save work on the room map")
help.add("map save", "map save", "save the map now (it saves itself every 60 s and on disconnect)")

return M
