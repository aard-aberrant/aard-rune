-- comms formatters (require("modules.comms.format")): a chat line as the comms
-- pane, /copy comms and the log show it - its time first (HH:MM, dim),
-- then the line in the game's colors.
local theme = require("client.ui.theme")
local M = {}
function M.line(e) return theme.muted(os.date("%H:%M", e.time)) .. " " .. e.text end
return M
