-- PUP (require("modules.pup.widgets.pup")): "23s / 25s (104)" - the last
-- gap, the average (underlined), the count; 15 columns; gray once the
-- session is over; "--" before the first. A container: its state picks
-- the colors inside it.
local widget = require("client.ui.widget")
require("client.ui.templates.value")
local theme = require("client.ui.theme")
local paint = require("client.ui.screen").paint
local PUP = require("modules.pup.format")

local LIVE = { live = "on", ["*"] = "muted" }
return widget.container { label = "PUP ", w = 15, every = 1,
  source = { "pup.live", "pup.last", "pup.avg", "pup.n" }, process = require("modules.pup.process").state,
  alt = { none = paint(theme.unavailable, "--") },
  children = {
    widget.value { source = "pup.last", styles = LIVE, show = PUP.last },
    widget.value { source = "pup.avg", styles = { live = { "on", "emphasis" }, ["*"] = { "muted", "emphasis" } },
      show = PUP.avg },
    widget.value { source = "pup.n", styles = LIVE, show = PUP.n },
  } }
