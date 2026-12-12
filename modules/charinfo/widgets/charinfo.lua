-- Charinfo (require("modules.charinfo.widgets.charinfo")), an info pane
-- item: gold and worth; QP, TP, trains; HR and DR, red under your
-- subclass's minimum; any stat (not int) under the minimum, in red. Only
-- once GMCP char.worth has come (charinfo.known); QP, TP or trains not
-- in it: "--". A builder: c:add(it) fills c.
local theme = require("client.ui.theme")
require("client.ui.templates.value")
local G = require("client.ui.process")
local FG = require("client.ui.format")
local short, commas = FG.short, FG.commas
local PA, FA = require("modules.charinfo.process"), require("modules.charinfo.format")

local L = theme.default   -- the labels
local function known(names) table.insert(names, 1, "charinfo.known"); return names end
local DASH = require("client.ui.screen").paint(theme.value, "--")   -- a value not known

return function(c)
  c:value { source = known { "charinfo.gold" }, process = G.gate(G.round), label = "Gold ", label_color = L, show = short, w = 9 }
  c:value { source = known { "charinfo.worth" }, process = G.gate(G.round), label = "Worth ", label_color = L, show = short }
  c:value { y = "next", source = known { "charinfo.qp" }, process = G.when, label = "QP ", label_color = L,
    show = commas, w = 11, missing = DASH }
  c:value { source = known { "charinfo.tp" }, process = G.when, label = "TP ", label_color = L, w = 11,
    missing = DASH }
  c:value { source = known { "charinfo.trains" }, process = G.when, label = "TRN ", label_color = L,
    missing = DASH }
  c:value { y = "next", source = known { "charinfo.hr", "charinfo.dr", "charinfo.hr_min" }, process = G.gate(PA.vs_min("hr")),
    label = "HR ", label_color = L, w = 11, show = FA.vs_min, color = FA.vs_min_color }
  c:value { source = known { "charinfo.hr", "charinfo.dr", "charinfo.dr_min" }, process = G.gate(PA.vs_min("dr")),
    label = "DR ", label_color = L, show = FA.vs_min, color = FA.vs_min_color }
  local stats = {}
  for k, st in ipairs(PA.STATS) do stats[k] = "charinfo." .. st end
  stats[#stats + 1] = "charinfo.stat_min"
  stats[#stats + 1] = "charinfo.stat_ignore"
  c:widget { y = "next", source = known(stats), process = G.gate(PA.low_stats), format = FA.low_stats }
end
