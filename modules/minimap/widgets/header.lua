-- The minimap's header (require("modules.minimap.widgets.header")): zone |
-- vnum, in yellow.
local widget = require("client.ui.widget")
local P, F = require("modules.minimap.process"), require("modules.minimap.format")

return widget.widget { source = { "room.zone", "room.num", "map.word", "map.block" }, process = P.header, format = F.header }
