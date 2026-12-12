-- The chat lines (require("modules.comms.widgets.lines")): each appended as
-- it comes, its time first (modules/comms/format.lua).
local widget = require("client.ui.widget")

return widget.append { source = "comms.line", format = require("modules.comms.format").line }
