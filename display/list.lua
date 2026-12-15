-- The list pane: your campaign's mobs while you're on one, else your group.
--   campaign  the campaign's mobs still to kill, a row each: the current
--             one first, then in the order you'll visit them; Dead ones red
--             (modules/cpquest/widgets/targets.lua) - once a cp check has
--             listed it; the current mob itself is on the info pane
--   group     INV while inviter is on (modules/inviter/widgets/inv.lua),
--             then the group's name on a band, then a row per member
--             (modules/group/widgets/: title, members), or "not in a group"
-- /pane list: list the items / pin one / reset (client/ui/pin.lua).
require("display.screen")
local pins = require("client.ui.pin").new()
local pick = require("client.ui.screen").containers.list:priority { pin = pins.get }
pick:item { name = "campaign", prio = 10 }:add(require("modules.cpquest.widgets.targets"))
local group = pick:item { name = "group", prio = 20 }
group:add(require("modules.inviter.widgets.inv"), { after = " " })
group:add(require("modules.group.widgets.title"))
group:add(require("modules.group.widgets.members"))
pins.attach(pick)
