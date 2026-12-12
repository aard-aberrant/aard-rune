-- Widget definitions (require("client.ui.widget")): a widget as a value,
-- placed later by the container that shows it (client/ui/screen.lua's
-- c:add). A widget file in a module returns one:
--   local widget = require("client.ui.widget")
--   require("client.ui.templates.countdown")   -- the template it uses
--   return widget.countdown { source = "tick", w = 2, ... }
-- widget.<template> { options }: any template a container takes - value,
-- countdown, tenths, timer, text, indicator, block, banner, barchart (each
-- its file in client/ui/templates/, required by the widget file), and
-- widget.widget { ... } for a plain one or fixed text ({ text = " | " }).
-- widget.container { label, w, source, process, alt, every, children =
-- { definition, ... } }: a nested container and what it holds, in order.
-- A definition knows its data, its label and its width, never where it
-- goes: the container decides that, and the gaps around it, when it
-- places it.
-- Cost: at load only - a definition is a small table, built once.
local M = {}

setmetatable(M, { __index = function(t, kind)
  local make = function(o) return { kind = kind, t = o or {} } end
  rawset(t, kind, make)
  return make
end })

return M
