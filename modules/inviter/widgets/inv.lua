-- INV (require("modules.inviter.widgets.inv")): inviter is on; 3 columns,
-- blank when off, so it never moves.
local widget = require("client.ui.widget")
local theme = require("client.ui.theme")
local paint = require("client.ui.screen").paint

return widget.widget { source = "inviter.on",
  format = function(on) return on and paint(theme.inviter.on, "INV") or "   " end }
