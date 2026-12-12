-- The map as sent (require("modules.minimap.widgets.map")): your # becomes
-- a dot (theme.map.me), other players' * a square (theme.map.player), down
-- and up exits (< and >) arrows.
local widget = require("client.ui.widget")
local P, F = require("modules.minimap.process"), require("modules.minimap.format")

return widget.widget { w = "*", source = { "map.block", "map.word" }, process = P.map, format = F.map }
