-- The status rows (require("display.status")): two Rune bars, status1 and
-- status2. Each row is a list of widgets in order; each widget is a file
-- in its module (modules/<module>/widgets/<name>.lua) that knows its data,
-- its label and its width, never where it goes. This file decides the
-- order and the gaps:
--   row 1: TCK (ss|hh) QST POP 3MN DPS PUP 2XP 2QP; REC at the right end
--   row 2: HP MN MV ALN LVL TNL | AC AOE, the focus spot; WLK SCR right
-- A gap given here (before, after) is drawn only while its widget shows
-- something; fill() is one that always shows. A widget whose module isn't
-- loaded shows nothing, its gap with it. Every field has a fixed width, so
-- nothing moves once loaded - except LVL, gone at level 201 (once in a
-- character's life); the focus spot is last, so its width moves nothing.
local theme = require("client.ui.theme")
require("modules.core.game")   -- hp, mana, moves, tick, the enemy ... (before their widgets)
require("display.screen")      -- the containers
local screen = require("client.ui.screen")
local widget = require("client.ui.widget")
local P = require("client.ui.process")
local paint = screen.paint
local containers = screen.containers

-- Row 1 ---------------------------------------------------------------------
local row1 = containers.status1
row1:add(require("modules.core.game.widgets.tck"))
row1:add(require("modules.cpquest.widgets.qst"),  { before = " " })
row1:add(require("modules.repop.widgets.pop"),    { before = " " })
row1:add(require("modules.moons.widgets.moons"),  { before = " " })
row1:add(require("modules.dps.widgets.dps"),      { before = " " })
row1:add(require("modules.pup.widgets.pup"),      { before = " " })
row1:add(require("modules.doubles.widgets.xp"),   { before = " " })
row1:add(require("modules.doubles.widgets.qp"),   { before = " " })
row1:right(require("client.log.widgets.rec"))

-- Row 2 ---------------------------------------------------------------------
local row2 = containers.status2
row2:add(require("modules.core.game.widgets.hp"))
row2:fill()
row2:add(require("modules.core.game.widgets.mn"))
row2:fill()
row2:add(require("modules.core.game.widgets.mv"))
-- status2.aln: modules/align replaces it with its own (the lock too)
row2:add(require("modules.core.game.widgets.aln"), { before = " ", name = "aln" })
row2:add(require("modules.core.game.widgets.lvl"), { before = " " })
row2:add(require("modules.core.game.widgets.tnl"), { before = " " })
row2:add(require("modules.autocast.widgets.ac"),   { before = paint(theme.muted, " | ") })
row2:add(require("modules.autocast.widgets.aoe"),  { before = " " })
row2:fill()
-- The focus spot: the first of these with something - the
-- enemy in a fight, else the target while one is set, else your state
local focus = row2:priority()
focus:add(require("modules.core.game.widgets.enemy"))
focus:add(require("modules.target.widgets.target"))
focus:add(require("modules.core.game.widgets.state"))

-- The right end: WLK SCR, each always 3 columns (blank when off), so
-- neither light ever moves
row2:right(require("modules.arrows.widgets.wlk"), { after = " " })
-- SCR: the main pane scrolled back - read on every refresh
row2:right(widget.widget { every = 0, process = P.scrolled,
  format = function(on) return on and paint(theme.scrolled, "SCR") or "   " end })

return {}
