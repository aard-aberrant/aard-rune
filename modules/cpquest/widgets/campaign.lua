-- The campaign (require("modules.cpquest.widgets.campaign")): mobs and
-- time left ("3 of 18 left, 2d 4h") once a cp check has listed it; then,
-- once one is picked, its area ("k of n"); the room, or "killed" until
-- the next is picked; the mob, (MAZE 23) in a maze and (DEAD) while it hasn't
-- repopped. A builder: c:add(it) fills c. The whole list: targets.lua.
local theme = require("client.ui.theme")
require("client.ui.templates.value")
require("client.ui.templates.text")
require("client.ui.templates.indicator")
local PQ, FQ = require("modules.cpquest.process"), require("modules.cpquest.format")
local target = require("modules.cpquest.widgets.target")

return function(c)
  c:value { source = { "cp.count", "cp.total", "cp.ends" }, every = 1, process = PQ.cp_left, show = FQ.cp_left }
  c:text { y = "next", source = { "cp.on", "cp.area", "cp.area_k", "cp.area_n" }, color = theme.target.area,
    process = PQ.cp_area }
  c:value { y = "next", source = { "cp.on", "cp.killed", "cp.room" }, process = PQ.cp_room,
    show = FQ.cp_room, color = FQ.cp_room_color }
  target(c, "cp", { "mob" })
  c:widget { source = { "cp.on", "cp.maze" }, process = PQ.cp_flag, format = FQ.maze }
  c:indicator { source = { "cp.on", "cp.dead" }, text = " (DEAD)", colors = { [true] = theme.danger }, process = PQ.cp_flag }
end
