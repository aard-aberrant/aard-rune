-- The group's members (require("modules.group.widgets.members")), a row
-- each: lowest HP first, members who aren't here at the bottom. Columns
-- 21 wide, 2 apart, when the container is wide enough.
local widget = require("client.ui.widget")
local P, F = require("modules.group.process"), require("modules.group.format")

return widget.list { source = "group.members", key = "name", w = 21, gap = "  ",
  process = P.member, format = F.member, order = P.here_then_hp }
