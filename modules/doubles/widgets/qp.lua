-- 2QP (require("modules.doubles.widgets.qp")): minutes of double quest points
-- left, with its own label, 6 columns; the label dim while none
-- (theme.double comes with the module: read when drawn).
local widget = require("client.ui.widget")
require("client.ui.templates.countdown")
local theme = require("client.ui.theme")
local F = require("client.ui.format")
local screen = require("client.ui.screen")

local off = screen.pad(screen.paint(theme.unavailable, "2QP"), 6)
return widget.countdown { source = "double.qp", unit = "m", label = "2QP ", whole = true, w = 2,
  color = F.color_of("double.qp"), zero = off, missing = off }
