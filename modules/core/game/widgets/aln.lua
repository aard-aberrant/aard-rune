-- ALN (require("modules.core.game.widgets.aln")): "ALN " and your
-- alignment in 5 columns (-2500 fits), colored (../format.lua);
-- left out until known. modules/align replaces it with its own, 2 columns
-- wider for the lock (fixed from load).
local widget = require("client.ui.widget")
require("client.ui.templates.value")
local FG = require("modules.core.game.format")

return widget.value { source = "align", label = "ALN ", w = 5, color = FG.aln_color }
