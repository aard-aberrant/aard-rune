-- The campaign's mobs still to kill (require("modules.cpquest.widgets.targets")),
-- a row each: the current one first, on a band in the target's color, then
-- in the order you'll visit their areas (as cn); the mob, its area in
-- parentheses - Dead (not repopped) red.
local widget = require("client.ui.widget")
local PQ, FQ = require("modules.cpquest.process"), require("modules.cpquest.format")

return widget.list { source = "cp.targets", process = PQ.cp_target, format = FQ.cp_target }
