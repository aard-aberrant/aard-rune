-- The totem (require("modules.affects.widgets.totem")), a Shaman's: type,
-- minutes left, area; then Create Totem's recovery, "totem ready";
-- nothing for other subclasses.
local widget = require("client.ui.widget")
local P, F = require("modules.affects.process"), require("modules.affects.format")

return widget.widget { source = { "subclass", "affects" }, every = 1, w = "*", process = P.totem, format = F.shown(F.totem) }
