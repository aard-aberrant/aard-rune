-- AOE (require("modules.autocast.widgets.aoe")): ac aoe, the AoE opener (it
-- casts only while AC is on too); dim off.
local widget = require("client.ui.widget")
require("client.ui.templates.indicator")
local theme = require("client.ui.theme")

return widget.indicator { source = "ac.aoe", text = "AOE",
  colors = { [true] = theme.on, [false] = theme.off, ["nil"] = theme.off } }
