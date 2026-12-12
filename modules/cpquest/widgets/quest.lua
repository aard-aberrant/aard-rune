-- The quest (require("modules.cpquest.widgets.quest")), an info pane item:
-- the minutes left (red under 5) or "killed, return to QM", then the
-- target: area, room, mob; (MAZE 23) in a maze. A builder: c:add(it)
-- fills c.
require("client.ui.templates.value")
local G = require("client.ui.process")
local PQ, FQ = require("modules.cpquest.process"), require("modules.cpquest.format")
local target = require("modules.cpquest.widgets.target")

return function(c)
  c:value { source = { "quest.on", "quest.killed", "quest.ends" }, every = 1,
    process = PQ.quest_left, show = FQ.quest_left, color = FQ.quest_left_color }
  target(c, "quest", { "area", "room", "mob" })
  c:widget { source = { "quest.on", "quest.maze" }, process = G.when, format = FQ.maze }   -- (MAZE 23)
end
