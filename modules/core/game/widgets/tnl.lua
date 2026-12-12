-- TNL (require("modules.core.game.widgets.tnl")): experience to the next level,
-- 4 columns, red under 300; "--", dim, until known.
local widget = require("client.ui.widget")
require("client.ui.templates.value")
local theme = require("client.ui.theme")
local F = require("client.ui.format")
local paint = require("client.ui.screen").paint

return widget.value { source = "tnl", label = "TNL ", w = 4, missing = "TNL " .. paint(theme.unavailable, "--  "),
  color = F.rule({ 300 }, { "danger", "value" }) }
