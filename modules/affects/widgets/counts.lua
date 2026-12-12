-- sk: N  sp: good/bad (require("modules.affects.widgets.counts")):
-- everything that's up; nothing until the first slist.
local widget = require("client.ui.widget")
local P, F = require("modules.affects.process"), require("modules.affects.format")

return widget.widget { source = { "subclass", "affects" }, w = "*", process = P.counts, format = F.shown(F.counts) }
