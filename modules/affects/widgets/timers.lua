-- The next three to run out (require("modules.affects.widgets.timers")),
-- by name, each in its band's color; nothing while none is running.
local widget = require("client.ui.widget")
local P, F = require("modules.affects.process"), require("modules.affects.format")

return widget.list { source = { "subclass", "affects" }, every = 1, max = 3, records = P.timers, key = "name",
  process = P.timer_band, format = F.timer }
