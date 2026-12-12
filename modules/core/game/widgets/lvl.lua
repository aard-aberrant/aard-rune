-- LVL (require("modules.core.game.widgets.lvl")): "LVL 123", your level;
-- nothing at 201 and up (its gap with it) - the one time a status field
-- moves in play, once in a character's life.
local widget = require("client.ui.widget")
require("client.ui.templates.value")
local P = require("client.ui.process")

return widget.value { source = "level", label = "LVL ", w = 3, missing = "", process = P.below(201) }
