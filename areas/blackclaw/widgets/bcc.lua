-- Black Claw Crag's breath grid (require("areas.blackclaw.widgets.bcc")),
-- an info pane item: the last breath and the safe side, then the lair, a
-- square's seconds left; @@ Axaldra's column. Its data (bcc.*) comes from
-- blackclaw.lua, loaded only while you're in the zone; until then the
-- widgets wait and the item never shows. A builder: c:add(it) fills c.
-- Cost: in the crag, each square once a second.
local PB, FB = require("areas.blackclaw.process"), require("areas.blackclaw.format")

return function(c)
  c:widget { source = { "bcc.dir", "bcc.safe" }, process = PB.head, format = FB.head }
  local function cell(k)
    c:widget { source = { "bcc.dir", "bcc." .. k, "bcc." .. k .. "_safe" }, every = 1, process = PB.cell, format = FB.cell }
  end
  for _, row in ipairs(PB.GRID) do
    c:newline()
    c:fill(10)
    cell(row[1]); c:fill(2)
    if row[2] then cell(row[2]) else c:widget { source = "bcc.dir", format = FB.axaldra } end
    c:fill(2); cell(row[3])
  end
end
