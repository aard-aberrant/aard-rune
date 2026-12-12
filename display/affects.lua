-- The affects pane (modules/affects/widgets/), each section's blank line
-- above it a gap that shows only with the section:
--   the tracked affects (private/playerdata/affects.lua) and recoveries,
--     a line each
--   sk: N  sp: good/bad - everything that's up; a blank line
--   the expiry histogram: good spells and skills running out within 30s,
--     1m, 2m, 5m, 10m
--   the next three of them to run out, by name, colored by how soon
--   Shaman: the totem - type, minutes left, area; Create Totem's recovery
--   recoveries with a line of their own (Priest: smite)
require("display.screen")
local p = require("client.ui.screen").containers.affects
local function w(name) return require("modules.affects.widgets." .. name) end

p:add(w "rows")
p:newline(); p:add(w "counts", { after = "\n" })
p:newline(); p:add(w "histogram")
p:add(w "timers", { before = "\n" })
p:newline(); p:add(w "totem", { before = "\n" })
p:add(w "cooldowns", { before = "\n" })
