-- AC (require("modules.autocast.widgets.ac")): autocast on (green) or off
-- (dim), and what it casts - AC1 the primary attack, AC2 the secondary, AC*
-- a command of your own; 3 columns.
local widget = require("client.ui.widget")
local PA, FA = require("modules.autocast.process"), require("modules.autocast.format")

return widget.widget { source = { "ac.on", "ac.attack" }, process = PA.light, format = FA.light, w = 3 }
