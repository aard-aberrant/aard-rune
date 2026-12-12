-- MN (require("modules.core.game.widgets.mn")): mana as a percent to one place, with
-- its own label - red under 20, yellow under 60 (the label too), green;
-- "MN --", dim, until the maximum is known. 8 columns.
local widget = require("client.ui.widget")
require("client.ui.templates.tenths")
local theme = require("client.ui.theme")
local F, P = require("client.ui.format"), require("client.ui.process")
local screen = require("client.ui.screen")

local function low(v) return v < F.HEALTH[2] end

return widget.tenths { source = "mana", process = P.pct, label = "MN ", w = 5,
  color = F.rule(F.HEALTH, F.HEALTH_COLORS), whole = low,
  missing = screen.pad(screen.paint(theme.unavailable, "MN --"), 8) }
