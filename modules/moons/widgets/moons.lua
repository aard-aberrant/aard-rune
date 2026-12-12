-- 3MN (require("modules.moons.widgets.moons")): the three moons, 7 columns;
-- nothing (its label with it) until known. Optional: the module loads only
-- for a Shaman.
local widget = require("client.ui.widget")
require("client.ui.templates.value")
local PM, FM = require("modules.moons.process"), require("modules.moons.format")

return widget.value { source = { "moon.need", "moon.allup", "moon.setleft", "moon.ok", "moon.lo", "moon.len" },
  label = "3MN ", w = 7, missing = "", process = PM.moons, show = FM.moons, color = FM.moons_color, optional = true }
