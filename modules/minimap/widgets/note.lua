-- The room's note (require("modules.minimap.widgets.note")): rmsg,
-- modules/map's map.note, in cyan, at most 2 lines, always 2 rows (blank
-- ones for a short note or none).
local widget = require("client.ui.widget")
local P, F = require("modules.minimap.process"), require("modules.minimap.format")

return widget.widget { w = "*", source = { "map.note", "map.word", "map.block" }, process = P.note, format = F.note }
