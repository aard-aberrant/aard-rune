-- DPS (require("modules.dps.widgets.dps")): "1234  1:05" - damage a second
-- and combat time, 11 columns: bright while live, gray the last session's
-- after a reset; "--" before any; nothing before the first fight's time.
-- A container: its state picks the colors inside it. Updated every 3 s; a
-- published change (a fight's start or end, a session's first hit) shows
-- at once.
local widget = require("client.ui.widget")
require("client.ui.templates.value")
require("client.ui.templates.timer")
local theme = require("client.ui.theme")
local paint = require("client.ui.screen").paint

local EVERY = 3
return widget.container { label = "DPS ", w = 11, every = EVERY,
  source = { "dps.shown", "dps.secs" }, process = require("modules.dps.process").state,
  alt = { none = paint(theme.unavailable, "--") },
  children = {
    widget.value { source = "dps.rate", every = EVERY, w = 5, styles = { live = "on", ["*"] = "muted" },
      missing = paint(theme.unavailable, "--   ") },
    widget.widget { text = " " },
    widget.timer { source = "dps.secs", every = EVERY, w = 5, styles = { live = "value", ["*"] = "muted" } },
  } }
