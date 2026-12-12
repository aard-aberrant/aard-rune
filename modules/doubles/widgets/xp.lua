-- 2XP (require("modules.doubles.widgets.xp")): minutes of double experience
-- left, with its own label, 6 columns; the label dim while none
-- (theme.double comes with the module: read when drawn).
local widget = require("client.ui.widget")
require("client.ui.templates.countdown")
local theme = require("client.ui.theme")
local F = require("client.ui.format")
local screen = require("client.ui.screen")

local off = screen.pad(screen.paint(theme.unavailable, "2XP"), 6)
return widget.countdown { source = "double.xp", unit = "m", label = "2XP ", whole = true, w = 2,
  color = F.color_of("double.xp"), zero = off, missing = off }
