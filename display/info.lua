-- The info pane.
-- Several things want the 4-line pane but only one can have it: a
-- priority container shows the first item, by prio (lowest first), with
-- something to show. An item added elsewhere (a layout of your own, a
-- module) slots in by its own prio; one with none goes last.
--   bcc         10  Black Claw Crag's breath grid (areas/blackclaw/widgets/bcc.lua)
--   alert_crit  20  an alert, flashing black on red (client/alerts/widgets/crit.lua)
--   alert_warn  25  the same, black on yellow (client/alerts/widgets/warn.lua)
--   msg         40  your own text, /infomsg (client/infomsg/widgets/msg.lua)
--   quest       50  the quest's target (modules/cpquest/widgets/quest.lua)
--   campaign    60  the campaign's (modules/cpquest/widgets/campaign.lua)
--   charinfo    90  gold, worth, QP, TP, trains, HR/DR, low stats (modules/charinfo/widgets/charinfo.lua)
-- An item whose module isn't loaded waits for its data and never shows.
-- An item has something while one of its widgets' processor returns a
-- value (nil: nothing).
-- What the pane shows is published as info.shown - an alert counts down
-- only while it shows.
-- /infopane: list the items / pin one / reset (client/ui/pin.lua).
require("display.screen")
local screen = require("client.ui.screen")
local pins = require("client.ui.pin").new { key = "info_pin", command = "infopane", tag = "info", what = "info pane",
  help = "list what can show in the info pane; <name>: pin one (it shows whenever it has something, beating all but an alert); reset: the normal order again" }
local pick = screen.containers.info:priority { shown = "info.shown", pin = pins.get }
pick:item { name = "bcc", prio = 10, optional = true }:add(require("areas.blackclaw.widgets.bcc"))   -- (only in the crag)
pick:item { name = "alert_crit", prio = 20, keep = true }:add(require("client.alerts.widgets.crit"))
pick:item { name = "alert_warn", prio = 25, keep = true }:add(require("client.alerts.widgets.warn"))
pick:item { name = "msg", prio = 40 }:add(require("client.infomsg.widgets.msg"))
pick:item { name = "quest", prio = 50 }:add(require("modules.cpquest.widgets.quest"))
pick:item { name = "campaign", prio = 60 }:add(require("modules.cpquest.widgets.campaign"))
pick:item { name = "charinfo", prio = 90 }:add(require("modules.charinfo.widgets.charinfo"))
pins.attach(pick)

return {}
