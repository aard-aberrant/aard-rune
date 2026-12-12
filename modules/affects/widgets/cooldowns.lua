-- Recoveries with a line of their own (require("modules.affects.widgets.cooldowns")),
-- private/playerdata/affects.lua's line - Priest: smite: "smite ready"
-- green, "smite ready in 6s" gray (m:ss above a minute). A builder:
-- c:add(it, o) adds the lines to c; o.before goes on the first.
local P, F = require("modules.affects.process"), require("modules.affects.format")

return function(c, o)
  for i = 1, P.nlines do
    c:newline()
    c:widget { source = { "subclass", "affects" }, every = 1, w = "*", process = P.cooldown(i),
      format = F.shown(F.cooldown), before = i == 1 and o.before or nil }
  end
end
