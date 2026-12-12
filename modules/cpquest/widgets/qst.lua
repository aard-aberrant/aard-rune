-- QST (require("modules.cpquest.widgets.qst")): minutes until you can quest
-- (red under 3), RD, AC (red after the warning), a gray "--" not known;
-- 2 columns.
local widget = require("client.ui.widget")
require("client.ui.templates.value")
local theme = require("client.ui.theme")
local paint = require("client.ui.screen").paint
local PQ, FQ = require("modules.cpquest.process"), require("modules.cpquest.format")

return widget.value { source = { "quest.state", "quest.ready_at", "quest.warn" }, every = 1, label = "QST ", w = 2,
  process = PQ.qst, show = FQ.qst, color = FQ.qst_color,
  missing = paint(theme.unavailable, "--") }
