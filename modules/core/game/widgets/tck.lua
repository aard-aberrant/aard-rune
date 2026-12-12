-- TCK (require("modules.core.game.widgets.tck")): "TCK 12", seconds to the next
-- tick in 2 columns, red under 10; "--" until the first tick.
local widget = require("client.ui.widget")
require("client.ui.templates.countdown")
local theme = require("client.ui.theme")
local F = require("client.ui.format")
local paint = require("client.ui.screen").paint

return widget.countdown { source = "tick", label = "TCK ", w = 2,
  color = F.rule({ 10 }, { "danger", "value" }),
  missing = "TCK " .. paint(theme.unavailable, "--") }
