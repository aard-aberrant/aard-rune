-- 2XP (require("modules.doubles.widgets.xp")): minutes of double experience
-- left, with its own label, 6 columns; the label dim while none
-- (theme.double comes with the module: read when drawn).
local widget = require("client.ui.widget")
require("client.ui.templates.countdown")
local theme = require("client.ui.theme")
local F = require("client.ui.format")

-- the label is part of the value, so its color (and the dim one while
-- none) covers both
local off = require("client.ui.screen").paint(theme.unavailable, "2XP")
return widget.countdown { source = "double.xp", unit = "m", w = 6,
  show = function(m) return "2XP " .. F.num(m) end,
  color = F.color_of("double.xp"), zero = off, missing = off }
