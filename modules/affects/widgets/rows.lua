-- The tracked affects and recoveries (require("modules.affects.widgets.rows")),
-- a line each: good ones on the left with minutes left - green, yellow at
-- 2 min, red at 1; off: gray, or black on red for an important one - and
-- bad ones as lights on the right, gray, black on red while on you.
-- Recoveries under the good affects: up, bright with its time left;
-- recovering, gray with minutes until ready; ready, the label in gray.
-- A builder: c:add(it) adds the lines to c.
local P, F = require("modules.affects.process"), require("modules.affects.format")

return function(c)
  for i = 1, P.nrows do
    c:newline()
    c:widget { source = { "subclass", "affects" }, every = 1, w = "*", process = P.row(i), format = F.shown(F.row(i)) }
  end
end
