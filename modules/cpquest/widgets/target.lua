-- A quest's or campaign's target (require("modules.cpquest.widgets.target")):
-- target(c, pre, lines) adds a line each to c - "area" (cyan), "room"
-- (blue), "mob" (magenta, with its keyword); shown while <pre>.on.
local theme = require("client.ui.theme")
require("client.ui.templates.text")
local G = require("client.ui.process")
local PQ = require("modules.cpquest.process")

return function(c, pre, lines)
  local on = pre .. ".on"
  for _, what in ipairs(lines) do
    if what == "mob" then
      c:text { y = "next", source = { on, pre .. ".mob", pre .. ".keyword" }, color = theme.target.mob, process = PQ.mob }
    else
      c:text { y = "next", source = { on, pre .. "." .. what }, color = theme.target[what], process = G.when }
    end
  end
end
