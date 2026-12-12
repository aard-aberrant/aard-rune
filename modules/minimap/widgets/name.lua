-- The room's name (require("modules.minimap.widgets.name")): as many lines
-- as the game sent, cut to the width.
local widget = require("client.ui.widget")
require("client.ui.templates.text")
local P = require("modules.minimap.process")

return widget.text { w = "*", source = { "map.block", "map.word" }, process = P.name }
