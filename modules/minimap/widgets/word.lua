-- RUNNING / FIGHTING / DARKNESS (require("modules.minimap.widgets.word")),
-- in place of the map, centered.
local widget = require("client.ui.widget")
local F = require("modules.minimap.format")

return widget.widget { w = "*", source = "map.word", format = F.word }
