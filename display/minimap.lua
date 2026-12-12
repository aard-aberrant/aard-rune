-- The minimap pane (modules/minimap/widgets/):
--   zone | vnum, in yellow
--   the room name (as many lines as the game sent)
--   the room's note (rmsg), in cyan, at most 2 lines
--   the map as sent
--   the [ Exits: ... ] line, on the row above the pane's bottom one
-- or, in place of all but the header, RUNNING / FIGHTING / DARKNESS in the
-- middle of the pane. Every line is cut at the pane's width.
local layout = require("display.screen")
local p = require("client.ui.screen").containers.minimap
local function w(name) return require("modules.minimap.widgets." .. name) end

p:add(w "header")
p:newline(); p:add(w "name")
p:newline(); p:add(w "note")
p:newline(); p:add(w "map")
p:add(w "exits", { y = -2 })                                -- (the map above cut to fit)
p:add(w "word", { y = math.floor(layout.MINIMAP_H / 2) })
