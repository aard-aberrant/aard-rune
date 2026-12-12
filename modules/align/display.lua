-- Align's display (require("modules.align.display")): while the module is
-- loaded, its own ALN widget replaces the layout's on status row 2
-- (status2.aln, display/status.lua), showing the lock too. The alignment
-- and the lock are packed into one value (alignment * 2, + 1 locked), so
-- one compare sees either change; the lock slot is always 2 columns, and
-- the widget is 11 wide, label included: the layout's 9 and the lock's
-- 2 (its gap kept). Fixed, so nothing moves while it runs.
-- Cost: at load only (the replacement); then ALN is processed on align or
-- aln.on changing, as any widget.
local screen = require("client.ui.screen")
local FA = require("modules.align.format")

screen.containers.status2:replace("aln", function(at)
  return at:widget { source = { "align", "aln.on" }, w = 11,
    process = function(a, on) if a then return a * 2 + (on and 1 or 0) end end,
    format = FA.aln }
end, "align")

return {}
