-- panel:timer { source, process, every, w, color, styles, missing, label, x, y }
-- A length of time in seconds, as m:ss ("1:05"; ">100m" from 100 minutes,
-- client/ui/format.lua's clock). The same options as panel:value (client/ui/templates/
-- value.lua) - a value shown as a time.
local screen = require("client.ui.screen")
local clock = require("client.ui.format").clock
require("client.ui.templates.value")

local function show(s) return clock(s) end

return screen.add_widget("timer", function(panel, t)
  local o = {}
  for k, v in pairs(t) do o[k] = v end
  o.show = show
  return panel:value(o)
end)
