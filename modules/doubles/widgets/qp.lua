-- 2QP (require("modules.doubles.widgets.qp")): minutes of double quest points
-- left, with its own label, 6 columns; the label dim while none
-- (theme.double comes with the module: read when drawn).
local widget = require("client.ui.widget")
require("client.ui.templates.countdown")
local theme = require("client.ui.theme")
local F = require("client.ui.format")

-- the label is part of the value, so its color (and the dim one while
-- none) covers both
local off = require("client.ui.screen").paint(theme.unavailable, "2QP")
return widget.countdown { source = "double.qp", unit = "m", w = 6,
  show = function(m) return "2QP " .. F.num(m) end,
  color = F.color_of("double.qp"), zero = off, missing = off }
