-- The room's name (require("modules.minimap.widgets.name")): always one
-- row, a long one cut to end in an ellipsis.
local widget = require("client.ui.widget")
local P, F = require("modules.minimap.process"), require("modules.minimap.format")

return widget.widget { w = "*", source = { "map.block", "map.word" }, process = P.name, format = F.name }
