-- The enemy (require("modules.core.game.widgets.enemy")): while fighting, its
-- health and name, cut to 29 columns - green under 20% (nearly dead), else
-- red; nothing out of a fight.
local widget = require("client.ui.widget")
require("client.ui.templates.value")
local PG, FG = require("modules.core.game.process"), require("modules.core.game.format")

return widget.value { source = { "fighting", "enemy_hp", "enemy" },
  process = PG.enemy, show = FG.enemy(29), color = FG.enemy_color }
