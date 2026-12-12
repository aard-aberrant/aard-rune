-- HP (require("modules.core.game.widgets.hp")): hp as a percent to one place, with
-- its own label - red under 20, yellow under 60 (the label too), green;
-- "HP --", dim, until the maximum is known. 8 columns.
local widget = require("client.ui.widget")
require("client.ui.templates.tenths")
local theme = require("client.ui.theme")
local F, P = require("client.ui.format"), require("client.ui.process")
local screen = require("client.ui.screen")

local function low(v) return v < F.HEALTH[2] end

return widget.tenths { source = "hp", process = P.pct, label = "HP ", w = 5,
  color = F.rule(F.HEALTH, F.HEALTH_COLORS), whole = low,
  missing = screen.pad(screen.paint(theme.unavailable, "HP --"), 8) }
