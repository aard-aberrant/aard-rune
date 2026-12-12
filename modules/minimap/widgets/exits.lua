-- The [ Exits: ... ] line (require("modules.minimap.widgets.exits")).
local widget = require("client.ui.widget")
require("client.ui.templates.text")
local P = require("modules.minimap.process")

return widget.text { w = "*", source = { "map.block", "map.word" }, process = P.exits }
