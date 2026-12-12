-- POP (require("modules.repop.widgets.pop")): MM:SS to the area's repop,
-- red the last 10 s, gray an estimate; a gray "--" not known.
local widget = require("client.ui.widget")
require("client.ui.templates.value")
local theme = require("client.ui.theme")
local paint = require("client.ui.screen").paint
local PR, FR = require("modules.repop.process"), require("modules.repop.format")

return widget.value { source = { "pop.next", "pop.sure" }, every = 1, label = "POP ", w = 5,
  process = PR.pop, show = FR.pop, color = FR.pop_color,
  missing = paint(theme.unavailable, "--") }
