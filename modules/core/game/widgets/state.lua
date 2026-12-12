-- Your state (require("modules.core.game.widgets.state")): the game's name for
-- it, no color; "?" until known.
local widget = require("client.ui.widget")

local PG = require("modules.core.game.process")

return widget.widget { source = "state", process = PG.state }
