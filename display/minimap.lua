-- The minimap pane (modules/minimap/widgets/):
--   zone | vnum, in yellow
--   the room name, always one row: a long one cut to end in an ellipsis
--   the room's note (rmsg), in cyan, always 2 rows (blank ones for a
--     short note or none), so neither the name nor the note shifts the map
--   the map as sent, moved so your dot is on its area's middle row (row
--     11 of the 22: 7 map rows above, 8 below; modules/minimap/init.lua's
--     MAP_ABOVE and MAP_BELOW follow this layout)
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
