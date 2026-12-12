-- WLK (require("modules.arrows.widgets.wlk")): the arrow keys walk; 3
-- columns, blank when off, so it never moves.
local widget = require("client.ui.widget")
local theme = require("client.ui.theme")
local paint = require("client.ui.screen").paint

return widget.widget { source = "walk.on",
  format = function(on) return on and paint(theme.walk.on, "WLK") or "   " end }
