-- The group pane: the group's name on a band, then a row per member
-- (modules/group/widgets/: title, members). Two columns when the pane is
-- 44 wide: the first holds as many as the pane has rows, the rest go in
-- the second.
require("display.screen")
local p = require("client.ui.screen").containers.group
p:add(require("modules.group.widgets.title"))
p:add(require("modules.group.widgets.members"))
